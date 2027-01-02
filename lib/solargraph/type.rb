# frozen_string_literal: true

module Solargraph
  # Shared interface for the kinds of type data: a single type
  # (Typedef::Concrete) and a union of types (Typedef::Typeset). A new
  # kind subclasses Type and works at every call site written against it.
  #
  # spec/type_contract_spec.rb checks that each implementation defines
  # every method below.
  #
  # Typedef::Path and Typedef::Token sit outside this hierarchy: they're
  # the leaf tokens a Typedef::Concrete's base and params are built from,
  # with their own narrower protocol.
  #
  # rooted?, resolved? and expanded? hold only if every element does,
  # recursively.
  #
  # @abstract
  # rubocop:disable Lint/EmptyClass
  # Only @!method declarations, which define no methods.
  class Type
    # rubocop:enable Lint/EmptyClass
    # @!method expand(named_values)
    #   @abstract
    #   Substitute named generic tokens with concrete values throughout
    #   this element's structure.
    #   @param named_values [Hash]
    #   @return [Type]

    # @!method resolve_rooted(api_map, gates)
    #   @abstract
    #   Replace each relative name with the fully qualified name the gates
    #   find for it, keeping any name they don't find.
    #   @param api_map [ApiMap]
    #   @param gates [Array<String>]
    #   @return [Type]

    # @!method extract_generics(other)
    #   @abstract
    #   Structurally match against another element of the same shape,
    #   collecting generic parameter bindings.
    #   @param other [Type, nil]
    #   @return [Hash]

    # @!method flat_types
    #   @abstract
    #   The member types of a union, or a single type on its own.
    #   @return [Array<Typedef::Concrete>]

    # @!method to_complex_type
    #   @abstract
    #   The same type as a ComplexType, for code outside Typedef.
    #   @return [ComplexType]

    # @!method to_s
    #   @abstract
    #   Readable form, such as +Array[String] | nil+.
    #   @return [String]

    # @!method to_s_for_complex_type
    #   @abstract
    #   YARD-style form that ComplexType can parse, such as
    #   +Array<::String>, nil+.
    #   @return [String]

    # @!method rooted?
    #   @abstract
    #   True if every name is fully qualified: +::Foo+ is, +Foo+ isn't.
    #   @return [Boolean]

    # @!method resolved?
    #   @abstract
    #   True if every path is rooted and no generic or other placeholder
    #   token, such as +self+, is left.
    #   @return [Boolean]

    # @!method expanded?
    #   @abstract
    #   True if no placeholder, such as +self+ or +generic<T>+, is left for
    #   #expand to replace. +Foo+ is expanded even though it isn't rooted.
    #   @return [Boolean]

    # @!method nullable?
    #   @abstract
    #   True if nil is the type or a member of the union, but not if only
    #   a type parameter allows nil.
    #   @return [Boolean]

    # @!method generic?
    #   @abstract
    #   True if a generic token appears anywhere, type parameters included.
    #   @return [Boolean]

    # @!method undefined?
    #   @abstract
    #   True only for +undefined+, an unknown type that matches any other
    #   type, like +Any+ in other type systems.
    #   @return [Boolean]

    # @!method defined?
    #   @abstract
    #   True for every type but +undefined+, including ones that aren't
    #   rooted or expanded, such as +Foo+ and +self+.
    #   @return [Boolean]
  end
end
