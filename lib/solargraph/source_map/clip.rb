# frozen_string_literal: true

module Solargraph
  class SourceMap
    # A static analysis tool for obtaining definitions, Completions,
    # signatures, and type inferences from a Cursor.
    #
    class Clip
      # @param api_map [ApiMap]
      # @param cursor [Source::Cursor]
      def initialize api_map, cursor
        @api_map = api_map
        @cursor = cursor
        closure_pin = closure
        return unless closure_pin.is_a?(Pin::Block)

        # the receiver of a block call runs outside the block it receives
        if Solargraph::Range.from_node(closure_pin.receiver)&.contain?(cursor.range.start)
          enclosing = closure_pin.closure
          return if enclosing.nil?

          @closure = closure_pin = enclosing
        end
        closure_pin.rebind(api_map) if closure_pin.is_a?(Pin::Block)
      end

      # @return [Array<Pin::Base>] Relevant pins for infering the type of the Cursor's position
      def define
        return [] if cursor.comment? || cursor.chain.literal? || cursor.chain.require_parameter?
        result = variable_definitions
        result = cursor.chain.define(api_map, closure, locals) if result.empty?
        result.concat file_global_methods
        if result.empty?
          result.concat((source_map.pins + source_map.locals).select do |p|
            # @sg-ignore https://github.com/castwide/solargraph/pull/1399
            p.name == cursor.word && p.location.range.contain?(cursor.position)
          end)
        end
        result
      end

      # @return [Array<Pin::Base>]
      def types
        infer.namespaces.map { |namespace| api_map.get_path_pins(namespace) }.flatten
      end

      # @return [Completion]
      def complete
        return package_completions([]) if !source_map.source.parsed? || cursor.string?
        # TODO: Improve magic word comparsion == '<::Symbol>', too fragile
        # @sg-ignore https://github.com/castwide/solargraph/pull/1392
        if cursor.chain.literal? && cursor.chain.links.last.word == '<::Symbol>'
          return package_completions(api_map.get_symbols)
        end
        return Completion.new([], cursor.range) if cursor.chain.literal?
        if cursor.comment?
          tag_complete
        else
          code_complete
        end
      end

      # @return [Array<Pin::Method>]
      def signify
        return [] unless cursor.argument?
        return [] if cursor.recipient_node.nil?
        chain = Parser.chain(cursor.recipient_node, cursor.filename)
        name_pin = context_pin
        if name_pin.nil?
          name_pin = Pin::ProxyType.anonymous(ComplexType.try_parse('::Object'))
        end
        chain.define(api_map, name_pin, locals).select { |pin| pin.is_a?(Pin::Method) }
      end

      # @return [ComplexType]
      def infer
        result = cursor.chain.infer(api_map, closure, locals)
        if result.tag == 'Class'
          # HACK: Exception to return BasicObject from Class#new
          dfn = cursor.chain.define(api_map, closure, locals).first
          return ComplexType.try_parse('::BasicObject') if dfn && dfn.path == 'Class#new'
        end
        # should receive result with selfs resolved from infer()
        Solargraph.assert_or_log(:clip_infer_self, 'Received selfy inference') if result.selfy?
        result
      end

      # Get an array of all the locals that are visible from the cursors's
      # position. Locals can be local variables, method parameters, or block
      # parameters. The array starts with the nearest local pin.
      #
      # @return [::Array<Solargraph::Pin::LocalVariable>]
      def locals
        @locals ||= source_map.locals_at(location)
      end

      # @return [::Array<String>]
      def gates
        closure.gates
      end

      # @param phrase [String]
      # @return [Array<Solargraph::Pin::Base>]
      def translate phrase
        chain = Parser.chain(Parser.parse(phrase, cursor.filename, cursor.position.line))
        chain.define(api_map, closure, locals)
      end

      private

      # The variable at the cursor, once per visible definition location.
      #
      # @return [::Array<Pin::BaseVariable>]
      def variable_definitions
        return [] unless cursor.chain.links.length == 1

        link = cursor.chain.links.first
        if link.is_a?(Source::Chain::InstanceVariable)
          ivars = api_map.get_instance_variable_pins(closure.context.namespace, closure.context.scope)
          api_map.var_definitions_at(ivars, link.word, closure, link.location)
        elsif link.is_a?(Source::Chain::Call)
          api_map.var_definitions_at(locals, link.word, closure, link.location)
        else
          []
        end
      end

      # @return [ApiMap]
      attr_reader :api_map

      # @return [Source::Cursor]
      attr_reader :cursor

      # @return [SourceMap]
      def source_map
        @source_map ||= api_map.source_map(cursor.filename)
      end

      # @return [Location]
      def location
        Location.new(source_map.filename, Solargraph::Range.new(cursor.position, cursor.position))
      end

      # @return [Solargraph::Pin::Closure]
      def closure
        @closure ||= source_map.locate_closure_pin(cursor.node_position.line, cursor.node_position.character)
      end

      # The context at the current position.
      #
      # @return [Pin::Base]
      def context_pin
        @context_pin ||= source_map.locate_named_path_pin(cursor.node_position.line, cursor.node_position.character)
      end

      # @return [Array<Pin::KeywordParam>]
      def complete_keyword_parameters
        return [] unless cursor.argument? && cursor.chain.links.one? && cursor.word =~ /^[a-z0-9_]*:?$/
        pins = signify
        result = []
        done = []
        pins.each do |pin|
          pin.parameters.each do |param|
            next if done.include?(param.name)
            done.push param.name
            next unless param.keyword?
            result.push Pin::KeywordParam.new(pin.location, "#{param.name}:")
          end
          # @sg-ignore https://github.com/castwide/solargraph/pull/1258
          #   https://github.com/apiology/solargraph/pull/175
          next unless !pin.parameters.empty? && pin.parameters.last.kwrestarg?
          pin.docstring.tags(:param).each do |tag|
            next if done.include?(tag.name)
            done.push tag.name
            result.push Pin::KeywordParam.new(pin.location, "#{tag.name}:")
          end
        end
        result
      end

      # @param result [Enumerable<Pin::Base>]
      # @return [Completion]
      def package_completions result
        frag_start = cursor.start_of_word.to_s.downcase
        filtered = result.uniq(&:name).select do |s|
          s.name.downcase.start_with?(frag_start) &&
            (!s.is_a?(Pin::Method) || s.name.match(/^[a-z0-9_]+(!|\?|=)?$/i))
        end
        Completion.new(filtered, cursor.range)
      end

      # @return [Completion]
      def tag_complete
        result = []
        # @sg-ignore https://github.com/castwide/solargraph/pull/1395
        match = source_map.code[0..(cursor.offset - 1)].match(/[\[<, ]([a-z0-9_:]*)\z/i)
        if match
          # @sg-ignore https://github.com/castwide/solargraph/pull/1395
          full = match[1]
          # @sg-ignore https://github.com/castwide/solargraph/pull/1395
          if full.include?('::')
            # @sg-ignore https://github.com/castwide/solargraph/pull/1395
            if full.end_with?('::')
              # @sg-ignore https://github.com/castwide/solargraph/pull/1395
              result.concat api_map.get_constants(full[0..-3], *gates)
            else
              # @sg-ignore https://github.com/castwide/solargraph/pull/1395
              result.concat api_map.get_constants(full.split('::')[0..-2].join('::'), *gates)
            end
          else
            # @sg-ignore https://github.com/castwide/solargraph/pull/1395
            result.concat api_map.get_constants('', full.end_with?('::') ? '' : context_pin.full_context.namespace, *gates) # .select { |pin| pin.name.start_with?(full) }
          end
        end
        package_completions(result)
      end

      # @return [Completion]
      def code_complete
        result = []
        result.concat complete_keyword_parameters
        if cursor.chain.constant? || cursor.start_of_constant?
          # @sg-ignore https://github.com/castwide/solargraph/pull/1392
          full = cursor.chain.links.first.word
          type = if cursor.chain.undefined?
                   cursor.chain.base.infer(api_map, context_pin, locals)
                 # @sg-ignore https://github.com/castwide/solargraph/pull/1392
                 elsif full.include?('::') && cursor.chain.links.length == 1
                   # @sg-ignore https://github.com/castwide/solargraph/pull/1392
                   ComplexType.try_parse(full.split('::')[0..-2].join('::'))
                 elsif cursor.chain.links.length > 1
                   ComplexType.try_parse(full)
                 else
                   ComplexType::UNDEFINED
                 end
          if type.undefined?
            # @sg-ignore https://github.com/castwide/solargraph/pull/1392
            if full.include?('::')
              result.concat api_map.get_constants(full, *gates)
            else
              result.concat api_map.get_constants('', cursor.start_of_constant? ? '' : context_pin.full_context.namespace, *gates) # .select { |pin| pin.name.start_with?(full) }
            end
          else
            type = type.qualify(api_map, *gates)
            result.concat api_map.get_constants(type.namespace,
                                                cursor.start_of_constant? ? '' : context_pin.full_context.namespace, *gates)
          end
        else
          type = cursor.chain.base.infer(api_map, closure, locals)
          result.concat api_map.get_complex_type_methods(type, closure.binder.namespace, cursor.chain.links.length == 1)
          if cursor.chain.links.length == 1
            if cursor.word.start_with?('@@')
              return package_completions(api_map.get_class_variable_pins(context_pin.full_context.namespace))
            elsif cursor.word.start_with?('@')
              return package_completions(api_map.get_instance_variable_pins(closure.full_context.namespace,
                                                                            closure.context.scope))
            elsif cursor.word.start_with?('$')
              return package_completions(api_map.get_global_variable_pins)
            end
            result.concat locals
            result.concat file_global_methods unless closure.binder.namespace.empty?
            result.concat api_map.get_constants(context_pin.context.namespace, *gates)
            result.concat api_map.get_methods(closure.binder.namespace, scope: closure.binder.scope,
                                                                        visibility: %i[public private protected])
            result.concat api_map.get_methods('Kernel')
            result.concat api_map.keyword_pins.to_a
          end
        end
        package_completions(result)
      end

      # @return [Array<Pin::Base>]
      def file_global_methods
        return [] if cursor.word.empty?
        source_map.pins.select do |pin|
          pin.is_a?(Pin::Method) && pin.namespace == '' && pin.name.start_with?(cursor.word)
        end
      end
    end
  end
end
