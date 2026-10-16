# Examples

Rule numbers match SKILL.md.

## 2. Separate iteration from operation

```ruby
# bad
page = 1
loop do
  resp = client.students(page:)
  break if resp.empty?
  resp.each do |s|
    next if s.graduated?
    import(s)
  end
  page += 1
end

# good
def each_active_student
  return enum_for(__method__) unless block_given?

  (1..).each do |page|
    batch = client.students(page:)
    break if batch.empty?

    batch.reject(&:graduated?).each { yield _1 }
  end
end

each_active_student.each { import(_1) }
```

## 4. No business logic in callbacks

```ruby
# bad — every save (admin fix, import, spec) triggers cross-model writes and syncs
class Enrollment < ApplicationRecord
  after_save :recalculate_course_capacity
  after_save :notify_teacher, if: :saved_change_to_status?
  after_commit :sync_to_blackbaud  # grows `unless Thread.current[:skip_bb_sync]` escape hatches
end

# good — callbacks only touch the same row; side effects are explicit, set-based, after commit
class Enrollment < ApplicationRecord
  before_validation :normalize_notes
  before_save :set_paid_at, if: :will_save_change_to_status?
end

class EnrollmentCheckout
  def initialize(enrollments:, capacity: CourseCapacity, notifier: TeacherNotifier)
    @enrollments = enrollments
    @capacity = capacity
    @notifier = notifier
  end

  def call
    ApplicationRecord.transaction do
      enrollments.update_all(status: :paid, paid_at: Time.current)
      capacity.recalculate(course_ids: enrollments.select(:course_id))
      after_commit do
        notifier.new_enrollments(enrollments)
        BlackbaudSyncWorker.perform_bulk(enrollments.pluck(:id).map { [_1] })
      end
    end
  end

  private

  attr_reader :enrollments, :capacity, :notifier
end
```

## 5. DB constraints

```ruby
# bad
validates :email, presence: true, uniqueness: { scope: :organization_id }
enum :status, { pending: 0, paid: 1 }

# good — plus in the migration:
change_column_null :users, :email, false
add_index :users, %i[organization_id email], unique: true, algorithm: :concurrently
add_check_constraint :enrollments, "status IN (0, 1)", name: "enrollments_status_valid"
```

## 6. Migrations

```ruby
# bad — schema + unbatched backfill in one migration
def change
  add_column :courses, :capacity_mode, :string
  Course.find_each { |c| c.update!(capacity_mode: c.legacy_mode) }
end

# bad — new query column with no index/FK
add_reference :enrollments, :usage_plan, index: false
```

## 7. Act on sets

```ruby
# bad
def cancel(enrollment) = enrollment.update!(status: :cancelled)
course.enrollments.each { cancel(_1) }

# good
def cancel(enrollments) = enrollments.update_all(status: :cancelled, updated_at: Time.current)
cancel(course.enrollments)

# acceptable — commented deliberate choice
# Per-row jobs to avoid holding row locks across the whole season.
season.enrollments.find_each { CancelEnrollmentWorker.perform_async(_1.id) }
```

## 10. Scope / IDOR

```ruby
# bad
student = Student.find(args[:student_id])

# good
student = current_parent.students.find(args[:student_id])
```

## 11. Side effects after commit

```ruby
# bad — worker may run before commit, or for a rolled-back row
ActiveRecord::Base.transaction do
  enrollment.update!(status: :paid)
  SyncToBlackbaudWorker.perform_async(enrollment.id)
end

# good
ActiveRecord::Base.transaction do
  enrollment.update!(status: :paid)
  after_commit { SyncToBlackbaudWorker.perform_async(enrollment.id) }
end
```

## 12. Retry-safe jobs

```ruby
# bad — Stripe succeeds, update! fails, retry double-charges
def perform(installment_id)
  installment = Installment.find(installment_id)
  Stripe::PaymentIntent.create(amount: installment.amount_cents)
  installment.update!(paid_at: Time.current)
end

# good
sidekiq_options lock: :until_executed

def perform(installment_id)
  installment = Installment.find(installment_id)
  return if installment.paid_at?

  Stripe::PaymentIntent.create({ amount: installment.amount_cents },
                               { idempotency_key: "installment-#{installment.id}" })
  installment.update!(paid_at: Time.current)
end
```

## 13. Error handling

```ruby
# bad
rescue => e
  Rails.logger.error(e.message)
  nil

# good
rescue Blackbaud::Client::RateLimited, Faraday::TimeoutError
  raise # transient: let Sidekiq retry
rescue Blackbaud::Client::NotFound => e
  Sentry.capture_exception(e, extra: { attendance_id: attendance.id })
```

## 14. External API quotas

```ruby
# Blackbaud SKY API limits (as of 2026-03): https://developer.blackbaud.com/skyapi/docs/...
DAILY_QUOTA = ENV.fetch("BLACKBAUD_DAILY_QUOTA", 1000).to_i
CALLS_PER_SECOND_QUOTA = ENV.fetch("BLACKBAUD_CALLS_PER_SECOND_QUOTA", 10).to_i
```

Flag: a hardcoded limit, a default with no doc link/date, a default that doesn't match the docs without a comment explaining the margin, throttle numbers that don't use the constants.

## 15–16. Security

```ruby
# bad
field :student_id, Integer
field :stripe_customer_id, String
field :blackbaud_user_id, String

# good
field :student, Types::StudentType  # opaque ID, viewer-authorized
```

Sensitive column: `has_encrypted :ssn` (Lockbox). Bulk change on an audited model: wrap in `PaperTrailBulkRecorder.tracking(scope) { ... }`.

## 17. Untrusted input steering auth

```ruby
# bad — unsigned JWT, attacker picks post_url, response decides identity
claims = JWT.decode(token, nil, false).first
user_info = JSON.parse(post(claims["post_url"], token).body)
User.find_by(email: user_info["email"])

# good
ALLOWED_HOSTS = %w[api.blackbaud.com].freeze
uri = URI.parse(claims["post_url"])
raise InvalidToken unless uri.scheme == "https" && ALLOWED_HOSTS.include?(uri.host)
```

## 18. Role matrix

```ruby
%i[parent organizer teacher].each do |role|
  context "as #{role}" do
    # positive case for roles that may, negative (error/empty) for roles that may not
  end
end
```
