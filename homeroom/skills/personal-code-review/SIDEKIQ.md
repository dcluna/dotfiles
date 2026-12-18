# Sidekiq

Rules for workers, `perform_async` call sites, and anything that runs inside a job. homeroom/api runs Sidekiq 6.5 with sidekiq-unique-jobs, redis-throttle, sidekiq-cron and after_commit_everywhere. Workers inherit from `ApplicationWorker`.

Before you apply these, read the worker's `sidekiq_options`, along with any defaults it inherits from `ApplicationWorker`, and every `perform_async`/`Sidekiq::Client.push` call site.

## Rules

Default severity is in brackets.

S1. **Jobs are retry-safe** [blocker]: a re-run must give the same result. Use idempotency keys for Stripe and other external writes, and guard on state that's already done. When concurrent runs conflict, use sidekiq-unique-jobs `lock:` (`ApplicationWorker.unique_job`).

S2. **Terminal states come from the dead set** [blocker]: only a job that has exhausted its retries and gone to the dead set may mark a record as permanently failed. Do that in `sidekiq_retries_exhausted`, never in `perform`. A failure written in `perform` cuts the retries short, so a transient error becomes final.

S3. **Rescuing in `perform` is a smell** [should-fix]: Sidekiq treats a `perform` that returns normally as a success. A rescue that doesn't re-raise turns a failure into a success: no retry, no dead-set entry, no sidekiq-failures record. Let the error raise. Exceptions:
   - Rescue, add context (Sentry, a log line), then re-raise.
   - Rescue a specific class whose outcome is a valid end state (e.g. the record was deleted, so there's nothing to do). Comment why.

S4. **Enqueue failures surface** [should-fix]: a `perform_async` whose error is rescued and dropped means the work never happens and nobody finds out. Let it raise, or report it with context.

S5. **Args are small, resolved, and serializable** [should-fix]: pass ids and plain values. Args go through a JSON round-trip, so symbols come back as strings and objects can't be serialized.
   - Resolve identity and authorization at enqueue time, then pass the resolved principal (a user id, or an explicit guest marker). Don't pass the request env or controller context for the job to redo auth.
   - **Security:** args are stored as plain text in Redis and shown in the Sidekiq UI and on sidekiq-failures pages. Never pass tokens, cookies, headers, or PII beyond ids. A request env carries all of these [blocker].

S6. **Concurrency and throttling are configurable** [should-fix]: a hardcoded value is a smart default that each worker can override. Where callers really differ (per org, per integration, per mutation type), each call can override it too. Precedent:
   - Per worker: `ApplicationWorker.unique_job(**overrides)` merges overrides over `DEFAULT_LOCK_OPTIONS`.
   - Per call: `AsyncMethod` pushes with its own queue and lock options through `Sidekiq::Client.push` (`app/lib/async_method.rb`, ~L42-49). `Worker.set(queue: ...)` also works per call.
   - Limits that come from external APIs follow Rule 14 (env-backed constants with a doc link).

S7. **Routing is visible in Sidekiq** [should-fix]: put the queue, retry count and lock in `sidekiq_options` or push options, where the Sidekiq UI shows them. Not in the args, or in logic inside `perform` that reroutes or re-enqueues.

S8. **Error signal for jobs that don't retry** [should-fix]: a job with `retry: 0`, or a cron job that suppresses errors, needs a signal for sustained failure (a Sentry cron monitor, or an alert on N consecutive failures).

S9. **Specs run like production** [should-fix]: inline Sidekiq skips the JSON round-trip and the retry flow.
   - Specs that pass symbol keys or objects as args hide S5 bugs. Assert on string keys, or use `Sidekiq::Testing.fake!` and run with the serialized args.
   - Test-only wrappers around job output (indifferent hashes, extra conversions) let a symbol lookup pass in specs and return nil in prod.
   - Cover `sidekiq_retries_exhausted` directly: call `described_class.sidekiq_retries_exhausted_block.call(job, error)`.

## Examples

### S1. Retry-safe

```ruby
# bad - Stripe succeeds, update! fails, retry double-charges
def perform(installment_id)
  installment = Installment.find(installment_id)
  Stripe::PaymentIntent.create(amount: installment.amount_cents)
  installment.update!(paid_at: Time.current)
end

# good
unique_job

def perform(installment_id)
  installment = Installment.find(installment_id)
  return if installment.paid_at?

  Stripe::PaymentIntent.create({ amount: installment.amount_cents },
                               { idempotency_key: "installment-#{installment.id}" })
  installment.update!(paid_at: Time.current)
end
```

### S2-S3. Terminal state from the dead set

```ruby
# bad - first error marks it failed and returns normally: no retry, Sidekiq records success
def perform(mutation_id)
  AsyncMutation.run(mutation_id)
rescue StandardError => e
  AsyncMutation.complete_permanent_failure(mutation_id)
end

# good - retries run; only a job that died marks the mutation failed
sidekiq_retries_exhausted do |job, _ex|
  AsyncMutation.complete_permanent_failure(job["args"].first)
end

def perform(mutation_id)
  AsyncMutation.run(mutation_id)
end
```

### S5. Args

```ruby
# bad - the request env (cookies, auth headers) goes into Redis; the job redoes auth
AsyncMutationWorker.perform_async(mutation.id, request.env.slice(...))

# good - auth happens at enqueue time; the job gets the resolved principal
AsyncMutationWorker.perform_async(mutation.id, current_user&.id)
```

### S6-S7. Defaults with overrides, visible routing

```ruby
# bad - fixed concurrency; queue chosen inside perform
class AsyncMutationWorker < ApplicationWorker
  CONCURRENCY = 5
  def perform(mutation_id, queue_name) = ...
end

# good - default in sidekiq_options, overridden per worker or per call
class AsyncMutationWorker < ApplicationWorker
  sidekiq_options queue: :async_mutations
  unique_job(lock: :until_executing)
end

AsyncMutationWorker.set(queue: :checkout).perform_async(mutation.id, user_id)
```
