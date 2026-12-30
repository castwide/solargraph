# frozen_string_literal: true

module Solargraph
  module Typedef
    # Shared base for composite types: a union (Typedef::Union, any member
    # describes the value) or a future intersection (every member does).
    #
    # Only methods that work the same however the members combine live
    # here. How they combine - nullability, rendering, generic pairing,
    # undefinedness - is per kind. Conversion to ComplexType, itself a
    # union, belongs to Union alone.
    #
    # @abstract
    class Typeset
      # @!method nullable?
      #   @abstract
      #   @return [Boolean]

      # @!method to_s
      #   @abstract
      #   @return [String]

      # @!method extract_generics(other)
      #   @abstract
      #   @param other [Typeset, Type, nil]
      #   @return [Hash]

      # @!method undefined?
      #   @abstract
      #   @return [Boolean]

      # @!method defined?
      #   @abstract
      #   @return [Boolean]

      # @param types [Array<Typeset, Type>]
      def initialize types
        raise NotImplementedError, 'Typedef::Typeset is abstract; build a subclass such as Typedef::Union' if instance_of?(Typeset)

        # @todo Slightly naive reduction of nested same-kind typesets to types
        @members = types.flat_map { |type_or_set| flatten_member(type_or_set) }
        members.uniq!(&:to_s)
      end

      # Replace each token in the members that +named_values+ names.
      # Returns self when nothing was replaced, so callers can use #equal?
      # to tell whether anything changed.
      #
      # @param named_values [Hash{String => String, Typedef::Type, Typedef::Union, Typedef::Path, Typedef::Token}]
      # @return [self]
      def expand named_values
        expanded = members.map { |type| type.expand(named_values) }
        # @sg-ignore https://github.com/apiology/solargraph/pull/591
        return self if expanded.zip(members).all? { |new, old| new.equal?(old) }

        self.class.new(expanded)
      end

      # @param api_map [ApiMap]
      # @param gates [Array<String>]
      def resolve_rooted api_map, gates
        self.class.new(members.map { |type| type.resolve_rooted(api_map, gates) })
      end

      def generic?
        members.any?(&:generic?)
      end

      # The names, e.g., +generic<X>+, of the generic tokens in any member.
      #
      # @return [Array<String>]
      def generic_names
        members.flat_map(&:generic_names)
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

      # A Path or Token becomes a params-less Type; a Type or Typeset is
      # already a type and passes through.
      #
      # @param type [Typeset, Type, Path, Token]
      # @return [Typeset, Type]
      def self.normalize type
        return type if type.is_a?(Type) || type.is_a?(Typeset)

        Type.new(type)
      end

      protected

      # @return [Array<Typeset, Type>]
      attr_reader :members

      private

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
  end
end
