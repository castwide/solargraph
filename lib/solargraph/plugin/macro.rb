# frozen_string_literal: true

module Solargraph
  module Plugin
    class Macro < Base
      def addon
        Addon.new(pins: process_macros)
      end

      private

      def process_macros
        macro_pins = []
        source_maps.each do |source_map|
          method_candidates = source_map.macro_method_candidates(panel.api_map.macro_method_names)
          method_candidates.each do |node|
            closure = source_map.locate_closure_pin(node.location.line, node.location.column)
            chain = Solargraph::Parser::ParserGem::NodeChainer.chain(node)
            # s(:send, nil, method_name, *args) - only receiverless calls expand macros
            next unless node in [_, nil, Symbol => method_name, *]
            next unless panel.api_map.macro_method_name_pins.key?(method_name.to_s)

            match = panel.api_map.macro_method_name_pins[method_name.to_s].find do |pin|
              panel.api_map.get_complex_type_methods(closure.return_type).include?(pin)
            end
            next unless match
            match.macros.each do |macro|
              macro_pins.concat macro.generate_pins_from(chain, match, source_map)
            end
            next
          end
        end
        macro_pins
      end
    end
  end
end
