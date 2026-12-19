# frozen_string_literal: true

module Solargraph
  module Parser
    module ParserGem
      module NodeProcessors
        class DefsNode < DefNode
          include ParserGem::NodeMethods

          def process
            s_visi = region.visibility
            s_visi = :public if s_visi == :module_function || region.scope != :class
            loc = get_node_location(node)
            # @sg-ignore https://github.com/castwide/solargraph/pull/1418
            #   also needs https://github.com/castwide/solargraph/pull/1416
            closure = if node.children[0].is_a?(AST::Node) && node.children[0].type == :self
                        region.closure
                      else
                        Solargraph::Pin::Namespace.new(
                          # @sg-ignore https://github.com/castwide/solargraph/pull/1418
                          #   also needs https://github.com/castwide/solargraph/pull/1416
                          name: unpack_name(node.children[0]),
                          source: :parser
                        )
                      end
            pins.push Solargraph::Pin::Method.new(
              location: loc,
              closure: closure,
              # self is the binder, which differs from the closure
              # inside class_eval
              context: closure.binder,
              name: node.children[1].to_s,
              comments: comments_for(node),
              scope: :class,
              visibility: s_visi,
              node: node,
              source: :parser
            )
            process_children region.update(closure: pins.last, scope: :class)
          end
        end
      end
    end
  end
end
