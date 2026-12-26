# frozen_string_literal: true

module Solargraph
  module Typedef
    # Shared base for the composite kinds built out of multiple types
    # combined together - a union (Typedef::Union, "any of these describes
    # the value") or a future intersection ("all of these describe the
    # value simultaneously" - not yet implemented).
    #
    # Well-formedness of each element (rootedness, resolution, expansion),
    # completeness-of-information (generic?), and the structural
    # recursions that walk `members` to build a same-kind result (expand,
    # resolve_rooted, extract_generics, flat_types) all work the same way
    # regardless of how the branches combine, so they live here.
    #
    # How the branches actually combine - nullability, string rendering,
    # conversion to ComplexType (which has no representation for AND at
    # all, only OR) - is exactly what differs between a union and an
    # intersection, so those are abstract stubs a subclass must implement.
    #
    # @abstract nullable?, to_s, to_s_for_complex_type, and to_complex_type
    #   have no shared implementation below; calling one directly on a
    #   Typeset raises NoMethodError. Subclasses must implement all four.
    class Typeset
      # @!method nullable?
      #   @return [Boolean]

      # @!method to_s
      #   @return [String]

      # @!method to_s_for_complex_type
      #   @return [String]

      # @!method to_complex_type
      #   @return [ComplexType]

      # @param types [Array<Typeset, Type>]
      def initialize types
        raise NotImplementedError, 'Typedef::Typeset is abstract; build a subclass such as Typedef::Union' if instance_of?(Typeset)

        # @todo Slightly naive reduction of nested same-kind typesets to types
        @members = types.flat_map { |type_or_set| flatten_member(type_or_set) }
        reduce!
      end

      # @return [Array<Typeset, Type>]
      def all
        members.dup
      end

      # @param named_values [Hash]
      def expand named_values
        self.class.new(members.map { |type| type.expand(named_values) })
      end

      # Structurally match against another Typeset of the same kind,
      # collecting generic parameter bindings pairwise across `members`.
      # @param typeset [Typeset, nil]
      # @return [Hash]
      def extract_generics typeset
        return {} unless generic? && typeset.instance_of?(self.class)
        extracted = {}
        members.each.with_index { |type, idx| extracted.merge! type.extract_generics(typeset.members[idx]) }
        extracted
      end

      # @param api_map [ApiMap]
      # @param gates [Array<String>]
      def resolve_rooted api_map, gates
        self.class.new(members.map { |type| type.resolve_rooted(api_map, gates) })
      end

      def generic?
        members.any?(&:generic?)
      end

      def rooted?
        members.all?(&:rooted?)
      end

      def resolved?
        members.all?(&:resolved?)
      end

      def expanded?
        members.all?(&:expanded?)
      end

      def flat_types
        members.flat_map(&:flat_types)
      end

      # True if this typeset contains both of the literal types, +true+ and
      # +false+. RBS defines +bool+ as +true | false+, which Solargraph
      # represents as +Boolean+.
      #
      # @return [Boolean]
      def boolean_literals?
        literals = members.select { |type| boolean_literal?(type) }.map(&:to_s)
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

      def undefined?
        to_s == 'undefined'
      end

      def defined?
        !undefined?
      end

      protected

      # @return [Array<Typeset, Type>]
      attr_reader :members

      private

      def reduce!
        members.uniq!(&:to_s)
        return unless boolean_literals?

        members.reject! { |type| boolean_literal?(type) }
        members.push BOOLEAN
      end

      # A nested composite of the same concrete kind flattens into this
      # one - a union nested in a union is still just a union - but a
      # union nested in an intersection must not flatten, so the check is
      # against self.class, not against Typeset itself. A Type wrapping a
      # same-kind composite as a params-less base unwraps the same way.
      # @param type_or_set [Typeset, Type, Array]
      # @return [Typeset, Type, Array]
      def flatten_member type_or_set
        if type_or_set.instance_of?(self.class)
          # @sg-ignore https://github.com/castwide/solargraph/pull/1367
          type_or_set.members
        elsif type_or_set.is_a?(Type) && type_or_set.base.instance_of?(self.class) && type_or_set.params.empty?
          type_or_set.base.members
        else
          type_or_set
        end
      end
    end

    # The type used to reduce literal +true+ and +false+ types.
    Typeset::BOOLEAN = Type.new('Boolean')
  end
end
