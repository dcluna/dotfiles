# jscpd: duplication and complexity

Find the duplication and complexity a PR **adds**, then comment per [VOICE.md](VOICE.md).

## Worktree

Run in a worktree of the PR branch:
- **Reuse** the branch's existing worktree if there is one. Otherwise create `api_<branch>` next to the other `api_*` worktrees.
- **Hooks:** `direnv exec` loads `api/.envrc` (`MAIN_GIT_DIR`, …), which lefthook's post-checkout hooks need to copy the env files, set up the vagrant DB and graphify, and register the jscpd MCP server. Don't hide the hook output; report failed hooks to the user.
- **Timing:** jscpd's semantic cache is keyed by path. A worktree's first run takes about 2 minutes; reruns take about 3 seconds.

```bash
set -euo pipefail   # run as one bash script: stop at the first failure
API=~/Projects/vagrant-devenv/api
read HEAD_SHA BRANCH BASE_REF MERGE_SHA < <(gh pr view <N> -R homeroom/api --json headRefOid,headRefName,baseRefName,mergeCommit \
  --jq '"\(.headRefOid) \(.headRefName) \(.baseRefName) \(.mergeCommit.oid // "")"')
git -C "$API" fetch -q origin "pull/<N>/head" "$BASE_REF"   # pull/N/head works for merged PRs whose branch was deleted
# Merged with a merge commit, the head is already in the base branch: diff against the merge's first parent.
if [ -n "$MERGE_SHA" ]; then git -C "$API" fetch -q origin "$MERGE_SHA"; BASE_SHA=$(git -C "$API" merge-base "$HEAD_SHA" "$MERGE_SHA^1")
else BASE_SHA=$(git -C "$API" merge-base "$HEAD_SHA" "origin/$BASE_REF"); fi
W=$(git -C "$API" worktree list --porcelain | awk -v b="branch refs/heads/$BRANCH" '/^worktree /{w=substr($0,10)} $0==b{print w}')
if [ -z "$W" ]; then
  W="$(dirname "$API")/api_${BRANCH//\//-}"
  git -C "$API" show-ref -q --verify "refs/heads/$BRANCH" || git -C "$API" branch -q "$BRANCH" "$HEAD_SHA"
  direnv exec "$API" git -C "$API" worktree add "$W" "$BRANCH"
fi
git -C "$W" merge -q --ff-only "$HEAD_SHA"   # no-op or fails safely if the local branch diverged
[ "$(git -C "$W" rev-parse HEAD)" = "$HEAD_SHA" ] || { echo "STOP: $W is not at the PR head; ask the user"; exit 1; }
(cd "$W" && ~/.claude/skills/personal-code-review/scripts/dup-report "$BASE_SHA")
```

## Output

`dup-report` lists:
- **Clones that are new against the base,** of these kinds:
  - exact
  - renamed (names or literals changed)
  - similar: `ast` (same structure, app code only) or `gap` (a copy with a few lines edited)
  - semantic (same behavior, different code)

  Spec clones are tagged `[spec]`.
- **The complexity of each changed Ruby file** at base vs head. Big increases are marked `<-- FLAG`.

Read both sides of every clone before commenting.

## jscpd MCP server

Use it if the session has one; worktrees get it from the post-checkout hook. It only scans the current tree, so it can't tell new clones from old ones, and `dup-report` stays the source of new clones. Use the server for two things:
- **Before suggesting an extracted helper or a rewrite,** run `check_duplication` on the proposed code with `kinds: ["exact", "renamed", "similar", "semantic"]`. If it already exists, the comment says "reuse `X`" instead.
- **For context on a touched file,** use `get_file_clones` (all kinds). It feeds `pre-existing` notes only.

## Commenting

- **Fixing a clone:** if it copies code that already exists, reuse that code by injecting it as a collaborator. Only extract a new class when neither side is a natural home. Never a module or concern.
- **Semantic clones:** often a reimplementation of an existing helper. Say "this does what `X` (path:line) already does".
- **Spec clones** (`[spec]`): nit, at most one comment per spec file grouping its clones. Suggest `let`/`before`/shared helpers.
- **Complexity** (`<-- FLAG`): name the method that grew and suggest extracting it into a collaborator.
- **Skip:** pairs that are boilerplate by convention (GraphQL type fields, migration DSL).
