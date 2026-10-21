# Local API coding rules

These rules apply ONLY when editing paths matching:

- `/Users/danielluna/Projects/vagrant-devenv/api/**`
- `/Users/danielluna/Projects/vagrant-devenv/api_*/**`

@/Users/danielluna/Projects/vagrant-devenv/api/CLAUDE.local.md

# Git rules

NEVER commit test files with non-test files together. ALWAYS keep test files in separate commits from the changes they are supposed to test.

# Host shell environment

Host development tooling is configured for zsh, not bash.

- Commands that depend on the user toolchain, PATH, rbenv, direnv, or Git hooks MUST run through zsh.
- For commands inside a direnv project, use:

  ```sh
  zsh -lic 'direnv exec . <command>'
  ```

- Setting the command's working directory does not load `.envrc`; `direnv exec .` is still required.
- If a hook or tool is missing from PATH, NEVER bypass the hook. Retry through the configured zsh and direnv environment.
- Vagrant commands must continue to follow the repository's documented `vagrant ssh` and guest-side `direnv exec` conventions.
