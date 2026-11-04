# Sourced by the hr_wt_* scripts. Takes the worktree dir (default: cwd) as $1,
# cds into it and sets MAIN_GIT_DIR (the main api checkout) and VAGRANT_DIR.
# Works without direnv, e.g. in a worktree made by worktrees/setup.sh.

cd "${1:-.}"

MAIN_GIT_DIR=$(cd "$(git rev-parse --path-format=absolute --git-common-dir)/.." && pwd)
if [[ $PWD == "$MAIN_GIT_DIR" ]]; then
  echo "$PWD is the main checkout, not a worktree" >&2
  exit 1
fi

VAGRANT_DIR=$(cd "$MAIN_GIT_DIR" && while [[ $PWD != / ]]; do
  if [[ -f Vagrantfile ]]; then echo "$PWD"; break; fi
  cd ..
done)

WORKTREE_NAME=$(basename "$PWD")
