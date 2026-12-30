# frozen_string_literal: true

module Solargraph
  module Plugin
    # Maps the methods that calls to methods with call site templates define,
    # e.g., +flag :admin+ for a method that evaluates an interpolated string.
    class StringEval < Base
      def addon
        Addon.new(pins: Parser::ParserGem::NodeProcessors::StringEvalDefinitions::CallSites.new(panel.api_map, source_maps).pins)
      end
    end
  end
end
