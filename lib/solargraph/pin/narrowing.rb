# frozen_string_literal: true

module Solargraph
  module Pin
    # Mix-in for pins that state the type an expression has within a range
    # of a file. A variable reference is the simplest expression.
    module Narrowing
      # @!method presence
      #   @abstract
      #   @return [Range, nil] where the type holds
      # @!method visible_at?(other_closure, other_loc)
      #   @abstract
      #   @param other_closure [Pin::Closure]
      #   @param other_loc [Location]
      #   @return [Boolean]
      # @!method expression
      #   @abstract
      #   @return [String, ::Array<::Array(:lvar, ::Symbol), ::Array(:ivar, ::Symbol),
      #       ::Array(:cvar, ::Symbol), ::Array(:self_call, ::Symbol),
      #       ::Array(:call, ::Symbol),
      #       ::Array(:call, :[], ::Array<::Array(:literal, :str, ::String),
      #         ::Array(:literal, :sym, ::Symbol), ::Array(:literal, :int, ::Integer),
      #         ::Array(:lvar, ::Symbol), ::Array(:ivar, ::Symbol),
      #         ::Array(:cvar, ::Symbol)>)>] what the refinement is about:
      #     a variable name, or ExpressionNarrowing steps

      # @param narrowings [::Array<Narrowing>] e.g. a source map's narrowings
      # @return [::Array<BaseVariable>] the variables among `narrowings`,
      #   without expression narrowings such as h[k]
      # @sg-ignore https://github.com/castwide/solargraph/pull/1437
      def self.variables narrowings
        narrowings.grep(BaseVariable)
      end
    end
  end
end
