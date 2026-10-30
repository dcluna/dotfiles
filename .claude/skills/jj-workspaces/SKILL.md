---
name: jj-workspaces
description: Create, work in, and remove Jujutsu (jj) workspaces colocated with Git worktrees (jj >= 0.46.0), committing with jj and running lefthook's pre-commit hooks by hand, since jj doesn't run git hooks. Falls back to `git worktree` when jj colocation is unavailable. Use when the user asks for a worktree, a workspace, a separate checkout, or an isolated copy of a repo to work on a branch, and the repo has a `.jj` directory.
---

# jj workspaces colocated with Git worktrees

Since jj 0.46.0, `jj workspace add --colocate` also creates a Git worktree for the
new workspace. The directory gets both `.jj` and a `.git` file, so Git-only tools
(magit, lefthook, `git worktree list`) still work there.

When the user asks for a **worktree**, make a colocated jj workspace if it is
available. Otherwise use `git worktree add` as before.

Write history with jj only. Don't mix in `git commit`, `git switch` or
`git rebase` (jj FAQ: "Should I colocate my repository?"). Read-only git
(`status`, `log`, `diff`, `blame`) is fine.

## 1. Check availability (from the main checkout)

All three must hold:

```bash
jj workspace add --help | rg -q -- '--colocate'                    # jj >= 0.46.0
jj root >/dev/null 2>&1                                            # repo is a jj repo
jj git colocation status 2>/dev/null | rg -q 'currently colocated' # main workspace is colocated
```

If any check fails, fall back to `git worktree add`. Don't run `jj git init` or
`jj git colocation enable` to make it pass unless the user asks.

## 2. Create

Run on the host from the main checkout. Name the directory as the project's
`git worktree` instructions would name it:

```bash
jj git fetch
jj workspace add --colocate --name <name> -r <base> ../<dir>
cd ../<dir>
jj bookmark create <branch> -r @     # only for a new branch
```

`<base>` is a revset. For a new branch off develop, use `develop@origin`. To
continue an existing branch, use the branch name, and jj starts a new empty
change on top of it.

jj doesn't run git's `post-checkout` hook, so setup that `git worktree add`
triggers (copying env files and so on) won't happen. If the repo defines a
`wsadd` alias (`jj config get aliases.wsadd`), use
`jj wsadd ../<dir> --name <name> -r <base>` instead of `jj workspace add`. It
creates the workspace and runs that setup.

## 3. Work in it

- Git's `HEAD` is **detached** at `@-`. That's expected, so don't "fix" it with
  `git switch`.
- **jj doesn't run git hooks.** Before each `jj commit`, run lefthook's
  pre-commit hooks on the files the change touches. Deleted files are left out,
  as lefthook does for `{staged_files}`:

  ```bash
  jj diff --name-only | while read -r f; do [ -e "$f" ] && printf '%s\0' "$f"; done \
    | lefthook run pre-commit --files-from-stdin
  ```

  The list must be NUL-separated, because lefthook reads a newline-separated
  list as one path. If the workspace has an `.envrc`, run lefthook as
  `direnv exec . lefthook …`, so it picks up settings such as
  `LEFTHOOK_CONFIG`. A non-zero exit means a hook failed. Fix the problem and run
  it again before committing. Skip this step if the workspace has no lefthook
  config (`lefthook.yml` and friends). If the repo defines a `precommit` alias
  (`jj config get aliases.precommit`), run `jj precommit` instead; it does all of
  this.
- Commit: `jj commit -m "<message>"`.
- **Bookmarks don't move on their own.** After committing, move the branch:
  `jj bookmark set <branch> -r @-`.
- Push only when the user asks: `jj git push -b <branch>`. Pre-push hooks don't
  run, and many of them can't run here, because they read the current branch
  from `HEAD`, which is detached. Tell the user that pre-push hooks were
  skipped.
- To see past states of the working copy, use `jj evolog -r @` and `jj op log`.
  jj snapshots the working copy every time a jj command runs.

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
