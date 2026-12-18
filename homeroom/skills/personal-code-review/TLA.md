# Concurrency checks (TLA+)

Model-check flows with concurrent or temporal behavior before writing the review. The models are a private tool: **never mention TLA+, models or TLC in the review.** Only their findings and fixes appear.

## When

Model the flow when the diff has any of these shapes:
- A UI action (GraphQL mutation) and a Sidekiq job, or a cron job, read or write the same records.
- Check-then-act: a validator reads, then a later write depends on what it read.
- State that can change during a time window: a session ends, a plan window closes, a token expires, a payout moves on.
- Retries, duplicate enqueues, or a crash between steps (e.g. after a Stripe call, before `update!`).

Skip it for read-only changes, refactors that don't change behavior, and single-transaction code that has no concurrent writer.

## Where

`/Users/danielluna/Projects/tla-models/<Flow>/`: one long-lived model per domain flow (e.g. `UsageCharging`, `PlanChange`, `BlackbaudSync`). Extend the existing model when a PR touches the same flow. Leave `UsageDoubleCharge/` as is.

```
<Flow>/
  <Flow>.tla          # PlusCal + translation
  MC.cfg              # current production behavior: every fix toggle FALSE
  scenarios/<pr-N-slug>.cfg   # one per fix combination worth checking
  README.md           # what's modeled, step -> code map, abstractions, PR history, latest result table
```

## How to model

Follow `UsageDoubleCharge/UsageDoubleCharge.tla`:
- **Language and actors:** PlusCal, with one `process` per actor (mutation, worker, cron, clock). The header comment names the actors and the race.
- **Atomicity:** one label is one atomic step. A read and the write that depends on it go in **separate labels**, unless a row lock, advisory lock or unique constraint makes them atomic. Model those explicitly, e.g. `await lockHolder = "none"`, or a unique index as an atomic check-and-insert.
- **Code map:** each label cites its code: `\* app/workers/record_usage_worker.rb:42`.
- **Retries and crashes:** model a crash as `either <step> or skip` followed by a retry. Model a duplicate enqueue as `process Worker \in 1..2`. Respect `sidekiq_options` (`retry: 0` means no retry).
- **Time windows:** a `Clock` process advances a bounded `now` (e.g. `now < MaxTick`). Guards read `now`, like the code does.
- **Keep the state space tiny:** 1–2 records, 2–3 ticks. If TLC times out, shrink it.

## Properties

Safety invariants only, named in domain terms (`NoDoubleCharge`, `NoOrphanConfig`, `SeatsNeverOversold`). Before trusting a result, **make sure the model can fail.** `MC.cfg` must reproduce the suspected bug. If every config holds, check that the invariant isn't vacuous by breaking a guard on purpose.

## Fixes

Each candidate fix is a boolean `CONSTANT` that the spec branches on, like `RecordChecksClaim` and `SharedLock`. Write one `scenarios/*.cfg` per combination worth checking, then run:

```bash
~/.claude/skills/personal-code-review/scripts/run-tlc /Users/danielluna/Projects/tla-models/<Flow>
```

It prints `holds` or `violated: <every broken invariant>` for each config. The folder name must match the spec (`<Flow>/<Flow>.tla`). Copy the table into the README.

Prefer, in this order:
1. A **design** that removes the race: a unique constraint on the claim, one writer for the state, an idempotent upsert, a state-machine guard enforced in the DB.
2. The smallest combination of local fixes that holds.

If the passing fix is complex, say so and offer the simplest partial mitigation; complex fixes won't get implemented.

## Commit

After **every** change to a model, commit it locally in `/Users/danielluna/Projects/tla-models` (no push). Stage only that flow's source files: the `.tla`, `.cfg` and `README.md`. TLC output is gitignored.

```
<Flow>: <what changed> (homeroom/api#<N>)

TLC: MC violated NoDoubleCharge; check+lock holds; check alone / lock alone violated.
```

## In the review

Add one comment in [VOICE.md](VOICE.md)'s shape, without mentioning the model. The interleaving is the example:

````
What stops <bad outcome> when <actor A> and <actor B> overlap?

1. <actor> <does/reads X>.
2. <actor> <does/reads Y>.
3. ...

<Obvious fix> alone isn't enough - <one line why>. Can we <short design-level fix>?

```ruby
<minimal code>
```

With that, step 2 <behaves this way> and <bad outcome> can't happen.
````

If every config holds, there's nothing to report. Say nothing.
