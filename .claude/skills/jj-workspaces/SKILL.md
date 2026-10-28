---
name: jj-workspaces
description: Create, work in, and remove Jujutsu (jj) workspaces colocated with Git worktrees (jj >= 0.46.0), committing with plain git so hooks run while jj records every edit in the background. Falls back to `git worktree` when jj colocation is unavailable. Use when the user asks for a worktree, a workspace, a separate checkout, or an isolated copy of a repo to work on a branch, and the repo has a `.jj` directory.
---

# jj workspaces colocated with Git worktrees

Since jj 0.46.0, `jj workspace add --colocate` also creates a Git worktree for the
new workspace. The directory gets both `.jj` and a `.git` file, so jj and
Git-only tools (magit, lefthook, `git worktree list`) both work there.

The point is jj's background snapshots: with the watchman trigger on, jj records
every file change as it happens, so any edit can be found again in
`jj evolog` / `jj op log`. **Commits still go through git**, so git hooks
(lefthook) run as usual.

When the user asks for a **worktree**, make a colocated jj workspace if it is
available. Otherwise use `git worktree add` as before.

## 1. Check availability (from the main checkout)

All three must hold:

```bash
jj workspace add --help | rg -q -- '--colocate'                    # jj >= 0.46.0
jj root >/dev/null 2>&1                                            # repo is a jj repo
jj git colocation status 2>/dev/null | rg -q 'currently colocated' # main workspace is colocated
```

If any check fails, fall back to `git worktree add`. Don't run `jj git init` or
`jj git colocation enable` to make it pass unless the user asks.

Background snapshots also need `jj debug watchman status` to say "Background
snapshotting is currently active" (run it inside the new workspace). If it
doesn't, still use the workspace, and tell the user the watcher is off.

## 2. Create

Run on the host from the main checkout. Name the directory as the project's
`git worktree` instructions would name it:

```bash
jj git fetch
jj workspace add --colocate --name <name> -r <base> ../<dir>
cd ../<dir>
git switch -c <branch>        # new branch, starting at <base>
git switch <branch>           # or: existing branch
```

- `<base>` is a revset. For a new branch off develop, use `develop@origin`. To
  continue an existing branch, use the branch name.
- **Switch the branch before staging anything.** jj imports the new git
  `HEAD` and resets the index when it does.

## 3. Work in it

Use git for everything that writes history: `git add`, `git commit`,
`git rebase`, `git push` (only when the user asks to push). Hooks run, and the branch moves
with each commit. jj imports the commits on its next snapshot.

- Don't use jj to write history in the same workspace (`jj commit`, `jj describe`,
  `jj new`, `jj squash`, `jj rebase`). That detaches git's `HEAD` and leaves
  the branch behind.
- Use jj to read and recover:
  - `jj evolog -r @` lists the snapshots taken since the last commit.
    `jj file show -r <snapshot> <path>` shows a file as it was in one of them.
  - `jj op log` shows every snapshot and import.
  - `jj restore --from <commit> <paths>` brings back a file from one of them.
- Partial staging (`git add <some files>`) survives background snapshots.
- If any jj command says **"The working copy is stale"**, a background snapshot
  raced another command. Recover like this, and don't throw anything away until
  you have checked both revisions:

  ```bash
  jj workspace update-stale
  jj log -r 'divergent()'          # a stale update can leave @ divergent
  jj diff --summary -r <change>/0  # compare the two; keep the one with more changes
  jj diff --summary -r <change>/1
  ```

  Then restore the missing files with `jj restore --from <fuller commit>` and
  abandon the other revision with `jj abandon <commit>`.

## 4. Inspect

```bash
jj workspace list                   # every workspace and its @
jj log -r 'default@ | <name>@ | ::<name>@ ~ ::trunk()'
git worktree list                   # the workspace also shows up here
```

## 5. Remove

`jj workspace forget` removes the Git worktree metadata but **leaves the
directory**. Delete the directory yourself, and only after checking it has
nothing left to keep:

```bash
git -C ../<dir> status                      # confirm nothing uncommitted is left
jj workspace forget <name>                  # run from another workspace
rm -rf ../<dir>
git worktree prune
```

The commits stay in the repo and on the branch.
