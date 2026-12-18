# frozen_string_literal: true

require "rubocop"
require "rubocop/rspec/expect_offense"
require "rubocop/rspec/support"
require_relative "../cops/no_computed_expected_value"

RSpec.describe CustomCops::NoComputedExpectedValue do
  include RuboCop::RSpec::ExpectOffense

  let(:config) { RuboCop::Config.new("CustomCops/NoComputedExpectedValue" => { "Enabled" => true }) }

  subject(:cop) { described_class.new(config) }

  context "a let computed from the code under test" do
    it "registers an offense where include asserts it" do
      expect_offense(<<~RUBY)
        let(:one_class) { (enrollment_view(organizer, enrollment, ["purchaseAmount"])["purchaseAmount"] / classes).ceil(2) }

        it "refunds one class" do
          expect(enrollment_view(organizer, enrollment, ["refundsTotal"])).to include("refundsTotal" => one_class)
                                                                                                        ^^^^^^^^^ Assert a literal expected value. `one_class` computes it, which re-implements the code under test.
        end
      RUBY
    end

    it "registers an offense where have_attributes asserts it" do
      expect_offense(<<~RUBY)
        let(:discounted) { template.list_price * 0.7 }

        it { expect(breakdown).to have_attributes(familiesReceive: discounted) }
                                                                   ^^^^^^^^^^ Assert a literal expected value. `discounted` computes it, which re-implements the code under test.
      RUBY
    end

    it "registers an offense where be_within(...).of asserts it" do
      expect_offense(<<~RUBY)
        let!(:half) { order.total / 2 }

        it { expect(total).to be_within(0.01).of(half) }
                                                 ^^^^ Assert a literal expected value. `half` computes it, which re-implements the code under test.
      RUBY
    end
  end

  context "a local variable computed in the same example" do
    it "registers an offense where the matcher uses it" do
      expect_offense(<<~RUBY)
        it "charges the balance" do
          installment_balance = standard.listPrice - 100
          expect(result.balance).to eq(installment_balance)
                                       ^^^^^^^^^^^^^^^^^^^ Assert a literal expected value. `installment_balance` computes it, which re-implements the code under test.
        end
      RUBY
    end
  end

  context "arithmetic inside the matcher" do
    it "registers an offense on the whole argument" do
      expect_offense(<<~RUBY)
        it { expect(order.total).to eq(course.price * 0.9) }
                                       ^^^^^^^^^^^^^^^^^^ Assert a literal expected value. `course.price * 0.9` computes it, which re-implements the code under test.
      RUBY
    end
  end

  context "expected values that are not computed from the code under test" do
    it "does not register an offense for a literal let" do
      expect_no_offenses(<<~RUBY)
        let(:one_class) { 21.25 }

        it { expect(view).to include("refundsTotal" => one_class) }
      RUBY
    end

    it "does not register an offense for a value read back without arithmetic" do
      expect_no_offenses(<<~RUBY)
        let(:before) { order_view(order)["total"] }

        it { expect(order_view(order)["total"]).to eq(before) }
      RUBY
    end

    it "does not register an offense for arithmetic on literals" do
      expect_no_offenses(<<~RUBY)
        let(:one_class) { (170.0 / 8).ceil(2) }

        it { expect(view).to include("refundsTotal" => one_class) }
      RUBY
    end

    it "does not register an offense for arithmetic on fixed dates and the lets built from them" do
      expect_no_offenses(<<~RUBY)
        let(:course_start) { Date.new(2026, 11, 2) }
        let(:second_monday) { course_start + 7 }

        it { expect(enrollment.start_date).to eq(second_monday + 1) }
      RUBY
    end

    it "does not register an offense for time arithmetic" do
      expect_no_offenses(<<~RUBY)
        it { expect(enrollment.expires_at).to eq(Time.current + 2.days) }
      RUBY
    end

    it "does not register an offense for string concatenation" do
      expect_no_offenses(<<~RUBY)
        it { expect(course.name).to eq(site.name + " camp") }
      RUBY
    end

    it "does not register an offense for a computed let used outside a matcher" do
      expect_no_offenses(<<~RUBY)
        let(:one_class) { order.total / 2 }

        it { organizer.refund(amount: one_class) }
      RUBY
    end
  end
end
