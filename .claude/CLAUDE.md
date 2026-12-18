@~/.emacs.spacemacs/straight/repos/meta-agent-shell/agent-overview.md
@~/.emacs.spacemacs/straight/repos/meta-agent-shell/shared-tools.md

## Search Tool Preferences

- Always prefer `rg` over `grep` for plain-text search.
- Always prefer `rg --files` over `find` for file enumeration.
- Prefer `ast-grep` for syntax-aware searches in supported languages.
- For Rails code exploration, use `ast-grep` or `rg` first; avoid raw `grep` unless those tools are unavailable or clearly unsuitable.
- Use `ast-grep` for Rails DSL and structural queries such as `belongs_to`, `has_many`, `has_one`, `scope`, `validates`, and callback declarations.
- Use `rg` for broad text search across models, schema, migrations, configs, and docs.

### ast-grep for React/TypeScript projects

- Use `--lang tsx` for both `.tsx` and `.jsx` files (ast-grep's TSX parser handles JSX).
- Use `--lang typescript` for plain `.ts` files.
- Common React patterns:

```bash
# Find all useState calls
ast-grep run --pattern 'useState($INIT)' --lang tsx path/to/src/

# Find useEffect with dependencies
ast-grep run --pattern 'useEffect($CALLBACK, [$$$DEPS])' --lang tsx path/to/src/

# Find useEffect with NO dependency array (runs every render)
ast-grep run --pattern 'useEffect($CALLBACK)' --lang tsx path/to/src/

# Find specific hook usage
ast-grep run --pattern 'useQuery($$$ARGS)' --lang tsx path/to/src/
ast-grep run --pattern 'useMutation($$$ARGS)' --lang tsx path/to/src/

# Find JSX self-closing elements
ast-grep run --pattern '<$TAG $$$ATTRS />' --lang tsx path/to/src/

# Find component definitions (function declarations)
ast-grep run --pattern 'function $NAME($$$PARAMS): $RET { $$$BODY }' --lang tsx path/to/src/

# Find arrow function components with React.FC
ast-grep run --pattern 'const $NAME: React.FC<$PROPS> = $$$BODY' --lang tsx path/to/src/

# Find imports from a specific package
ast-grep run --pattern 'import $$$IMPORTS from "react-router"' --lang tsx path/to/src/

# Find styled-components definitions
ast-grep run --pattern 'styled.$TAG`$$$CSS`' --lang tsx path/to/src/

# Find inline style objects (potential performance issue)
ast-grep run --pattern '<$TAG style={{$$$STYLES}} $$$REST>' --lang tsx path/to/src/
```

- Use `$$$` (multi-matcher) for variable-length argument lists, children, or attributes.
- Use `$NAME` (single-matcher) for a single node (identifier, expression, etc.).
- Prefer ast-grep over `rg` when searching for structural patterns (component props, hook arguments, JSX nesting) where regex would be fragile.

## Commit Discipline

- Commit your work proactively in logical chunks as you go — do not wait for the user to ask.
- Each commit should be a single coherent change: one feature, one fix, one refactor, one migration — not a grab bag of unrelated edits.
- If a task naturally breaks into multiple logical steps (e.g., add model, add controller, add tests), commit after each step rather than bundling them into one commit at the end.
- Write commit messages that explain **why**, not just what changed.
- Never combine unrelated changes in a single commit just because they happened in the same session.

## Keep diffs small

Before you report a PR, branch or stack change as ready, or before you push, use the `small-diff` skill. Do not move, extract, rename, reorder or reword code that the task does not need. Do not remove a check, constant or API field without a reason that you write in the PR.

## Presenting options

Whenever you give me options to choose from (approaches, fixes, designs), give each one:

- **Cost:** your wall-clock time, a token bucket (S < 50k, M 50–200k, L > 200k), and
  roughly how many files and lines it touches. Add how long I'd need to review it.
  These are rough ranges; don't make them look precise.
- **Target branch:** in a feature with several branches or a PR stack, the branch
  the change belongs in. That's usually the lowest branch whose PR it fits. Say if it
  needs a new branch, and if it would touch branches stacked above.

In a jj repo, trying a change is cheap. When I ask you to implement more than one of
the options, build each in its own change and bookmark, side by side, as in
"Competing alternatives" in the `jj-megamerge` skill. An alternative that takes more
than one commit and replaces a branch with others stacked above it gets its own
megamerge, with the alternative merged in at the top ("Alternative features" in the
skill), so I can judge it within the whole feature. Don't rewrite or copy the
main-line stack for it. Don't pick the winner yourself.

## New stacks include db-branch and mutineer (Homeroom)

In `~/Projects/vagrant-devenv` and its `api` checkouts, both jj repos have a
`db-branch-megamerge` bookmark: in api, the code that forks a worktree's dev DB from
db-branch; in vagrant-devenv, the db VM and the `setup.sh` fork. Until it reaches
develop/master, I'm the only one using it, and every new stack should run on it.

The api repo also has a `mutineer` bookmark (PR homeroom/api#5139): Mutineer for
mutation testing, on Ruby 3.4 so it can use Spring and fork mode. The team hasn't
accepted the dependency, but I use it everywhere, so every new api stack runs on it
too. It's api-only; vagrant-devenv stacks merge db-branch alone.

When I ask you to "create a new stack" or "create new worktrees/workspaces":

1. After `jj git fetch`, make the change you work from a merge of the revision I named
   (current trunk if I named none: `develop@origin` in api, `master@origin` in
   vagrant-devenv), `db-branch-megamerge` and, in api, `mutineer`:
   `jj new <rev> db-branch-megamerge mutineer`. In a `jj-megamerge` feature, that change
   is `<feature>-megamerge`, created with
   `jj new <feature>-start db-branch-megamerge mutineer -m "megamerge: <feature> + db-branch + mutineer"`
   (drop `mutineer` and `+ mutineer` in vagrant-devenv).
   Don't rebase `db-branch-megamerge`, `mutineer` or their stacks.
2. If the merge has conflicts, resolve them yourself in the merge change, without
   asking me. Keep both sides' intent, and run the specs the conflicted files touch.
   The resolution lives only in the merge, never in the db-branch or mutineer stack or
   a branch.
3. Put branch commits below that merge (`jj new -A <feature>-start -B <feature>-megamerge`),
   never on it or above it, so pushed branches carry no db-branch or mutineer commits.
   Never push the merge, any `db-branch-*` bookmark, or `mutineer` from a stack.

## HTTP Tool Preferences

- Prefer `httpie` (`http` command) over `curl` when writing HTTP request examples or commands.
- When writing commands that involve credentials or sensitive data, always reference them via env vars — never use placeholders like `YOUR_KEY`. Example: `Bb-Api-Subscription-Key:$BB_SUBSCRIPTION_KEY` not `Bb-Api-Subscription-Key:YOUR_KEY`.

## Agent skills

### Issue tracker

Issues tracked as local markdown files under `.scratch/`. See `docs/agents/issue-tracker.md`.

### Triage labels

Default label vocabulary (needs-triage, needs-info, ready-for-agent, ready-for-human, wontfix). See `docs/agents/triage-labels.md`.

### Domain docs

Single-context layout — `CONTEXT.md` + `docs/adr/` at repo root (created lazily). See `docs/agents/domain.md`.

# graphify
- **graphify** (`~/.claude/skills/graphify/SKILL.md`) - any input to knowledge graph. Trigger: `/graphify`
When the user types `/graphify`, invoke the Skill tool with `skill: "graphify"` before doing anything else.
