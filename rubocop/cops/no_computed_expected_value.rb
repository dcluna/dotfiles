# frozen_string_literal: true

module CustomCops
  # Flags expected values that a spec computes from the response under test.
  #
  # When the expected value divides or rounds a value read back from the
  # response, a wrong response moves the expectation with it and the
  # example still passes. Assert a literal instead. When a shared example
  # runs for several prices, give each includer a `let` with its value.
  #
  # A value counts as computed from the response when it reads one of the
  # `ReaderMethods` (matched as regular expressions against the method
  # name) and does arithmetic in the same expression or `let`.
  #
  # @example Bad
  #   let(:one_class) { (enrollment_view(organizer, enrollment, ["purchaseAmount"])["purchaseAmount"] / 4).ceil(2) }
  #   it { expect(view).to include("refundsTotal" => one_class) }
  #
  # @example Bad
  #   expect(total).to eq(order_view(order)["total"] / 2)
  #
  # @example Good
  #   let(:one_class) { 21.25 }
  #   it { expect(view).to include("refundsTotal" => one_class) }
  #
  # @example Good (read back without arithmetic, e.g. an unchanged value)
  #   let(:before) { order_view(order)["total"] }
  #   it { expect(order_view(order)["total"]).to eq(before) }
  #
  class NoComputedExpectedValue < RuboCop::Cop::Base
    MSG = "Assert a literal expected value. `%<value>s` is computed from the response under test, " \
      "so it moves with a wrong response."

    MATCHERS = %i[eq eql equal include have_attributes match contain_exactly match_array be].freeze
    ARITHMETIC = %i[+ - * / % ** fdiv ceil floor round sum].freeze
    DEFAULT_READERS = %w[_view\z _breakdown\z].freeze

    RESTRICT_ON_SEND = (MATCHERS + [:of]).freeze

    # @!method let_definition(node)
    def_node_matcher :let_definition, <<~PATTERN
      (block (send nil? {:let :let!} (sym $_)) _ $_)
    PATTERN

    # @!method be_within_of?(node)
    def_node_matcher :be_within_of?, <<~PATTERN
      (send (send nil? :be_within ...) :of _)
    PATTERN

    def on_new_investigation
      @computed_lets = computed_let_names(processed_source.ast)
    end

    def on_send(node)
      return unless expected_value_matcher?(node)

      node.arguments.each { |argument| check_expected_value(argument) }
    end

    private

    def expected_value_matcher?(node)
      return be_within_of?(node) if node.method?(:of)

      node.receiver.nil?
    end

    def check_expected_value(argument)
      if computed_from_response?(argument)
        add_offense(argument, message: format(MSG, value: argument.source))
        return
      end

      each_node_and_descendant(argument, :send) do |send_node|
        next unless computed_let_reference?(send_node)

        add_offense(send_node, message: format(MSG, value: send_node.method_name))
      end
    end

    def computed_let_names(ast)
      return Set.new if ast.nil?

      ast.each_node(:block).with_object(Set.new) do |block, names|
        let_definition(block) do |name, body|
          names << name if body && computed_from_response?(body)
        end
      end
    end

    def computed_let_reference?(node)
      node.receiver.nil? && node.arguments.empty? && @computed_lets.include?(node.method_name)
    end

    def computed_from_response?(node)
      sends = []
      each_node_and_descendant(node, :send) { |send_node| sends << send_node }
      sends.any? { |send_node| reader?(send_node) } &&
        sends.any? { |send_node| ARITHMETIC.include?(send_node.method_name) }
    end

    def reader?(node)
      reader_patterns.any? { |pattern| pattern.match?(node.method_name.to_s) }
    end

    def reader_patterns
      @reader_patterns ||= cop_config.fetch("ReaderMethods", DEFAULT_READERS).map { |pattern| Regexp.new(pattern) }
    end

    def each_node_and_descendant(node, type, &block)
      return unless node.is_a?(RuboCop::AST::Node)

      yield node if node.type == type
      node.each_descendant(type, &block)
    end
  end
end
