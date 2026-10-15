# Homeroom-specific shell helpers.
# Convention: every function in this file MUST be prefixed with `hr_`.

# Trigger a CircleCI pipeline with run_ci=true.
# Usage: hr_ci_trigger [project-slug] [branch]
#   project-slug defaults to $API_CIRCLE_PROJECT_SLUG
#   branch defaults to an fzf pick from remote branches
hr_ci_trigger() {
  local project="${1:-$API_CIRCLE_PROJECT_SLUG}"
  local branch="${2:-$(git branch -r --list --format='%(refname:strip=3)' | fzf)}"
  [[ -z "$project" || -z "$branch" ]] && { echo "hr_ci_trigger: project and branch required" >&2; return 1; }
  circleci run trigger --project "$project" --branch "$branch" --parameter run_ci=true
}
