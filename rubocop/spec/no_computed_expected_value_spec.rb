# frozen_string_literal: true

require "rubocop"
require "rubocop/rspec/expect_offense"
require "rubocop/rspec/support"
require_relative "../cops/no_computed_expected_value"

RSpec.describe CustomCops::NoComputedExpectedValue do
  include RuboCop::RSpec::ExpectOffense

  let(:config) do
    RuboCop::Config.new(
      "CustomCops/NoComputedExpectedValue" => {
        "ReaderMethods" => ['_view\z', '_breakdown\z']
      }
    )
  end

  subject(:cop) { described_class.new(config) }

  context "a let computed from the response" do
    it "registers an offense where include asserts it" do
      expect_offense(<<~RUBY)
        let(:one_class) { (enrollment_view(organizer, enrollment, ["purchaseAmount"])["purchaseAmount"] / classes).ceil(2) }

        it "refunds one class" do
          expect(enrollment_view(organizer, enrollment, ["refundsTotal"])).to include("refundsTotal" => one_class)
                                                                                                        ^^^^^^^^^ Assert a literal expected value. `one_class` is computed from the response under test, so it moves with a wrong response.
        end
      RUBY
    end

    it "registers an offense where have_attributes asserts it" do
      expect_offense(<<~RUBY)
        let(:one_class) { refund_breakdown(enrollment: enrollment)["familiesReceive"] * 0.25 }

        it { expect(breakdown).to have_attributes(familiesReceive: one_class) }
                                                                   ^^^^^^^^^ Assert a literal expected value. `one_class` is computed from the response under test, so it moves with a wrong response.
      RUBY
    end

    it "registers an offense where be_within(...).of asserts it" do
      expect_offense(<<~RUBY)
        let!(:half) { order_view(order)["total"] / 2 }

        it { expect(total).to be_within(0.01).of(half) }
                                                 ^^^^ Assert a literal expected value. `half` is computed from the response under test, so it moves with a wrong response.
      RUBY
    end
  end

  context "arithmetic on the response inside the matcher" do
    it "registers an offense on the whole argument" do
      expect_offense(<<~RUBY)
        it { expect(total).to eq(order_view(order)["total"] / 2) }
                                 ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ Assert a literal expected value. `order_view(order)["total"] / 2` is computed from the response under test, so it moves with a wrong response.
      RUBY
    end
  end

  context "expected values that are not computed from the response" do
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

    it "does not register an offense for a computed let used outside a matcher" do
      expect_no_offenses(<<~RUBY)
        let(:one_class) { order_view(order)["total"] / 2 }

        it { organizer.refund(amount: one_class) }
      RUBY
    end
  end
end
