# frozen_string_literal: true

module CustomCops
  # Flags expected values that a spec computes instead of stating.
  #
  # An expected value built with arithmetic on values from the code under
  # test re-implements that code: when both are wrong in the same way, the
  # example still passes. Assert a literal instead. When a shared example
  # runs for several prices, give each includer a `let` with its value.
  #
  # The cop looks at the arguments of matchers (`eq`, `include`,
  # `have_attributes`, `be_within(...).of`, ...). An argument is computed
  # when it does arithmetic on something other than literals, directly or
  # through a `let` or a local variable assigned in the same example.
  # Time arithmetic (`Time.current + 1.day`) and string or array
  # concatenation with a literal are not flagged.
  #
  # @example Bad
  #   let(:one_class) { (enrollment_view(organizer, enrollment, ["purchaseAmount"])["purchaseAmount"] / 4).ceil(2) }
  #   it { expect(view).to include("refundsTotal" => one_class) }
  #
  # @example Bad
  #   expect(order.total).to eq(course.price * 0.9)
  #
  # @example Good
  #   let(:one_class) { 21.25 }
  #   it { expect(view).to include("refundsTotal" => one_class) }
  #
  # @example Good
  #   expect(enrollment.end_date).to eq(Date.current + 7.days)
  #
  class NoComputedExpectedValue < RuboCop::Cop::Base
    MSG = "Assert a literal expected value. `%<value>s` computes it, " \
      "which re-implements the code under test."

    MATCHERS = %i[eq eql equal include have_attributes match contain_exactly match_array be].freeze
    ARITHMETIC = %i[+ - * / % ** fdiv ceil floor round sum].freeze
    DURATIONS = %i[
      second seconds minute minutes hour hours day days week weeks fortnight fortnights
      month months year years ago from_now since until
    ].freeze
    CLOCK_RECEIVERS = %i[Time Date DateTime].freeze
    LITERAL_TYPES = %i[int float rational complex str dstr sym array nil true false].freeze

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
      @fixed_lets = fixed_let_names(processed_source.ast)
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
      if computed?(argument)
        add_offense(argument, message: format(MSG, value: argument.source))
        return
      end

      each_node_and_descendant(argument) do |reference|
        next unless computed_reference?(reference)

        add_offense(reference, message: format(MSG, value: reference.source))
      end
    end

    def computed_reference?(node)
      case node.type
      when :send then node.receiver.nil? && node.arguments.empty? && @computed_lets.include?(node.method_name)
      when :lvar then computed_local?(node)
      else false
      end
    end

    def fixed_let_names(ast)
      @fixed_lets = Set.new
      return @fixed_lets if ast.nil?

      definitions = ast.each_node(:block).filter_map { |block| let_definition(block) { |name, body| [name, body] } }
      loop do
        added = definitions.reject { |name, _| @fixed_lets.include?(name) }.select { |_, body| body && fixed?(body) }
        break @fixed_lets if added.empty?

        @fixed_lets.merge(added.map(&:first))
      end
    end

    def computed_let_names(ast)
      return Set.new if ast.nil?

      ast.each_node(:block).with_object(Set.new) do |block, names|
        let_definition(block) do |name, body|
          names << name if body && computed?(body)
        end
      end
    end

    def computed_local?(node)
      scope = node.each_ancestor(:block, :def, :defs).first
      return false unless scope

      scope.each_descendant(:lvasgn).any? do |assignment|
        assignment.name == node.children.first && assignment.expression && computed?(assignment.expression)
      end
    end

    def computed?(node)
      each_node_and_descendant(node).any? { |descendant| computing_arithmetic?(descendant) }
    end

    def computing_arithmetic?(node)
      return false unless node.send_type? && ARITHMETIC.include?(node.method_name)

      operands = [node.receiver, *node.arguments].compact
      return false if operands.empty?
      return false if operands.all? { |operand| fixed?(operand) }
      return false if time_arithmetic?(operands)
      return false if concatenation?(node, operands)

      true
    end

    def fixed?(node)
      return true if LITERAL_TYPES.include?(node.type)
      return node.children.all? { |child| !child.is_a?(RuboCop::AST::Node) || fixed?(child) } if node.begin_type?
      return false unless node.send_type?
      return @fixed_lets.include?(node.method_name) if node.receiver.nil? && node.arguments.empty?
      return node.arguments.all? { |argument| fixed?(argument) } if clock_constant?(node.receiver)

      node.receiver && fixed?(node.receiver) && node.arguments.all? { |argument| fixed?(argument) }
    end

    def clock_constant?(node)
      return false if node.nil?
      return CLOCK_RECEIVERS.include?(node.short_name) if node.const_type?

      node.send_type? && node.method?(:zone) && clock_constant?(node.receiver)
    end

    def time_arithmetic?(operands)
      operands.any? { |operand| duration?(operand) || clock?(operand) }
    end

    def duration?(node)
      node.send_type? && DURATIONS.include?(node.method_name)
    end

    def clock?(node)
      return false unless node.send_type?

      receiver = node.receiver
      receiver&.const_type? && CLOCK_RECEIVERS.include?(receiver.short_name)
    end

    def concatenation?(node, operands)
      node.method?(:+) && operands.any? { |operand| %i[str dstr array].include?(operand.type) }
    end

    def each_node_and_descendant(node, &block)
      return enum_for(:each_node_and_descendant, node) unless block
      return unless node.is_a?(RuboCop::AST::Node)

      yield node
      node.each_descendant(&block)
    end
  end
end
