---
name: personal-code-review
description: Reviews a homeroom/api PR or branch diff against Daniel's personal checklist (composition, DB constraints, scope/roles, set-based ops, framework-first, external API quotas/throttling, security/ID leaks, transactions, job idempotency, callbacks, migrations, new duplication via jscpd), model-checks concurrent/temporal flows with TLA+, and drafts inline GitHub PR comments. Use when the user asks for "my review", "personal code review", or to review a homeroom PR/branch against their standards.
---

# Personal Code Review

## Workflow

1. **Get the diff.** PR: `gh pr diff <N>` + `gh pr view <N> --json title,body,headRefOid`. Branch: `git diff $(git merge-base origin/develop HEAD)...HEAD`.
2. **Read context, not just hunks.** Read files at the PR head: `git show "${HEAD_SHA}:path"`. Quote it, because zsh mangles an unquoted `$SHA:a`. Then:
   - For each changed model/migration, check `db/schema.rb` (or `db/structure.sql`) for the matching constraints.
   - For GraphQL fields, read the type's authorization.
   - For loops, jobs and shared code (validators, configs, concerns), list **every caller** and the role behind each one.
   - For job error handling, read `sidekiq_options` (the retry count).
   - Compare the PR description's claims to the diff.
   - Before suggesting code, verify the methods it calls exist. Otherwise mark them as assumptions.
   - **Duplication and complexity:** run `dup-report` in a worktree of the PR branch. Reuse the branch's existing worktree if there is one; otherwise create `api_<branch>` next to the other `api_*` worktrees.
     - `direnv exec` loads `api/.envrc` (`MAIN_GIT_DIR`, …). Lefthook's post-checkout hooks need it to copy the env files, set up the vagrant DB and graphify. Don't hide the hook output; report failed hooks to the user.
     - jscpd's semantic cache is keyed by path. A worktree's first run takes about 2 minutes; reruns take about 3 seconds.
     ```bash
     set -euo pipefail   # run as one bash script: stop at the first failure
     API=~/Projects/vagrant-devenv/api
     read HEAD_SHA BRANCH BASE_REF MERGE_SHA < <(gh pr view <N> -R homeroom/api --json headRefOid,headRefName,baseRefName,mergeCommit \
       --jq '"\(.headRefOid) \(.headRefName) \(.baseRefName) \(.mergeCommit.oid // "")"')
     git -C "$API" fetch -q origin "pull/<N>/head" "$BASE_REF"   # pull/N/head works for merged PRs whose branch was deleted
     # Merged with a merge commit, the head is already in the base branch: diff against the merge's first parent.
     if [ -n "$MERGE_SHA" ]; then git -C "$API" fetch -q origin "$MERGE_SHA"; BASE_SHA=$(git -C "$API" merge-base "$HEAD_SHA" "$MERGE_SHA^1")
     else BASE_SHA=$(git -C "$API" merge-base "$HEAD_SHA" "origin/$BASE_REF"); fi
     W=$(git -C "$API" worktree list --porcelain | awk -v b="branch refs/heads/$BRANCH" '/^worktree /{w=substr($0,10)} $0==b{print w}')
     if [ -z "$W" ]; then
       W="$(dirname "$API")/api_${BRANCH//\//-}"
       git -C "$API" show-ref -q --verify "refs/heads/$BRANCH" || git -C "$API" branch -q "$BRANCH" "$HEAD_SHA"
       direnv exec "$API" git -C "$API" worktree add "$W" "$BRANCH"
     fi
     git -C "$W" merge -q --ff-only "$HEAD_SHA"   # no-op or fails safely if the local branch diverged
     [ "$(git -C "$W" rev-parse HEAD)" = "$HEAD_SHA" ] || { echo "STOP: $W is not at the PR head; ask the user"; exit 1; }
     (cd "$W" && ~/.claude/skills/personal-code-review/scripts/dup-report "$BASE_SHA")
     ```
     The script lists clones that are new against the base and the complexity of each changed Ruby file at base vs head. Clone kinds: exact, renamed (names or literals changed), similar (`ast`: same structure, app code only; `gap`: a copy with a few lines edited), semantic. Read both sides of every clone before commenting. Apply rule 21.
     - **jscpd MCP server**, if the session has one (worktrees get it from the post-checkout hook): `dup-report` stays the source of *new* clones; the server only scans the current tree, so it can't tell new clones from old ones. Use it for two things:
       - Before suggesting an extracted helper or a rewrite, run `check_duplication` on the proposed code with `kinds: ["exact", "renamed", "similar", "semantic"]`. If it already exists, the comment says "reuse `X`" instead.
       - For context on a touched file, use `get_file_clones` (all kinds). It feeds `pre-existing` notes only.
   - **Concurrency:** if the diff has concurrent or temporal behavior (UI + Sidekiq/cron on the same records, check-then-act, state changing during a time window, retries), model-check it with TLA+ per [TLA.md](TLA.md) before going on. Never mention the model in the review; report its findings as normal comments.
3. **Apply the rules that fit the diff.** Report violations only; the review body may say in one line which areas were checked and found clean. If you're unsure, ask the question in the comment instead of asserting.
   - **Severity:** lower the default when a rule only loosely fits.
   - **Pre-existing issues:** label them `pre-existing` and make them a nit or put them in the body. Exception: the PR makes the issue load-bearing (e.g. it removes the other guard), or it's a security hole; then use the normal severity.
   - **Findings outside the checklist** (bugs, stale docs) are welcome.
4. **Draft inline comments in Daniel's voice: follow [VOICE.md](VOICE.md).** One per finding, anchored to the most specific changed line (`path`, `line`, `side: RIGHT`).
   - Severity (the defaults in brackets below) decides the wording and the order, never a tag.
   - A finding with no line in the diff (e.g. a missing DB constraint or a missing spec) goes in the review body.
5. **Create a pending (draft) review.** Only the user can see it. They edit and submit it themselves; never submit it for them.
   - **Check first:** GitHub allows one pending review per user per PR. Look for one with `gh api repos/homeroom/api/pulls/<N>/reviews --jq '.[] | select(.state=="PENDING") | .id'`. If one exists, stop and ask the user whether to delete it or skip.
   - **Create:** `gh api repos/homeroom/api/pulls/<N>/reviews --method POST --input review.json` with `{"commit_id": headRefOid, "body": ..., "comments": [...]}`. **Omit `event`**: that's what keeps the review pending. The body starts with `Claude reviewer bot on behalf of Daniel Luna`.
   - **Report:** give the PR link, the number of comments, and the one-line summary of each.
   - **Merged/closed PRs:** don't create a review; show the draft in the terminal instead.
6. **Follow up on unsure findings.** For each hedged comment, investigate (read the callers, the data in the follower DB, or run the spec), then reply in its thread *inside the pending review* with a terse summary ("Checked: only `GeneratePayoutsWorker` calls this, so it's safe."). Also post any long spec that VOICE.md moved to a follow-up.
   - Get thread IDs: `gh api graphql -f query='{repository(owner:"homeroom",name:"api"){pullRequest(number:<N>){reviewThreads(first:100){nodes{id comments(first:1){nodes{databaseId}}}}}}}'` and match `databaseId` to the comment IDs from step 5.
   - Reply: `gh api graphql -f query='mutation($t:ID!,$r:ID!,$b:String!){addPullRequestReviewThreadReply(input:{pullRequestReviewThreadId:$t,pullRequestReviewId:$r,body:$b}){comment{id}}}' -f t=<thread id> -f r=<review node_id> -f b=<reply>`.
   - If GitHub rejects the reply, show it in the terminal instead.

## Rules

Default severity is in brackets. Good/bad examples are in [REFERENCE.md](REFERENCE.md).

**Design**
1. **Composition over inheritance** [should-fix]: no new custom modules/concerns for reuse. Inject dependencies through the initializer, use `delegate` (`allow_nil:` when a dependency is optional, `prefix:` when names clash), and follow the Law of Demeter (no long chains). See the "Composition over inheritance" section of CLAUDE.local.md.
2. **Separate iteration from operation** [should-fix]: if a loop mixes paging/fetching/filtering with per-item work, extract an `Enumerator` (`enum_for`) that yields the items.
3. **Framework/gem first** [should-fix]: if there's a Rails or installed-gem construct, propose it instead of hand-rolled code. E.g. `find_each`/`in_batches` instead of manual offset SQL, `upsert_all`/activerecord-import, pagy, business_time, ice_cube, discard, normalize_attributes, sidekiq-unique-jobs, after_commit_everywhere, rails_param.
4. **No business logic in callbacks** [should-fix]: flag callbacks that write other records, enqueue jobs, send mail, call APIs, or branch on caller context. Allowed: same-row normalization and derived columns. Move the rest into an explicit service.

**Data**
5. **DB makes invalid states impossible** [blocker]: every validation, enum, and AASM state needs a matching DB constraint (NOT NULL, unique index, FK, CHECK). A validation with no constraint is a smell. Exceptions: encrypted/virtual attributes, and rules that depend on role. Don't flag those.
6. **Migrations** [should-fix]: keep schema and data migrations separate. Batch backfills (`in_batches`), preferably in a rake task/job. Columns used in new FKs/`where`/`order` get indexes (`algorithm: :concurrently`) and `foreign_key: true`.
7. **Act on sets** [should-fix]: write operations to accept a relation or collection, not a single record, so scope can widen later. Prefer relation ops (`update_all`, `insert_all`, `where`) over load + `each`. Exception: deliberate per-row iteration to avoid long locks (e.g. Sidekiq fan-out), and it must be commented.
8. **N+1** [should-fix]: flag associations traversed per item in loops/GraphQL fields without preload or a dataloader.
9. **Time** [should-fix]: `Time.current`/`Date.current`, never `Time.now`/`Date.today`. Use the site's time zone explicitly when comparing against local schedules. Specs use `travel_to`.

**Behavior**
10. **Scope of the operation** [blocker]: ask who and what it applies to. Behavior that should differ by role (parent/organizer/teacher/admin), Flipper flag, org setting, or record state must be explicit.
    - Guard relaxed or removed in shared code: check each caller and role.
    - Branch on one state: go through the others (terminal and in-flight).
    - Many-to-many records (one config serving several sites): an edit from one owner must not affect the others.
    - Values derived automatically (slugs, defaults) need a recovery path for blank input or collisions.
    - Flag unscoped `Model.find(client_input)` (IDOR); find through the current user/org's association.
11. **Atomicity and side effects** [blocker]: related writes go in one transaction. Jobs, mail and external calls inside a transaction move to `after_commit` (after_commit_everywhere). Check that save results and guards actually gate the code that follows.
12. **Jobs are retry-safe** [blocker]: a re-run must give the same result (idempotency keys for Stripe/external writes, guards on already-done state). Use sidekiq-unique-jobs `lock:` when concurrent runs conflict.
13. **Error handling** [should-fix]: rescue specific classes. Never swallow silently: re-raise, or report to Sentry with context. In jobs, retry transient errors and discard/report permanent ones.
    - `retry: 0`/cron jobs that suppress errors need a signal for sustained failure (a Sentry cron monitor, or an alert on N consecutive failures).
    - Global changes (`before_send`, `excluded_exceptions`, log levels): state everything they affect.
14. **External APIs** [should-fix]: wrap in a client object. Limits stated in comments (max window, page size) must be enforced in code or handled by splitting the request. Quotas are env-backed constants whose default is the documented limit, with a comment giving the doc URL and an "as of" date: `DAILY_QUOTA = ENV.fetch("BLACKBAUD_DAILY_QUOTA", 1000).to_i`. The Throttleable/redis-throttle config reads those constants. New or changed client methods get VCR specs (`spec/cassettes/`). Cassettes need representative, non-empty data with secrets and PII redacted.

**Security**
15. **No ID leaks** [blocker]: API/GraphQL never exposes raw integer PKs or third-party IDs (Stripe, Blackbaud, Veracross) to viewers who don't need them. Use opaque IDs.
16. **Sensitive data** [blocker]: "sensitive" means auth/SSO config, secrets, PII and money. New GraphQL fields with sensitive data are gated by role. Sensitive columns are encrypted with Lockbox (`has_encrypted`). Changes to sensitive/financial models are audited via PaperTrail (`PaperTrailBulkRecorder` for bulk ops).

17. **Untrusted input steering auth or outbound calls** [blocker]: verify JWTs and signatures (never `JWT.decode(t, nil, false)` for a trust decision). Allowlist outbound URLs/hosts that come from client input (SSRF). Never derive identity from a response the client can redirect.

**Specs and hygiene**
18. **Role matrix** [should-fix]: when the change depends on the user's role or grants new access, specs cover each relevant app-level role with positive and negative cases.
19. **Specs must be able to fail** [should-fix]: assertions must fail on empty or nil data (e.g. `not_to be_empty` before `all(...)`). Flag negative cases that are deleted or flipped without a replacement negative case.
20. **Description and docs** [nit]: the PR description matches the diff, and comments/docs on components the PR changes are still true.
21. **Duplication and complexity** [should-fix], from `dup-report`:
    - **Fixing a clone:** if it copies code that already exists, reuse that code by injecting it as a collaborator. Only extract a new class when neither side is a natural home. Never a module or concern.
    - **Semantic clones:** often a reimplementation of an existing helper. Say "this does what `X` (path:line) already does".
    - **Spec clones** (`[spec]`): nit, at most one comment per spec file grouping its clones. Suggest `let`/`before`/shared helpers.
    - **Complexity** (`<-- FLAG`): name the method that grew and suggest extracting it into a collaborator.
    - **Skip:** pairs that are boilerplate by convention (GraphQL type fields, migration DSL).
