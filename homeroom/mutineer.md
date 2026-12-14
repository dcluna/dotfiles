# Mutation testing with Mutineer (Homeroom API)

These rules apply ONLY when working in:

- `/Users/danielluna/Projects/vagrant-devenv/api/**`
- `/Users/danielluna/Projects/vagrant-devenv/api_*/**`

Mutineer mutates one line at a time and runs the specs that cover it. A mutant
that the specs still pass on ("survivor") is a behaviour the specs do not pin
down. Use it to check that the specs you wrote actually catch regressions.

Upstream docs: https://davidteren.github.io/mutineer/ (agent loop:
`agentic-coding.html`, JSON schema: `json-schema.html`). Local source:
`~/ghq/github.com/davidteren/mutineer` (check out the tag that matches
`Gemfile.lock` before you read it — `main` documents features we don't have).

## Prerequisites

- Ruby >= 3.4 (Mutineer's own requirement). The branch must have `ruby "3.4.x"`
  in the Gemfile and `mutineer` in the `:test` group. If `bin/bundle exec
  mutineer --version` fails, stop and tell the user; do not install Ruby or
  gems on the host.
- `.mutineer.yml` at the api root sets `rails: true`, `framework: rspec`,
  `timeout: 60` and requires `spec/mutineer/marshal_load_keywords.rb`. Do not
  remove that require (see "Known problems").
- The worktree's test DB must exist. If the run fails with
  `database "dashboard_test_<worktree>_" does not exist`:
  `RAILS_ENV=test bin/rails db:create db:schema:load` (inside vagrant).

## How to run

Everything runs inside vagrant, through `direnv exec`, with the **worktree's
own `bin/bundle`** and `RAILS_ENV=test`:

```sh
cd /Users/danielluna/Projects/vagrant-devenv
vagrant ssh -- "cd /vagrant/<api-dir> && direnv exec . bash -lc '\
  RAILS_ENV=test bin/bundle exec mutineer run \
    app/graphql/app2/student/mutations/student_toggle_log_entry_pin.rb \
    --test app/graphql/app2/student/specs/student_toggle_log_entry_pin_spec.rb \
    --threshold 90 --format json --output tmp/mutineer/run.json'" \
  > /tmp/claude-files/mutineer.log 2>&1
```

- Use `bin/bundle`, never bare `bundle`. `/vagrant/api/bin` is on the guest
  PATH, and rbenv picks the Ruby from the *script's* directory, so bare
  `bundle` in a worktree runs the main tree's Ruby and fails with
  `Your Ruby version is X, but your Gemfile specified Y`.
- Always pass `--test` explicitly, one flag per spec file. Mutineer's
  auto-pairing follows the Minitest `test/` layout and does not find our
  colocated `app/graphql/app2/**/specs/*_spec.rb` files.
- Mutate the source file(s) the change touched, not whole directories. Runs
  are serial (see below): each mutant costs one boot-free fork plus the spec
  run, roughly 4–5 s for a short GraphQL spec.
- Scope to the branch's changes with `--since develop` (or the PR base).
  Under `--since` the baseline score-drop check is skipped; new survivors
  still fail.
- Write reports under `tmp/mutineer/` (gitignored). `.mutineer/` is the
  coverage cache; it is gitignored too.
- Redirect stdout/stderr to `/tmp/claude-files/` and read the JSON file, not
  the log. Progress and warnings go to stderr; the boot noise (Sidekiq
  deprecations, `already initialized constant`) is expected.
- Preview the mutants without running specs: add `--dry-run`.

### Operators

The operator list comes from a `.mutineer.yml`. Pass `--operators` only when
no config file in use lists them: the flag replaces the file's list.

Mutineer reads the nearest `.mutineer.yml`, walking up from the current
directory and stopping at `$HOME`. Inside vagrant, a run from
`/vagrant/<api-dir>` checks `/vagrant/<api-dir>/.mutineer.yml`, then
`/vagrant/.mutineer.yml`, then `/`; it never reaches `/home/vagrant`.
`/vagrant/.mutineer.yml` is a relative link to this repo's `.mutineer.yml`
(through the `/ghq` mount), which lists every Tier 1 and Tier 2 operator,
`chain_link` included. A checkout's own `.mutineer.yml` replaces it entirely.

Before a run, find the file in use and whether it lists operators:

```sh
cd /Users/danielluna/Projects/vagrant-devenv
for f in <api-dir>/.mutineer.yml .mutineer.yml; do
  [ -f "$f" ] && { echo "in use: $f"; grep -q '^operators:' "$f" && echo "lists operators" || echo "no operators"; break; }
done
```

- `in use: .mutineer.yml` with operators (the usual case for a checkout on
  Ruby < 3.4): pass no `--operators`.
- A checkout's own file without `operators:` (the in-process setup above),
  or no file at all: pass the list from this repo's file, read inside
  vagrant:

  ```
  --operators $(ruby -ryaml -e 'puts YAML.load_file("/vagrant/.mutineer.yml")["operators"].join(",")')
  ```

`mutineer --list-operators` prints the full set for the installed version.

## Agent loop

1. Write the spec(s) and code as usual (TDD, GraphQL helpers, `db_scenario`
   — the testing skill still applies).
2. Run Mutineer on the touched sources with `--format json --output
   tmp/mutineer/run.json --threshold <target>`. Keep `fail_fast` off.
3. Accept the run ONLY when ALL hold:
   - exit code is `0`
   - `summary.score` is not `null`
   - `summary.score >= <target>` (and `summary.survived == 0` if every
     mutant must die — the score is rounded)
   - `summary.errored == 0` and `no_verdict` is empty
4. For each entry in `survivors[]` (it has `id`, `file`, `line`, `subject`,
   `operator`, `diff`): add or tighten a spec so it **fails under that diff**.
   Assert observable behaviour through GraphQL (the mutation's response
   payload, a follow-up query), not internals. Do not touch the source to
   "kill" a mutant unless the mutant exposes dead code.
5. Re-run. Stop after 3 attempts on the same mutant id and report it to the
   user instead of looping.

Read the other buckets before writing specs:

| JSON key | Meaning | Action |
|---|---|---|
| `survivors` | specs pass on the mutant | strengthen specs |
| `no_coverage` | no `--test` file reaches the line | add a spec or pass the right `--test` |
| `no_verdict` / `summary.errored` | harness failure | fix the harness, do not write specs |
| `ran_at_load` | class-body/initializer code | out of score; ignore |
| `ignored` | suppressed equivalent mutants | nothing |

### Exit codes

- `0` — score >= threshold (or no threshold) and no baseline regression.
- `1` — below threshold, nothing scorable and something broke, >10% no
  verdict, baseline regression, or runtime error.
- `2` — usage error (bad flag, bad path).

**Always pass `--threshold`.** Without it, a run where every mutant errored
exits `0` with `score: null` — that is "no score", never success.

## Equivalent mutants

Some mutants can never be killed (the mutated code behaves identically).
Suppress them so the loop terminates, and tell the user which ones you
suppressed and why:

- Preferred: add the mutant `id` under `ignore:` in `.mutineer.yml`
  (bare ids only — the `{ id:, reason: }` mapping needs Mutineer 1.7+).
- Inline `# mutineer:disable-line <operator>` is a tool directive and is
  allowed despite the no-comments rule, but prefer the config list.

Never suppress a mutant just because a spec is hard to write. Ask the user.

## Known problems (Mutineer 1.6.0)

- **Rails 6.1 + `Marshal.load` kwargs.** Mutineer decodes worker results with
  `Marshal.load(data, freeze: true)`. ActiveSupport 6.1 prepends
  `MarshalWithAutoloading#load(source, proc = nil)`, which treats the kwargs
  hash as the proc, so every mutant ends in
  `no_verdict: worker result unreadable: NoMethodError: undefined method
  'call' for an instance of Hash`. `spec/mutineer/marshal_load_keywords.rb`
  (loaded via `.mutineer.yml` `require:`) drops the kwargs. Remove it after
  the Rails upgrade.
- **Serial only.** RSpec + PostgreSQL is not supported by `--daemon`, so
  `--rails` forces `--jobs 1`. Do not pass `--daemon` or `--jobs`.
- **Shared test DB.** A Mutineer run uses the worktree's test DB like an
  rspec process. Do not run rspec and Mutineer at the same time in the same
  worktree; if you must, give one of them a different `TEST_ENV_NUMBER`.
- **No `init`, `triage` or `migrate` subcommands** in 1.6.0 — only `run`.
  The upstream site documents newer releases.
- `--format` takes one value per run. For a JSON report and an HTML report,
  run twice (the second run reuses the coverage cache).

## Reporting to the user

Show: score, killed/survived/total, each survivor's `subject`, `line`,
`operator` and `diff`, and what spec you added for it. Point to
`tmp/mutineer/*.html` when you generated one (`--format html --output
tmp/mutineer/<name>.html`); it is self-contained and opens in a browser at
`/Users/danielluna/Projects/vagrant-devenv/<api-dir>/tmp/mutineer/<name>.html`.
