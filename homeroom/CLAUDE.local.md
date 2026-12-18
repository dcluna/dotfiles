## graphify

This project has a knowledge graph at graphify-out/ with god nodes, community structure, and cross-file relationships.

Rules:
- For codebase questions, first run `graphify query "<question>"` when graphify-out/graph.json exists. Use `graphify path "<A>" "<B>"` for relationships and `graphify explain "<concept>"` for focused concepts. These return a scoped subgraph, usually much smaller than GRAPH_REPORT.md or raw grep output.
- If graphify-out/wiki/index.md exists, use it for broad navigation instead of raw source browsing.
- Read graphify-out/GRAPH_REPORT.md only for broad architecture review or when query/path/explain do not surface enough context.
- After modifying code, run `graphify update .` to keep the graph current (AST-only, no API cost).

## Test Setup: GraphQL Helpers Required

All test setup MUST use the GraphQL helpers defined in `spec/support/graphql_helpers/`.
FactoryBot is forbidden for domain objects (enrollments, orders, payments, carts, etc.).

See `/Users/danielluna/Projects/vagrant-devenv/api/.claude/skills/testing/SKILL.md` for the full rules and
`/Users/danielluna/Projects/vagrant-devenv/api/spec/support/graphql_helpers/README.md` for the complete helper API, or the equivalent in the relative path if you are in a worktree (e.g., one of the api_ directories under /Users/danielluna/Projects/vagrant-devenv/)

### Why

GraphQL helpers exercise real application code paths — mutations, callbacks,
denormalized join-table syncs — that FactoryBot silently bypasses. Tests built
on factories can pass while hiding bugs that only surface in production.

### What "use GraphQL helpers" means

```ruby
# WRONG — bypasses business logic
let(:enrollment) { create(:enrollment, :paid, course: course, parent: parent, student: student) }

# RIGHT — exercises the real checkout flow
let!(:organizer) { create_organizer }
let!(:site)      { organizer.create_site.first }
let!(:season)    { organizer.create_season(:enrolling_season, :schedule_session, site:).first }
let!(:course)    { organizer.create_course(:season_rate, :approved_course, site:, season:).first }
let!(:parent)    { create_parent }
let!(:student)   { parent.create_student.first }
let!(:enrollment) do
  parent.add_to_cart(course:, student:)
  parent.accept_terms_of_service
  parent.add_credit_card(token: "test", update_cart_payment_service: true)
  parent.checkout(payment_method: "pm_card_visa")
end
```

### When factories are acceptable

The only exception is entities that are **never created through the UI** — for
example, records seeded by background jobs or data migrations. Even then, prefer
GraphQL helpers if a helper exists for the entity.

If the existing helpers do not cover the setup you need, **stop and ask the user**
for instructions before falling back to FactoryBot. Do not invent workarounds.

### Reference commit

See [8635867904](https://github.com/homeroom/api/commit/86358679044348bee6736af21ff6cb40b029fc85)
("Refactor student_log_entry_spec to use GQL helpers") for a concrete before/after
example of converting FactoryBot setup to GraphQL helpers.

## Linking to code

Whenever you write about code for someone else to read (PR comments, review replies,
PR descriptions, Slack messages, docs), link every piece of code you mention:
commits, files, line ranges, specs and examples.

- Link the commit itself, not just the PR. "Lives in #5202" is not enough; write
  "lives in #5202, in [abc1234567](https://github.com/homeroom/api/commit/<full-sha>)".
- Code on `develop` or `master` may be linked by branch. Anything else must be
  pinned to a commit hash, since branches get rebased, force-pushed and deleted:
  `https://github.com/homeroom/api/blob/<full-sha>/spec/foo_spec.rb#L158-L170`,
  not `.../blob/my-branch/spec/foo_spec.rb#L158`.
- Use the full SHA in the URL and a 10-character short SHA as the link text.
- Push the commit before linking it, and check that it is reachable from the
  branch the comment is about (see below).

### Checking that linked commits are still reachable

A rebase or amend that is force-pushed after a comment was posted orphans the
commits that comment links. GitHub keeps serving orphaned commits for a while, so
a link that opens is not proof: check that the commit is an ancestor of the branch
tip on GitHub.

Run this check at the end of any long chain of work: a series of background
agents, a rebase, a force-push, or several rounds of review fixes. Run it
before you report the work as done, after the last push:

```sh
pr=5165
branch=$(gh pr view $pr -R homeroom/api --json headRefName -q .headRefName)
{ gh api --paginate repos/homeroom/api/pulls/$pr/comments --jq '.[].body'
  gh api --paginate repos/homeroom/api/issues/$pr/comments --jq '.[].body'
  gh pr view $pr -R homeroom/api --json body -q .body
} | rg -o 'homeroom/api/(commit|blob)/[0-9a-f]{7,40}' | sed 's#.*/##' | sort -u |
  while read -r sha; do
    state=$(gh api "repos/homeroom/api/compare/$sha...$branch" --jq .status 2>/dev/null) || state=missing
    echo "$sha $state"
  done | rg -v ' (ahead|identical)$'
```

Each line it prints is a broken link: `diverged` means the commit is no longer on
the branch, and `missing` means GitHub doesn't have it at all. A link to another
PR's commit (e.g. #5202) shows as `diverged` here. Check that one against its own
PR's branch.

For every broken link, find the commit that replaced it on the branch (match by
subject with `git log origin/$branch --format='%H %s'`). If the replacement isn't
pushed yet, push it first. Then edit the comment so the link points to the new
commit; don't post a new comment. If there is no replacement (the change was
dropped or squashed away), say so in the comment instead of leaving the dead link.

Good: https://github.com/homeroom/api/pull/5165#discussion_r4461949164 (each change
links its commit). Bad: https://github.com/homeroom/api/pull/5165#discussion_r4462553719
(it points to #5202 and names a spec file and example, but links neither the commit
nor the file).

## Test setup: Sidekiq job calls

In the specs, Sidekiq inline mode is already set for most specs, unless explicitly changed. When some test's behavior depends on a background job, assert that it is executed:

```ruby
      expect_any_instance_of(SyncCourseTeamMembersWorker).to receive(:perform).and_call_original
      organizer.upsert_course(
        { season_id: season.id },
        organizer.extract_course_attributes(course: course).merge(teacher_ids: [teacher.id.to_s])
      )
```

You don't need to assert that the job is executed if the behavior under test does not require it.

## Development database

If you need to investigate production data but the queries you generate might be dangerous (e.g., they might take too many locks or run for too long) use the database set in LOCAL_DUMP_DB. If it is empty, let the user know (it should never be empty).

That value is set via direnv in one of the api directories. You can retrieve its value by activating direnv and running:

```sh
env | grep -i LOCAL_DUMP_DB
```

## Follower database

If you need to investigate up-to-date production data, you can use the following command (in the host machine, not inside vagrant) to access it:

```sh
psql service=follower
```

This is a read-only DB that mirrors the data currently in production. You should use that to get the most up-to-date information about the data in the system.

## Test credit cards

Whenever you need a fictitious credit card to pay in the app (a test plan, a browser check, a checkout in the local app), use one of the Stripe test card numbers from https://docs.stripe.com/testing. `4242 4242 4242 4242` accepts any payment, as long as its expiry date is in the future. Any CVC and ZIP work.

Never pay with a card already saved in the dump; always use a Stripe test card.

## Writing specs

Spec files should avoid mutating state manually (via update!, update_columns or similar), all state modifications should go through GraphQL. If that is not possible, warn the user and provide options, including options that avoid these direct state modifications.

## Mutation testing (Mutineer)

Mutation testing is expensive (minutes to hours per run). Run it once, when the feature is fully built and its specs pass — not after each spec or commit. Then run Mutineer on the source files the feature changed, with the specs that cover them, before you report the work as done. Follow `$HOME/ghq/github.com/dcluna/dotfiles/homeroom/mutineer.md`.

Pick the mode by checking whether this checkout has Mutineer in its bundle. Run on the host, from the api root:

```sh
rg -q '^    mutineer \(' Gemfile.lock && echo installed
```

- Installed (app on Ruby >= 3.4): use the in-process mode ("How to run" in `mutineer.md`).
- Not installed (app on Ruby < 3.4): use the external `--test-command` mode ("Apps on Ruby < 3.4" in `mutineer.md`, from https://github.com/davidteren/mutineer#apps-on-ruby--34). Do not add the gem to the Gemfile or change the app's Ruby version to get it.

## Linting

- Before finishing, check what you changed with `bundle exec rubocop --changed --format json`.
- Fix offenses with `bundle exec rubocop -a FILES`. Don't use `-A` unless asked.
- If an offense is unclear, run `bundle exec rubocop --explain Department/CopName`.
- Don't edit `.rubocop.yml` or `.rubocop_todo.yml` to make offenses go away,
  and don't regenerate the todo file.
- When an offense has to stay, disable the cop on that line and say why:
  `# rubocop:disable Department/CopName -- the reason`.

Use Rubocop's MCP server. It should already be configured.

Do not stage/commit lines unrelated to your changes.

## Composition over inheritance

Avoid use of custom modules in Ruby code, preferring composition whenever possible.

You should follow the Law of Demeter and avoid long method chains. Method calls should live in their own class, even if they're just delegated to another method.

Unclear delegation (where the same method exists in more than one dependency) should use the prefix: option to disambiguate, or use method delegation where it directly references the delegated object.

An example of what I'd like to see:

```ruby
class SomeClass
  def initialize(dep1:, dep2: nil)
    @dep1 = dep1
    @dep2 = dep2
    # store the references to the dependencies
  end

  delegate :frobnicate, to: :dep1 # preferably use the Law of Demeter and keep all calls "local", avoiding long method chains
  delegate :buzzify, to: :dep2, allow_nil: true # when the dependency can be nil, always set the allow_nil option
  delegate :depify, to: :dep1, prefix: 'dep1' # when a method is present in more than one dependency, use the prefix: option to clearly state where it belongs
  delegate :create, to: SomeOtherClass # reference class methods using LoD too

  # you can use methods to delegate, too:

  def super_depify(arg)
    depified = dep1_depify(arg)
    if depified.can_augment?
      depified.augment!
    end
  end

  private

  attr_reader :dep1, :dep2 # use the reader methods to mention them, even if kept private
end
```

Avoid creating modules for code reuse, since they are a different form of inheritance and can pollute the namespace of an object. Using existing modules is OK, as long as the composition approach is worse (when in doubt, ask the user).

## Branches and features (jj megamerge)

Do new work in the main `api` checkout (`/Users/danielluna/Projects/vagrant-devenv/api`),
not in a worktree per branch. Follow the `jj-megamerge` skill
(`~/.claude/skills/jj-megamerge/SKILL.md`):

- When you begin new work, create `<feature>-start` on `develop@origin` and an empty
  `<feature>-megamerge` on top of it.
- Every branch for that feature descends from `<feature>-start` and ends in
  `<feature>-megamerge`, so `jj log -r '<feature>-start::<feature>-megamerge'`, or my
  majutsu log buffer, shows all of it before it reaches develop.
- Push only the branch bookmarks. Never push `<feature>-start`, `<feature>-megamerge`
  or the megamerge commit.

When I ask you to continue a feature, find its pair with `jj bookmark list '*-megamerge'`
instead of starting a new one.

## Creating worktrees

Create a separate folder only when the work needs one: another agent is editing the main
checkout at the same time, or the branch needs its own server or database. Use a
colocated jj workspace whose `@` is a change inside the feature, as in "When a separate
folder is necessary" in the `jj-megamerge` skill. Here, on the host:

```sh
cd /Users/danielluna/Projects/vagrant-devenv/api
jj git fetch
jj new --no-edit -A <feature>-start -B <feature>-megamerge -m "<message>"
jj wsadd ../api-<name> --name api-<name> -r <feature>-start
jj -R ../api-<name> edit <change-id>
jj -R ../api-<name> bookmark create <branch> -r @
```

`jj wsadd` runs `homeroom/jj-workspace-add` from the dotfiles. It creates the
colocated workspace, then runs the lefthook `post-checkout` that `git worktree add`
would (copy-env-files, VM databases, graphify, jscpd baseline). If the alias is
missing, set it from the main `api` checkout:

```sh
jj config set --repo aliases.wsadd '["util", "exec", "--", "/Users/danielluna/ghq/github.com/dcluna/dotfiles/homeroom/jj-workspace-add"]'
```

If an existing workspace or git worktree is missing `.dir-locals.el`, `.envrc`, `.mcp.json`
and the other copied files, rerun the copy from the main `api` checkout. It runs only
`copy-env-files`; `--all` runs every post-checkout hook, including `setup-vagrant-db`,
which reloads the schema and wipes that worktree's dev DB:

```sh
jj wssetup ../api-<name>
jj config set --repo aliases.wssetup '["util", "exec", "--", "/Users/danielluna/ghq/github.com/dcluna/dotfiles/homeroom/jj-workspace-setup"]'   # if missing
```

Commit with jj, following "Committing with jj" below.

Then run the VM-side setup against that directory. `setup.sh` sees the directory
already exists, skips `git worktree add`, and does the rest (worktree lock, `.envrc`,
databases). Pass `--as <name>` when `<name>` differs from `<branch>`, so it finds
`api-<name>`:

```sh
cd /Users/danielluna/Projects/vagrant-devenv
vagrant ssh -- "cd /vagrant && ./worktrees/setup.sh api <branch> --as <name>"
```

To tear it down, run `worktrees/teardown.sh` as usual, then on the host
`jj workspace forget api-<name>` from the main `api` checkout.

If jj colocation isn't available, use the git steps below.

Always create git worktrees from the host, never from inside the vagrant VM.
A worktree created inside the VM (for example `vagrant ssh -- "./worktrees/setup.sh ..."`)
records `/vagrant/...` paths in git's metadata, so `git worktree list` and other
tools on the host cannot resolve it.

```sh
cd /Users/danielluna/Projects/vagrant-devenv/api
git worktree add ../api-<name> -b <branch> develop
```

Then run only the container-side setup (databases, bundle) inside the VM against
the existing directory, e.g.
`vagrant ssh -- "cd /vagrant/api-<name> && direnv exec . bash -lc 'bin/rails db:create'"`.

If a worktree was already created from inside the VM, fix it from the host:

```sh
git -C /Users/danielluna/Projects/vagrant-devenv/api worktree repair /Users/danielluna/Projects/vagrant-devenv/api-<name>
git -C /Users/danielluna/Projects/vagrant-devenv/api worktree list   # must show the /Users/... path
```

## Committing with jj

jj never runs git hooks. Before you finish a change (with `jj new`, `jj edit`, or by
reporting it done), run the pre-commit hooks from `lefthook.yml` and `homeroom/lefthook-local.yml`
on the change's files:

```sh
jj precommit                      # all pre-commit hooks
jj precommit --command rubocop    # extra args go to `lefthook run`
```

Move on only when it exits 0. If a hook fails, fix the cause and run it again; don't
skip hooks unless I say so. `jj precommit` runs `homeroom/jj-precommit` from the
dotfiles. If the alias is missing, set it from the main `api` checkout:

```sh
jj config set --repo aliases.precommit '["util", "exec", "--", "/Users/danielluna/ghq/github.com/dcluna/dotfiles/homeroom/jj-precommit"]'
```

## Rebasing

In a jj checkout, rebase in place with jj, as in "Rebase onto a newer base" in the
`jj-megamerge` skill. Run the affected specs on the result. If it's wrong, undo it
with `jj undo` (or `jj op restore <op-id>`, from `jj op log`), then report every
conflict you resolved and how.

The steps below are only for a checkout where git is the only option. Before
rebasing there, suggest that I convert it to a colocated jj repo, and wait for my
answer:

- A plain git repo: `jj git init --colocate` from its root.
- A non-colocated jj repo: `jj git colocation enable`.
- A git worktree of the api repo: no conversion. Its branch is visible from the main
  `api` checkout (run `jj git import` there), so do the rebase there with jj.

If I say no, never rebase a branch in place. Whenever a task calls for a rebase
(onto develop, onto another branch, or an interactive reorder), do it on a copy:

1. From the host, create a copy worktree on a temporary branch that starts at the branch tip:

   ```sh
   git -C /Users/danielluna/Projects/vagrant-devenv/api worktree add ../api-<branch>-rebase -b <branch>-rebase <branch>
   ```

2. Run the rebase in that worktree. Resolve every conflict there, and run the affected specs
   against the result before you touch the original branch.
3. Only when the rebased copy works, move the original branch to it with `git reset`, so the
   change is visible in the reflog. In the original worktree, use `git reset --keep <new-commit>`;
   it refuses to run if it would overwrite uncommitted changes. Never `git reset --hard` over
   uncommitted work.
4. Remove the copy worktree and delete the temporary branch:

   ```sh
   git -C /Users/danielluna/Projects/vagrant-devenv/api worktree remove ../api-<branch>-rebase
   git branch -D <branch>-rebase
   ```

5. Report every conflict you resolved and how.

## TLA+ models

Whenever you model a flow in TLA+ (the `tlaplus-*` skills, a code review, or a
concurrency question), follow
`/Users/danielluna/ghq/github.com/dcluna/dotfiles/homeroom/skills/personal-code-review/TLA.md`:

- Models live in `/Users/danielluna/Projects/tla-models/<Flow>/`, one folder per
  domain flow (`<Flow>/<Flow>.tla`, `MC.cfg`, `scenarios/*.cfg`, `README.md`). Extend
  the existing model when the work touches the same flow. Never put models in an api
  checkout or worktree, including `docs/`.
- Model in PlusCal, one `process` per actor, with fix toggles as boolean `CONSTANT`s.
- Make sure `MC.cfg` reproduces the bug before trusting a passing scenario.
- Run with `~/.claude/skills/personal-code-review/scripts/run-tlc /Users/danielluna/Projects/tla-models/<Flow>`
  and copy its table into the README.
- Commit every model change locally in `/Users/danielluna/Projects/tla-models` (no push).

Only the "In the review" section of TLA.md is specific to code reviews; the rest applies
to any modeling work.

## Local gem versions

I use ghq (https://github.com/x-motemen/ghq) to store local copies of some gems I use and like to reference.

The ghq directory is in /Users/danielluna/ghq/. If you need to inspect any gem's source code, try looking there for source code of any of the gems you want to inspect.

## Org-mode tracking of larger projects

Whenever you work on many worktrees in the same conversation (more than 2), keep track of all of the worktrees you have and the TODO / DONE / IN-PROGRESS states for the work items in that worktree in an Org file under ~/Projects/. There should only be one Org per conversation - that should work even for forked conversations.

The worktrees should include a orgit link to them. An example would be:

```org
[[orgit:~/Projects/vagrant-devenv/api-cpseason/][~/Projects/vagrant-devenv/api-cpseason/ (magit-status)]]
```

Main idea is to keep track of all the work done in a certain conversation in the Org-mode file.
