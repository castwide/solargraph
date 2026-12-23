# frozen_string_literal: true

module Solargraph
  module Typedef
    module Expansions
      # Expansion of source code.
      #
      class Inference < Base
        def expand
          if receiver.is_a?(Pin::Block)
            key = Memoizer::Key.new(api_map, pin.filename, { pin: pin, receiver: receiver, action: :infer })
            # rubocop:disable-next Lint/UselessDefaultValueArgument
            from_block = Typedef.memos.fetch(key, Typeset::UNDEFINED) do
              Block.expand(api_map, pin, receiver)
            end
            return from_block if from_block.defined?
          end

          key = Memoizer::Key.new(api_map, pin.filename, { klass: pin.class, location: pin.location, action: :infer })
          # rubocop:disable-next Lint/UselessDefaultValueArgument
          Typedef.memos.fetch(key, Typeset::UNDEFINED) do
            case pin
            when Pin::BaseVariable, Pin::Constant
              return_typeset_from_node(pin.assignment)
            else
              return_typeset_from_attribute || return_typeset_from_node(next_node)
            end
          end
        rescue FileNotFoundError => _e
          Typeset::UNDEFINED
        end

        private

        def source_map
          api_map.source_map(pin.filename)
        end

        def position
          receiver.location.range.start
        end

        def next_node
          @next_node ||= if pin.is_a?(Pin::Method) && pin.node
                           method_body_node
                         elsif pin.location
                           source_map.source.node_at(pin.location.range.start.line, pin.location.range.start.column)
                         end
        end

        # @param pin [Pin::Base]
        # @return [Parser::AST::Node, nil]
        def method_body_node
          @method_body_node ||= case pin.node.type
                                when :def
                                  pin.node.children[2]
                                when :defs
                                  pin.node.children[3]
                                end
        end

        def return_typeset_from_attribute
          return unless (pin.is_a?(Pin::Method) && pin.attribute?) || (pin.is_a?(Pin::Signature) && pin.closure.attribute?)
          name = pin.is_a?(Pin::Method) ? pin.name : pin.closure.name
          scope = pin.is_a?(Pin::Method) ? pin.scope : pin.closure.scope
          ivs = api_map.get_instance_variable_pins(pin.namespace, scope)
                       .select { |pin| pin.name == "@#{name}" }
          Filter.new(api_map, ivs, pin, infer: true).typeset
        end

        # @param parent_node [Parser::AST::Node]
        # @return [Typeset]
        def return_typeset_from_node parent_node
          return ComplexType::NIL.to_typedef_typeset if pin.is_a?(Pin::Method) && pin.node && parent_node.nil?
          return ComplexType::UNDEFINED.to_typedef_typeset if parent_node.nil?

          types = []
          Parser::ParserGem::NodeMethods.value_position_nodes_only(parent_node).each do |node|
            # Nil nodes may not have a location
            if node.nil? || node.type == :nil
              types.push ComplexType::NIL.to_typedef_typeset
            else
              chain = Parser.chain(node, nil, nil)
              result = Dictionary.new(api_map, source_map, chain).infer
              types.push result
            end
          end
          return Typeset::UNDEFINED if types.empty?
          Typeset.new(types)
        rescue FileNotFoundError
          # @todo Necessary for pins from source maps that are not part of the workspace
          ComplexType::UNDEFINED.to_typedef_typeset
        end
      end
    end
  end
end
