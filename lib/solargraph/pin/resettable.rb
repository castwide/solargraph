# frozen_string_literal: true

module Solargraph
  module Pin
    # Clears the values a pin memoizes, so they regenerate from its
    # current attributes.
    #
    # @abstract This mixin relies on these -
    #   methods:
    #     reset_conversions()
    module Resettable
      # @!method reset_conversions
      #   @return [void]

      # @return [void]
      def reset_generated!
        # @return_type doesn't go here as subclasses tend to assign it
        # themselves in constructors, and they will deal with setting
        # it in any methods that call this
        #
        # @docstring also doesn't go here, as there is code which
        # directly manipulates docstring without editing comments
        # (e.g., Api::Map::Store#index processes overrides that way
        #
        # Same with @directives, @macros, @maybe_directives, which
        # regenerate docstring
        reset_own_generated!
      end

      protected

      # The state Pin::Base memoizes itself, without what subclasses add
      #
      # @return [void]
      def reset_own_generated!
        @deprecated = nil
        @context = nil
        @binder = nil
        @path = nil
        @documentation = nil
        reset_conversions
      end
    end
  end
end
