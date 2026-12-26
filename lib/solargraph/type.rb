# frozen_string_literal: true

module Solargraph
  # Shared abstract interface for the composable kinds of type data used
  # throughout Solargraph: a single type token (Typedef::Concrete) and a
  # collection of such tokens
  # (Typedef::Typeset, itself abstract - Typedef::Union combines its
  # members with OR; a future Typedef::Intersection would combine them
  # with AND). A future kind at either level subclasses the right spot and
  # works at every call site already written against it, instead of
  # duck-typing the same method names by convention. Any code that needs
  # to accept or return "a type value, whichever kind" writes [Type],
  # unqualified, from anywhere in the app.
  #
  # spec/type_contract_spec.rb checks that each implementation defines
  # every method below.
  #
  # Typedef::Path and Typedef::Token sit outside this hierarchy - they're
  # the leaf tokens a Typedef::Concrete's base/params are built from, with
  # their own narrower protocol.
  #
  # @abstract Every method below is a stub with no implementation; calling
  #   one directly on Type raises NoMethodError. Subclasses (and only
  #   subclasses) must implement all of them. The four boolean reductions
  #   below are singled out because their aggregation rule is easy to
  #   reinvent inconsistently per subclass if it isn't stated once, here:
  #
  #   - `rooted?`, `resolved?`, `expanded?` are each true only if every
  #     element, recursively, satisfies the check - partial completion
  #     isn't completion, so there is no useful "any" reading.
  #   - `nullable?` is true if any element could be the nil type - a
  #     union that merely allows nil is exactly what callers need to
  #     know, and "all elements are nil" isn't a useful question.
  # rubocop:disable Lint/EmptyClass
  # Documentation-only on purpose: every method below is an abstract
  # stub, not a shared implementation - see the class comment above.
  class Type
    # rubocop:enable Lint/EmptyClass
    # @!method expand(named_values)
    #   Substitute named generic tokens with concrete values throughout
    #   this element's structure.
    #   @param named_values [Hash{String => Typedef::Concrete, Typedef::Union, Typedef::Path, Typedef::Token}]
    #   @return [Type]

    # @!method resolve_rooted(api_map, gates)
    #   @param api_map [ApiMap]
    #   @param gates [Array<String>]
    #   @return [Type]

    # @!method extract_generics(other)
    #   Structurally match against another element of the same shape,
    #   collecting generic parameter bindings.
    #   @param other [Type, nil]
    #   @return [Hash]

    # @!method flat_types
    #   @return [Array<Typedef::Concrete>]

    # @!method all
    #   The structural parts of this element, whichever way they combine:
    #   a Typedef::Concrete's base and parameters, a Typedef::Typeset's
    #   members.
    #   @return [Array<Type, Typedef::Path, Typedef::Token>]

    # @!method to_complex_type
    #   @return [ComplexType]

    # @!method to_s
    #   @return [String]

    # @!method to_s_for_complex_type
    #   @return [String]

    # @!method rooted?
    #   @return [Boolean]

    # @!method resolved?
    #   @return [Boolean]

    # @!method expanded?
    #   @return [Boolean]

    # @!method nullable?
    #   @return [Boolean]

    # @!method generic?
    #   @return [Boolean]

    # @!method undefined?
    #   @return [Boolean]

    # @!method defined?
    #   @return [Boolean]
  end
end
