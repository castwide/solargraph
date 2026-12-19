# frozen_string_literal: true

module Solargraph
  module Parser
    module ParserGem
      module NodeProcessors
        class ResbodyNode < Parser::NodeProcessor::Base
          include ParserGem::NodeMethods

          # @return [void]
          def process
            if node.children[1] # Exception local variable name
              here = get_node_start_position(node.children[1])
              # @sg-ignore Need to add nil check here
              presence = Range.new(here, region.closure.location.range.ending)
              loc = get_node_location(node.children[1])
              types = if node.children[0].nil?
                        ['Exception']
                      else
                        node.children[0].children.map do |child|
                          unpack_name(child)
                        end
                      end
              narrowings.push Solargraph::Pin::LocalVariable.new(
                location: loc,
                closure: region.closure,
                name: node.children[1].children[0].to_s,
                comments: "@type [#{types.join(',')}]",
                presence: presence,
                source: :parser
              )
            end
            # @sg-ignore https://github.com/castwide/solargraph/pull/1418
            #   also needs https://github.com/castwide/solargraph/pull/1416
            NodeProcessor.process(node.children[2], region, pins, narrowings, ivars)
          end
        end
      end
    end
  end
end
