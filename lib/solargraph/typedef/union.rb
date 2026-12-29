# frozen_string_literal: true

module Solargraph
  module Typedef
    # A union: any one member describes the value.
    class Union < Typeset
      # The type used to reduce literal +true+ and +false+ types.
      BOOLEAN = Type.new('Boolean')

      # @param types [Array<Typeset, Type>]
      def initialize types
        super
        reduce!
      end

      # The alternatives, any one of which describes the value.
      #
      # @return [Array<Typeset, Type>]
      def union_types
        members
      end

      def nullable?
        union_types.any?(&:nullable?)
      end

      def to_s
        union_types.join(' | ')
      end

      # @return [String]
      def to_s_for_complex_type
        union_types.map(&:to_s_for_complex_type).join(', ')
      end

      # @return [ComplexType]
      def to_complex_type
        ComplexType.new(union_types.map(&:to_complex_type))
      end

      # Structurally match against another union, collecting generic
      # parameter bindings pairwise across `union_types`.
      # @param other [Typeset, Type, nil]
      # @return [Hash]
      def extract_generics other
        return {} unless generic? && other.instance_of?(self.class)
        extracted = {}
        union_types.each.with_index { |type, idx| extracted.merge! type.extract_generics(other.union_types[idx]) }
        extracted
      end

      def undefined?
        to_s == 'undefined'
      end

      def defined?
        !undefined?
      end

      # True if this union contains both of the literal types, +true+ and
      # +false+. RBS defines +bool+ as +true | false+, which Solargraph
      # represents as +Boolean+.
      #
      # @return [Boolean]
      def boolean_literals?
        literals = union_types.select { |type| boolean_literal?(type) }.map(&:to_s)
        literals.include?('true') && literals.include?('false')
      end

      # True if the type is one of the literal types, +true+ or +false+.
      #
      # @param type [Type, Typeset, Path, Token]
      # @return [Boolean]
      def boolean_literal? type
        return false unless type.respond_to?(:params)

        type.params.empty? && %w[true false].include?(type.to_s)
      end

      private

      # @return [void]
      def reduce!
        return unless boolean_literals?

        union_types.reject! { |type| boolean_literal?(type) }
        union_types.push BOOLEAN
      end
    end

    Union::UNDEFINED = Union.new([Type::UNDEFINED])
  end
end
