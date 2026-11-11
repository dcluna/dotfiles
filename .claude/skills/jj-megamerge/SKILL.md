---
name: jj-megamerge
description: Organize work in a Jujutsu (jj) repo as one feature per `<feature>-start`/`<feature>-megamerge` bookmark pair in a single checkout, so every branch an agent touches stays visible in one `jj log` / majutsu buffer before it lands in trunk. Covers starting a feature, adding and stacking branches, committing with jj (running lefthook's pre-commit hooks by hand, since jj doesn't run git hooks), rebasing, pushing, and the rare case that needs a separate colocated workspace. Use when starting or continuing work, or when the user asks for a branch, a worktree, a workspace, or a separate checkout, in a repo with a `.jj` directory.
---

# jj megamerge workflow

Each feature lives between two local bookmarks in the main checkout:

- `<feature>-start`: the base commit the feature grew from (for example
  `develop@origin` when the work began). Everything the feature adds descends from
  it.
- `<feature>-megamerge`: an empty merge commit whose parents are the tips of every
  branch in the feature.

The feature is the revset `<feature>-start::<feature>-megamerge`: every branch, and
nothing else. Each branch has its own bookmark, which is what gets pushed and turned
into a PR. The two feature bookmarks stay local, and the megamerge commit is never
pushed.

**Invariant:** every branch that belongs to the feature descends from
`<feature>-start` and is an ancestor of `<feature>-megamerge`. A branch that drops out
of the megamerge disappears from the feature's log.

Write history with jj only. Don't mix in `git commit`, `git switch` or
`git rebase` (jj FAQ: "Should I colocate my repository?"). Read-only git
(`status`, `log`, `diff`, `blame`) is fine. Git's `HEAD` is detached at `@-`, so
don't "fix" it with `git switch`.

## 1. Start a feature

Pick a short kebab-case `<feature>` name. Check that it's free
(`jj bookmark list '<feature>-*'`), then:

```bash
jj git fetch
jj bookmark create <feature>-start -r <base>
jj new <feature>-start -m "megamerge: <feature>"
jj bookmark create <feature>-megamerge -r @
```

`<base>` is a revset, usually `develop@origin`. If the work is already in progress,
skip this section and use the existing pair (`jj bookmark list '*-megamerge'`).

## 2. Add a branch

Insert a new change between start and megamerge. This adds it as a new parent of
the megamerge and makes it the working copy:

```bash
jj new -A <feature>-start -B <feature>-megamerge -m "<message>"
jj bookmark create <branch> -r @
```

To bring in a branch that already exists, rebase it onto the start, then add its tip
to the megamerge's parents. Use `-s`, not `-r`, so anything on top of the megamerge
moves with it:

```bash
jj rebase -b <branch> -o <feature>-start
jj rebase -s <feature>-megamerge -o 'parents(<feature>-megamerge) | <branch>'
```

## 3. Work on a branch

- Edit the change in place: `@` is the branch tip. jj rebases the megamerge on every
  snapshot.
- To continue an existing branch, `jj edit <branch>` if its tip is still empty or
  unfinished. Otherwise start the next change, below.
- **Don't use `jj commit`.** It puts the next change on top of `@` as a sibling of the
  megamerge, outside the feature. To start the next change in a stack, insert it after
  the tip so it stays under the megamerge, then move the bookmark:

  ```bash
  jj new -A <branch> -m "<next message>"
  jj bookmark set <branch> -r @
  ```

- **jj doesn't run git hooks.** Before you leave a change (with `jj new`, `jj edit`,
  or by reporting it done), run lefthook's pre-commit hooks on the files it touches.
  Deleted files are left out, as lefthook does for `{staged_files}`:

  ```bash
  jj diff --name-only | while read -r f; do [ -e "$f" ] && printf '%s\0' "$f"; done \
    | lefthook run pre-commit --files-from-stdin
  ```

  The list must be NUL-separated, because lefthook reads a newline-separated list as
  one path. If the checkout has an `.envrc`, run lefthook as `direnv exec . lefthook …`,
  so it picks up settings such as `LEFTHOOK_CONFIG`. A non-zero exit means a hook
  failed. Fix the problem and run it again. Skip this if there's no lefthook config
  (`lefthook.yml` and friends). If the repo defines a `precommit` alias
  (`jj config get aliases.precommit`), run `jj precommit` instead; it does all of
  this.
- Before reporting work done, check the invariant. This must print nothing:

  ```bash
  jj log -r '<branch> ~ ::<feature>-megamerge'
  ```

- If two branches conflict, the megamerge shows the conflict. Resolve it in the branch
  that should own the fix, not in the megamerge, and tell the user which one.
- To see past states of the working copy, use `jj evolog -r @` and `jj op log`.
  `jj undo` reverts the last operation.

## 4. Inspect

```bash
jj log -r '<feature>-start::<feature>-megamerge'                          # one feature
jj log -r 'bookmarks(glob:"*-start")::bookmarks(glob:"*-megamerge")'      # all features
```

`<feature>-start::<feature>-megamerge` hides competing alternatives and alternative
features, which sit outside the megamerge. To see them too, use
`jj log -r '<feature>-start::'`.

jj's default log revset shows every mutable commit, so majutsu's log buffer already
includes the megamerges. Pass either revset with `-r` in the majutsu log transient to
narrow it.

## 5. Rebase onto a newer base

Move every branch root, and the start bookmark with them:

```bash
jj git fetch
jj rebase -s 'roots(<feature>-start..<feature>-megamerge)' -o develop@origin
jj bookmark set <feature>-start -r develop@origin
```

If the project's instructions require rebasing on a copy, follow them instead.

## 6. Push

Push only when the user asks, one branch at a time:

```bash
jj git push -b <branch>
```

Never push `<feature>-start`, `<feature>-megamerge` or the megamerge commit. The PR
holds `<base>..<branch>`, so the megamerge never appears in it. Pre-push hooks don't
run, and many of them can't run here, because they read the current branch from
`HEAD`, which is detached. Tell the user that pre-push hooks were skipped.

## 7. Finish

When a branch has landed in trunk and the user confirms, abandon its leftover commits
(`jj abandon <revs>`) and delete its bookmark. When the whole feature is done, abandon
the megamerge commit and delete both bookmarks:

```bash
jj abandon <feature>-megamerge
jj bookmark delete <feature>-start <feature>-megamerge
```

## Competing alternatives

When the user asks for several alternatives to the same change ("try both", "implement
options A and C"), build each one in its own change with its own bookmark, so the user
can compare them. Don't combine them in one change, and don't build one after another
in the same branch.

Put the alternatives side by side on one parent. Use the branch tip they would go into,
or `<feature>-start` if they would be a new branch. Name each bookmark
`<branch>--alt-<slug>`. Keep alternatives out of the megamerge, because merging rival
versions of the same code only makes conflicts:

```bash
jj new <branch> -m "<message> (alt: <slug>)"      # <feature>-start for a new branch
jj bookmark create <branch>--alt-<slug> -r @
# implement it, run the pre-commit hooks, then do the next one the same way
```

An alternative may need several commits. Move its bookmark up with `jj new -A` and
`jj bookmark set`, as in section 3. The invariant check doesn't apply to `--alt-`
bookmarks until one is picked. Never push an alternative.

When they're done, tell the user how to compare them:

```bash
jj log -r '<feature>-start::'
jj diff --from <branch>--alt-<a> --to <branch>--alt-<b>
jj edit <branch>--alt-<a>     # try one in the working copy
```

When the user picks one, move the branch bookmark to it, replace the old tip in the
megamerge, then abandon the losers (abandon deletes their bookmarks). For a new branch,
use `jj bookmark rename <branch>--alt-<slug> <branch>` instead of `set` and `delete`:

```bash
jj bookmark set <branch> -r <branch>--alt-<slug>
jj bookmark delete <branch>--alt-<slug>
jj rebase -s <feature>-megamerge -o 'heads(parents(<feature>-megamerge) | <branch>)'
jj abandon '::bookmarks(glob:"<branch>--alt-*") ~ ::<feature>-megamerge'   # after the user confirms
```

### Alternative features

The layout above suits a small alternative: one commit on the branch tip, or one that
replaces the top branch. An alternative that needs more than one commit and replaces a
branch with other branches stacked above it is an alternative feature. Judge it by how
the whole feature works with it, not by its diff alone, so put the branches stacked
above it on top of it too.

Name its bookmarks `<branch>--alt-feature-<slug>`. Build it on the replaced branch's
parent:

```bash
jj new <parent> -m "<message> (alt-feature: <slug>)"    # usually <feature>-start
jj bookmark create <br1>--alt-feature-<slug> -r @
# implement it over as many commits as it needs
```

First try a merge. Give the first commit above the replaced branch both versions as
parents, so the stack above sits on both. If any commit in the feature ends up
conflicted, undo and copy the stack instead (below). Resolve any existing conflicts
before you try, so the check only sees the new ones:

```text
start -> B -> C (br1) -----------------\
start -> F -> ... -> Z (br1--alt-feature-v2) -> D -> E (br2) -> <feature>-megamerge
```

```bash
jj rebase -s 'children(<br1>) & ::<top>' -o <br1> -o <br1>--alt-feature-<slug>   # <top>: the stack's top bookmark
jj log -r 'conflicts() & <feature>-start::'       # anything here: jj undo, then copy the stack
```

While the merge is in place, every branch above `<br1>` includes the alternative's
commits. Don't push any of them until the user picks. When the user picks:

```bash
# Drop the alternative:
jj rebase -s 'children(<br1>) & ::<top>' -o <br1>
jj abandon '::<br1>--alt-feature-<slug> ~ ::<feature>-megamerge'
# Replace <br1> with it (check the stack above doesn't need <br1>'s changes):
jj rebase -s 'children(<br1>) & ::<top>' -o <br1>--alt-feature-<slug>
jj abandon --retain-bookmarks '::<br1> ~ ::<feature>-start'
jj bookmark set <br1> -r <br1>--alt-feature-<slug> --allow-backwards
jj bookmark delete <br1>--alt-feature-<slug>
```

The user may also keep both. Then rename the alternative's bookmark to a branch name
of its own, and it stays a parent of the stack.

#### When the merge conflicts: copy the stack

Give the alternative its own copy of the branches stacked above it and its own
megamerge:

```text
start -> B -> C (br1) -> D -> E (br2) ------------------------> <feature>-megamerge
start -> F -> ... -> Z (br1--alt-feature-v2) -> D' -> E' (br2--alt-feature-v2)
                                    -> <feature>-megamerge--alt-feature-v2
```

Name every bookmark in the copy `<branch>--alt-feature-<slug>`, and the megamerge
`<feature>-megamerge--alt-feature-<slug>`. That name doesn't match the `*-megamerge`
glob, so it isn't mistaken for a separate feature. Copy the branches above the
alternative and merge the rest of the feature:

```bash
jj duplicate '<br1>..<top>' -o <br1>--alt-feature-<slug>  # D', E'; <top> is the stack's top bookmark
jj bookmark create <br2>--alt-feature-<slug> -r <E'>    # one per copied bookmark, from duplicate's output
jj new 'parents(<feature>-megamerge) ~ <top> | <top>--alt-feature-<slug>' \
  -m "megamerge: <feature> (alt-feature: <slug>)"
jj bookmark create <feature>-megamerge--alt-feature-<slug> -r @
```

Resolve conflicts in the copied branches, not in the megamerge. The copies don't
follow later edits to the originals. If a stacked branch changes before the user
picks, duplicate it again. Compare the two features with
`jj diff --from <feature>-megamerge --to <feature>-megamerge--alt-feature-<slug>`, or
`jj edit` either megamerge and run the app or the specs.

When the user picks the alternative feature, abandon the losing stack and the old
megamerge, keeping their bookmarks, then move each bookmark to its copy. If the
original stack wins, abandon the copy instead
(`jj abandon '::<feature>-megamerge--alt-feature-<slug> ~ ::<feature>-megamerge'`).

```bash
jj abandon --retain-bookmarks '::<feature>-megamerge ~ ::<feature>-megamerge--alt-feature-<slug>'
for b in <br1> <br2> <feature>-megamerge; do
  jj bookmark set $b -r $b--alt-feature-<slug> --allow-backwards &&
    jj bookmark delete $b--alt-feature-<slug>
done
jj describe <feature>-megamerge -m "megamerge: <feature>"
```

Pushing the moved branch bookmarks rewrites their PRs. Tell the user before pushing.

## When a separate folder is necessary

A checkout has one working copy, so two agents editing at the same time, or a branch
that needs its own running server or database, need their own workspace. The
workspace shares the repo, so its commits still show in the same log. Keep the
invariant: give it a change inside the feature, not a new one on top of the base.

Check that colocated workspaces are available (all three must hold; otherwise fall back
to `git worktree add`):

```bash
jj workspace add --help | rg -q -- '--colocate'                    # jj >= 0.46.0
jj root >/dev/null 2>&1                                            # repo is a jj repo
jj git colocation status 2>/dev/null | rg -q 'currently colocated' # main workspace is colocated
```

Don't run `jj git init` or `jj git colocation enable` to make them pass unless the
user asks. Then, from the main checkout:

```bash
jj new --no-edit -A <feature>-start -B <feature>-megamerge -m "<message>"   # or -A <branch> to stack
jj workspace add --colocate --name <name> -r <feature>-start ../<dir>
jj -R ../<dir> edit <change-id>                                             # the change created above
jj -R ../<dir> bookmark create <branch> -r @                               # only for a new branch
```

jj abandons the empty working-copy commit `workspace add` made once you `jj edit` away
from it. Don't let two workspaces edit the same change.

jj doesn't run git's `post-checkout` hook, so setup that `git worktree add` triggers
(copying env files and so on) won't happen. If the repo defines a `wsadd` alias
(`jj config get aliases.wsadd`), use `jj wsadd ../<dir> --name <name> -r <feature>-start`
instead of `jj workspace add`. It creates the workspace and runs that setup.

To remove a workspace, check nothing is left to keep, then forget it. `forget` leaves
the directory, so delete it yourself:

```bash
jj -R ../<dir> status                       # confirm nothing uncommitted is left
jj workspace forget <name>                  # run from another workspace
rm -rf ../<dir>
git worktree prune
```

The commits stay in the feature.
