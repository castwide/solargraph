# frozen_string_literal: true

module Solargraph
  module Typedef
    # Shared base for the composite kinds built out of multiple types
    # combined together - a union (Typedef::Union, "any of these describes
    # the value") or a future intersection (Typedef::Intersection, "all of
    # these describe the value simultaneously" - not yet implemented).
    #
    # Well-formedness of each element (rootedness, resolution, expansion),
    # completeness-of-information (generic?), and the
    # structural recursions that walk `members` to build a same-kind result
    # (expand, resolve_rooted, flat_types) all work the same way regardless
    # of how the branches combine, so they live here.
    #
    # How the branches actually combine - nullability, string rendering,
    # conversion to ComplexType (which has no representation for AND at
    # all, only OR), pairing generics, undefinedness - is exactly what
    # differs between a union and an intersection, so those are abstract
    # stubs a subclass must implement.
    #
    # @abstract nullable?, to_s, to_s_for_complex_type, to_complex_type,
    #   extract_generics, undefined?, and defined? have no shared
    #   implementation below; calling one directly on a Typeset raises
    #   NoMethodError. Subclasses must implement all of them.
    class Typeset < Type
      # @!method nullable?
      #   @return [Boolean]

      # @!method to_s
      #   @return [String]

      # @!method to_s_for_complex_type
      #   @return [String]

      # @!method to_complex_type
      #   @return [ComplexType]

      # @!method extract_generics(other)
      #   @param other [Type, nil]
      #   @return [Hash]

      # @!method undefined?
      #   @return [Boolean]

      # @!method defined?
      #   @return [Boolean]

      # @param types [Array<Type>]
      def initialize types
        raise NotImplementedError, 'Typedef::Typeset is abstract; build a subclass such as Typedef::Union' if instance_of?(Typeset)

        super()
        # @todo Slightly naive reduction of nested same-kind typesets to types
        @members = types.flat_map { |type_or_set| flatten_member(type_or_set) }
        members.uniq!(&:to_s)
      end

      # @return [Array<Type>]
      def all
        members
      end

      # @param named_values [Hash{String => Typedef::Concrete, Typedef::Union, Typedef::Path, Typedef::Token}]
      def expand named_values
        self.class.new(members.map { |type| type.expand(named_values) })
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

      protected

      # @return [Array<Type>]
      attr_reader :members

      private

      # A nested composite of the same concrete kind flattens into this
      # one - a union nested in a union is still just a union - but a
      # union nested in an intersection must NOT flatten, so the check is
      # against self.class, not against Typeset itself. A same-kind
      # Concrete wrapping (a params-less base) unwraps the same way.
      # @param type_or_set [Type, Array]
      # @return [Type, Array]
      def flatten_member type_or_set
        if type_or_set.instance_of?(self.class)
          # @sg-ignore https://github.com/castwide/solargraph/pull/1367
          type_or_set.members
        elsif type_or_set.is_a?(Concrete) && type_or_set.base.instance_of?(self.class) && type_or_set.params.empty?
          type_or_set.base.members
        else
          type_or_set
        end
      end
    end
  end
end
