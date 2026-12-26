# frozen_string_literal: true

module Solargraph
  module Typedef
    # A union: any one member describes the value.
    class Union < Typeset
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

      def to_s_for_complex_type
        union_types.map(&:to_s_for_complex_type).join(', ')
      end

      # @return [ComplexType]
      def to_complex_type
        ComplexType.new(union_types.map(&:to_complex_type))
      end
    end

    Union::UNDEFINED = Union.new([Type::UNDEFINED])
  end
end
