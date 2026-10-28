---
name: jj-workspaces
description: Create, work in, and remove Jujutsu (jj) workspaces colocated with Git worktrees (jj >= 0.46.0), falling back to plain `git worktree` when jj colocation is unavailable. Use when the user asks for a worktree, a workspace, a separate checkout, or an isolated copy of a repo to work on a branch, and the repo has a `.jj` directory.
---

# jj workspaces colocated with Git worktrees

Since jj 0.46.0, `jj workspace add --colocate` also creates a Git worktree for the
new workspace. The directory gets both `.jj` and a `.git` file, so jj and
Git-only tools (magit, lefthook, `git worktree list`) both work there.

When the user asks for a **worktree**, make a colocated jj workspace if it is
available. Otherwise use `git worktree add` as before.

## 1. Check availability (from the main checkout)

All three must hold:

```bash
jj workspace add --help | rg -q -- '--colocate'          # jj >= 0.46.0
jj root >/dev/null 2>&1                                  # repo is a jj repo
jj git colocation status 2>/dev/null | rg -q 'currently colocated'   # main workspace is colocated
```

If any check fails, fall back to `git worktree add`. Don't run `jj git init` or
`jj git colocation enable` to make it pass unless the user asks.

## 2. Create

Run on the host from the main checkout. Name the directory as the project's
`git worktree` instructions would name it:

```bash
jj git fetch                                   # so <base>@origin is current
jj workspace add --colocate --name <name> -r <base> ../<dir>
cd ../<dir>
jj bookmark create <branch> -r @               # only for a new branch
```

- `<base>` is a revset. For a new branch off develop, use `develop@origin`. To
  continue an existing branch, use the branch name. jj then starts a new empty
  change on top of it.
- Without `-r`, the workspace starts on the same parent as the current
  workspace's `@`.

## 3. Work in it

- Use jj for writes: `jj describe`, `jj commit`, `jj new`, `jj squash`,
  `jj rebase`. Read-only git (`status`, `log`, `diff`, `blame`) is fine. Don't
  run `git commit`, `git checkout`, `git switch` or `git rebase` here.
- Git's `HEAD` is **detached** at `@-` (the last committed change). That is
  expected. Don't "fix" it with `git checkout <branch>`.
- **Bookmarks don't move on their own.** After committing, move the branch before
  pushing, opening a PR or handing off:

  ```bash
  jj bookmark set <branch> -r @-
  jj git push -b <branch>      # only when the user asks to push
  ```

- **`jj commit` doesn't run git hooks.** If the project uses lefthook, run its
  pre-commit hooks on the change's files before you report work as done:

  ```bash
  jj diff --name-only -r @- | lefthook run pre-commit --files-from-stdin
  ```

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
jj -R ../<dir> status                       # confirm nothing uncommitted is left
jj workspace forget <name>                  # run from another workspace
rm -rf ../<dir>
git worktree prune
```

The commits stay in the repo. Abandon them (`jj abandon`) only if the user says
they don't want them.
