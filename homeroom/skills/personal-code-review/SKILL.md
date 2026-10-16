---
name: personal-code-review
description: Reviews a homeroom/api PR or branch diff against Daniel's personal checklist (composition, DB constraints, scope/roles, set-based ops, framework-first, external API quotas/throttling, security/ID leaks, transactions, job idempotency, callbacks, migrations) and drafts inline GitHub PR comments. Use when the user asks for "my review", "personal code review", or to review a homeroom PR/branch against their standards.
---

# Personal Code Review

## Workflow

1. **Get the diff.** PR: `gh pr diff <N>` + `gh pr view <N> --json title,body,headRefOid`. Branch: `git diff $(git merge-base origin/develop HEAD)...HEAD`.
2. **Read context, not just hunks.** For each changed model/migration, check `db/schema.rb` (or `db/structure.sql`) for the matching constraints. For new GraphQL fields, read the type's authorization. For loops/jobs, read the callers.
3. **Apply every rule below.** Only report violations. Stay silent on rules that pass. If you're unsure, ask the question in the comment instead of asserting.
4. **Draft inline comments.** One per finding, anchored to the most specific changed line (`path`, `line`, `side: RIGHT`). Body format:
   ````
   **[blocker|should-fix|nit] <Rule name>** — <what's wrong and the concrete failure>.
   ```ruby   (or ```suggestion when it's a drop-in replacement of the anchored lines)
   <concrete rewrite>
   ```
   ````
   A finding with no line in the diff (e.g. a missing DB constraint or a missing spec) goes in the review body.
5. **Show the draft to the user. Post only after they confirm:**
   `gh api repos/homeroom/api/pulls/<N>/reviews --method POST --input review.json` with `{"commit_id": headRefOid, "event": "COMMENT", "body": ..., "comments": [...]}`. Never post on merged/closed PRs; show the draft only.

## Rules

Default severity is in brackets. Good/bad examples are in [REFERENCE.md](REFERENCE.md).

**Design**
1. **Composition over inheritance** [should-fix]: no new custom modules/concerns for reuse. Inject dependencies through the initializer, use `delegate` (`allow_nil:` when a dependency is optional, `prefix:` when names clash), and follow the Law of Demeter (no long chains). See the "Composition over inheritance" section of CLAUDE.local.md.
2. **Separate iteration from operation** [should-fix]: if a loop mixes paging/fetching/filtering with per-item work, extract an `Enumerator` (`enum_for`) that yields the items.
3. **Framework/gem first** [should-fix]: if there's a Rails or installed-gem construct, propose it instead of hand-rolled code. E.g. `find_each`/`in_batches` instead of manual offset SQL, `upsert_all`/activerecord-import, pagy, business_time, ice_cube, discard, normalize_attributes, sidekiq-unique-jobs, after_commit_everywhere, rails_param.
4. **No business logic in callbacks** [should-fix]: flag callbacks that write other records, enqueue jobs, send mail, call APIs, or branch on caller context. Allowed: same-row normalization and derived columns. Move the rest into an explicit service.

**Data**
5. **DB makes invalid states impossible** [blocker]: every validation, enum, and AASM state needs a matching DB constraint (NOT NULL, unique index, FK, CHECK). A validation with no constraint is a smell.
6. **Migrations** [should-fix]: keep schema and data migrations separate. Batch backfills (`in_batches`), preferably in a rake task/job. Columns used in new FKs/`where`/`order` get indexes (`algorithm: :concurrently`) and `foreign_key: true`.
7. **Act on sets** [should-fix]: write operations to accept a relation or collection, not a single record, so scope can widen later. Prefer relation ops (`update_all`, `insert_all`, `where`) over load + `each`. Exception: deliberate per-row iteration to avoid long locks (e.g. Sidekiq fan-out), and it must be commented.
8. **N+1** [should-fix]: flag associations traversed per item in loops/GraphQL fields without preload or a dataloader.
9. **Time** [should-fix]: `Time.current`/`Date.current`, never `Time.now`/`Date.today`. Use the site's time zone explicitly when comparing against local schedules. Specs use `travel_to`.

**Behavior**
10. **Scope of the operation** [blocker]: ask who and what it applies to. Behavior that should differ by role (parent/organizer/teacher/admin), Flipper flag, org setting, or record state must be explicit. Flag unscoped `Model.find(client_input)` (IDOR); find through the current user/org's association.
11. **Side effects after commit** [blocker]: jobs, mail, and external calls inside a transaction must move to `after_commit` (after_commit_everywhere).
12. **Jobs are retry-safe** [blocker]: a re-run must give the same result (idempotency keys for Stripe/external writes, guards on already-done state). Use sidekiq-unique-jobs `lock:` when concurrent runs conflict.
13. **Error handling** [should-fix]: rescue specific classes. Never swallow silently: re-raise, or report to Sentry with context. In jobs, retry transient errors and discard/report permanent ones.
14. **External APIs** [should-fix]: wrap in a client object. Quotas are env-backed constants whose default is the documented limit, with a comment giving the doc URL and an "as of" date: `DAILY_QUOTA = ENV.fetch("BLACKBAUD_DAILY_QUOTA", 1000).to_i`. The Throttleable/redis-throttle config reads those constants. New or changed client methods get VCR specs (`spec/cassettes/`).

**Security**
15. **No ID leaks** [blocker]: API/GraphQL never exposes raw integer PKs or third-party IDs (Stripe, Blackbaud, Veracross) to viewers who don't need them. Use opaque IDs.
16. **Sensitive data** [blocker]: new GraphQL fields with PII/financial data are gated by role. Sensitive columns are encrypted with Lockbox (`has_encrypted`). Changes to sensitive/financial models are audited via PaperTrail (`PaperTrailBulkRecorder` for bulk ops).

**Specs**
17. **Role matrix** [should-fix]: specs cover each relevant role with both positive and negative cases.
