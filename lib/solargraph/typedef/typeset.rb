# frozen_string_literal: true

module Solargraph
  module Typedef
    class Typeset
      # @return [Array<Type, Path>]
      attr_reader :types

      # @param types [Array<Typeset, Type, Path, Token>]
      def initialize types
        @types = Typeset.alternatives(types)
        return unless @types.one?

        Solargraph.assert_or_log(:typeset_single_member) do
          "Typeset built with the one member #{@types.first}; use Typeset.union"
        end
      end

      # The lone alternative among the given types, or a Typeset when there
      # are several.
      #
      # @overload union(types)
      #   @param types [Array<Type, Typeset>]
      #   @return [Type, Typeset]
      # @overload union(types)
      #   @param types [Array<Typeset, Type, Path, Token>]
      #   @return [Typeset, Type, Path, Token]
      def self.union types
        members = alternatives(types)
        members.one? ? members.fetch(0) : new(members)
      end

      # The distinct alternatives among the given types, with nested
      # typesets flattened and +true+ and +false+ reduced to +Boolean+.
      #
      # @param types [Array<Typeset, Type, Path, Token>]
      # @return [Array<Type, Path, Token>]
      def self.alternatives types
        # @todo Slightly naive reduction of nested typesets to types
        members = types.flat_map do |type_or_set|
          if type_or_set.is_a?(Typeset)
            type_or_set.types
          elsif type_or_set.is_a?(Type) && type_or_set.base.is_a?(Typeset) && type_or_set.params.empty?
            type_or_set.base.types
          else
            type_or_set
          end
        end.uniq(&:to_s)
        return members unless boolean_literals?(members)

        members.reject { |type| boolean_literal?(type) }.push(BOOLEAN)
      end

      # True if the types include both of the literal types, +true+ and
      # +false+. RBS defines +bool+ as +true | false+, which Solargraph
      # represents as +Boolean+.
      #
      # @param types [Array<Type, Path, Token>]
      # @return [Boolean]
      def self.boolean_literals? types
        literals = types.select { |type| boolean_literal?(type) }.map(&:to_s)
        literals.include?('true') && literals.include?('false')
      end

      # True if the type is one of the literal types, +true+ or +false+.
      #
      # @param type [Type, Path, Token]
      # @return [Boolean]
      def self.boolean_literal? type
        return false unless type.respond_to?(:params)

        type.params.empty? && %w[true false].include?(type.to_s)
      end

      # @param named_values [Hash]
      def expand named_values
        Typeset.union(types.map { |type| type.expand(named_values) })
      end

      # Pairs each member with the alternative at the same position in the
      # given type.
      #
      # @param other [Typeset, Type, Path, Token, nil]
      # @return [Hash{String => Type, Typeset, Path, Token}]
      def extract_generics other
        return {} unless generic? && other

        others = Typeset.alternatives([other])
        extracted = {}
        types.each.with_index { |type, idx| extracted.merge! type.extract_generics(others[idx]) }
        extracted
      end

      def resolve_rooted api_map, gates
        Typeset.union(types.map { |type| type.resolve_rooted(api_map, gates) })
      end

      def generic?
        types.any?(&:generic?)
      end

      def rooted?
        types.all?(&:rooted?)
      end

      # @return [ComplexType]
      def to_complex_type
        ComplexType.new(types.map(&:to_complex_type))
      end

      def flat_types
        types.flat_map(&:flat_types)
      end

      # The alternatives, any one of which describes the value.
      #
      # @return [Array<Type, Path>]
      def alternatives
        types
      end

      def nullable?
        types.any?(&:nullable?)
      end

      def to_s
        types.join(' | ')
      end

      def to_s_for_complex_type
        types.map(&:to_s_for_complex_type).join(', ')
      end

      def undefined?
        to_s == 'undefined'
      end

      def defined?
        !undefined?
      end

      # A Token such as +generic<U>+ stays a Token so it binds the whole argument.
      #
      # @param type [Type, Typeset, Path, Token]
      # @return [Type, Typeset, Token]
      def self.normalize type
        type.is_a?(Path) ? Type.new(type) : type
      end
    end

    # The type used to reduce literal +true+ and +false+ types.
    Typeset::BOOLEAN = Type.new('Boolean')
  end
end
