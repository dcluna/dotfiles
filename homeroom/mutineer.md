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

## Pick the mode

Mutineer itself needs Ruby >= 3.4. Check the checkout's `Gemfile.lock`:

| `Gemfile.lock` | Mode | Section |
|---|---|---|
| has `mutineer (` (app on Ruby >= 3.4) | in-process (`--rails`), the default | "How to run" |
| no `mutineer`, app on Ruby < 3.4 | external (`--test-command`) | "Apps on Ruby < 3.4" |

### Concerns: methods in an `included do` block

In-process mode cannot load a mutant of a method defined inside an `included`
or `prepended` block, under `--strategy reload` or `redefine`: the block does
not run again in a class that already includes the concern. Mutineer reports
those mutants as `unplaceable` and leaves them out of the score; only
`--test-command` runs them (Mutineer CHANGELOG, #256). Methods in the concern's
module body are fine in-process. Example:
`App2::Enrollment::Mutations::Shared::EnrollmentUpsert` defines all its
methods in `included do`, so an in-process run on it skipped 19 of 33 mutants.

Split the run by source file:

1. Run every source in-process, as in "How to run".
2. Collect the files that have `unplaceable[]` entries
   (`jq -r '[.unplaceable[].file] | unique[]' tmp/mutineer/run.json`), or find
   them up front with `rg -n '^\s*(included|prepended) do' <file>`.
3. Run only those files again in external mode ("Apps on Ruby < 3.4"), with
   their specs and a separate `--output`.
4. Report the two scores separately. The external score is an upper bound and
   does not merge with the in-process one.

The split is per file, not per mutant: `--only` takes one subject, and there
is no flag that runs a list of mutant ids. A file with methods both inside and
outside the block runs whole in step 3.

Never install Ruby or gems on the host. Never add `mutineer` to the Gemfile of
an app on Ruby < 3.4 — its `required_ruby_version` makes the bundle fail.

## Prerequisites (in-process mode)

- `bin/bundle exec mutineer --version` works inside vagrant. If it fails,
  stop and tell the user.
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

## Apps on Ruby < 3.4 (external mode)

Upstream: https://github.com/davidteren/mutineer#apps-on-ruby--34. Mutineer
runs on Ruby 3.4.11 (installed in the VM by rbenv), and runs the specs as a
**subprocess on the app's own Ruby** via `--test-command`. It edits the
source file in place for each mutant and restores it afterwards.

One-time setup inside vagrant (Mutineer as a global gem of Ruby 3.4.11, not
in the app's bundle):

```sh
vagrant ssh -- "rbenv versions --bare | grep -qx 3.4.11 || rbenv install 3.4.11; \
  RBENV_VERSION=3.4.11 gem list -i mutineer -v 1.6.0 || RBENV_VERSION=3.4.11 gem install mutineer -v 1.6.0"
```

Per checkout, keep Mutineer's lock files out of git without touching the
committed `.gitignore`:

```sh
exclude="$(git rev-parse --git-common-dir)/info/exclude"
grep -qx '.mutineer/' "$exclude" 2>/dev/null || echo '.mutineer/' >> "$exclude"
```

Run:

```sh
cd /Users/danielluna/Projects/vagrant-devenv
vagrant ssh -- "cd /vagrant/<api-dir> && direnv exec . bash -lc '\
  RBENV_VERSION=3.4.11 RAILS_ENV=test mutineer run \
    app/graphql/app2/student/mutations/student_toggle_log_entry_pin.rb \
    --test app/graphql/app2/student/specs/student_toggle_log_entry_pin_spec.rb \
    --framework rspec \
    --test-command \"bin/bundle exec rspec %{files}\" \
    --threshold 90 --format json --output tmp/mutineer/run.json'" \
  > /tmp/claude-files/mutineer.log 2>&1
```

- `RBENV_VERSION=3.4.11` selects Ruby for the **Mutineer** process only.
  Mutineer unsets `RBENV_VERSION`, `BUNDLE_*`, `GEM_*` and `RUBY*` in the
  child and puts the rbenv shims first, so `bin/bundle` resolves the app's
  `.ruby-version`. Use `bin/bundle` (relative path — there is no shell, so
  no `KEY=val` prefixes and no `&&` inside `--test-command`).
- `%{files}` is required; it expands to the `--test` paths.
- Do not pass `--rails`, `--boot`, `--daemon`, `--jobs` or
  `--strategy redefine`: they are rejected or forced off on this path. If a
  `.mutineer.yml` with `rails: true` exists, the run exits 2 (Mutineer has no
  flag to override the file). In a checkout on Ruby >= 3.4 (the "Concerns"
  split above), move it aside for the run and put it back afterwards, from an
  empty scratch change so no snapshot records the move:
  `mv .mutineer.yml .mutineer.yml.off; <run>; mv .mutineer.yml.off .mutineer.yml`.
  There the app's own bundle has Mutineer, so run `bin/bundle exec mutineer`
  without `RBENV_VERSION=3.4.11`.
- `--timeout` is ignored: Mutineer times the unmutated run first and derives
  the per-mutant limit from it.
- Mutineer sets `DISABLE_SPRING=1` for the child, so the Spring/`mutex_m`
  boot problem does not apply here.
- Before the mutants, Mutineer runs the unmutated specs (smoke check) and
  stops if they are not green. A `RubyVersionMismatch` in that check means
  the child picked up Ruby 3.4.11 — report it; don't work around it with a
  wrapper without asking.
- After the run, `git status` must show the source file unchanged. If a run
  was killed mid-mutant, the next run restores the leftovers; tell the user
  if the file is still mutated.

What changes in the results:

- **Slow:** the app boots for every mutant (full Rails + spec run per mutant,
  tens of seconds each). Mutate one file at a time.
- **No coverage narrowing:** every mutant runs every `--test` file, and there
  is no `no_coverage` bucket — an uncovered line counts as a survivor. Pass
  only the specs for the file you mutate.
- **Upper-bound score:** an infrastructure failure in the child (DB down,
  boot error) is scored as a kill. Read the log for boot errors before you
  trust a high score, and never compare this score or a baseline from it
  with an in-process (`--rails`) run.
- The Rails 6.1 `Marshal.load` shim is not needed: Mutineer does not boot
  Rails in its own process here.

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
| `unplaceable` | the strategy cannot load the mutant (a method in a concern's `included` block) | re-run those files with `--test-command`, do not write specs |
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
