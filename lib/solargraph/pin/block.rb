# frozen_string_literal: true

module Solargraph
  module Pin
    class Block < Callable
      include Breakable

      # @return [Parser::AST::Node, nil]
      attr_reader :receiver

      # @return [Parser::AST::Node, nil]
      attr_reader :node

      # @param receiver [Parser::AST::Node, nil]
      # @param node [Parser::AST::Node, nil]
      # @param context [ComplexType, nil]
      # @param args [::Array<Parameter>]
      # @param [Hash{Symbol => Object}] splat
      def initialize receiver: nil, args: [], context: nil, node: nil, **splat
        super(**splat, parameters: args)
        @receiver = receiver
        @context = context
        @return_type = ComplexType.parse('::Proc')
        @node = node
        @name = '<block>'
      end

      # @param api_map [ApiMap]
      # @return [void]
      def rebind api_map
        @rebind ||= maybe_rebind(api_map)
      end

      def binder
        out = @rebind if @rebind&.defined?
        # a block without its own receiver runs with the enclosing block's self
        enclosing = closure
        out ||= enclosing.binder if enclosing.is_a?(Block)
        out ||= super
      end

      def context
        @context = @rebind if @rebind&.defined?
        super
      end

      # @param yield_types [::Array<ComplexType>]
      # @param parameters [::Array<Parameter>]
      #
      # @return [::Array<ComplexType>]
      # @sg-ignore https://github.com/castwide/solargraph/pull/1415
      def destructure_yield_types yield_types, parameters
        # yielding a tuple into a block will destructure the tuple
        if yield_types.length == 1
          yield_type = yield_types.first
          # @sg-ignore https://github.com/castwide/solargraph/pull/1392
          return yield_type.all_params if yield_type.tuple? && yield_type.all_params.length == parameters.length
        end
        parameters.map.with_index { |_, idx| yield_types[idx] || ComplexType::UNDEFINED }
      end

      # @param api_map [ApiMap]
      # @return [::Array<ComplexType>]
      def typify_parameters api_map
        chain = Parser.chain(receiver, filename, node)
        # @sg-ignore https://github.com/castwide/solargraph/pull/1399
        clip = api_map.clip_at(location.filename, location.range.start)
        locals = clip.locals - [self]
        # @sg-ignore https://github.com/castwide/solargraph/pull/1393
        meths = chain.define(api_map, closure, locals)
        # @todo Convert logic to use signatures
        # @param meth [Pin::Method]
        meths.each do |meth|
          next if meth.block.nil?

          # @sg-ignore https://github.com/castwide/solargraph/pull/1258
          yield_types = meth.block.parameters.map(&:return_type)
          # 'arguments' is what the method says it will yield to the
          # block; 'parameters' is what the block accepts
          argument_types = destructure_yield_types(yield_types, parameters)
          param_types = argument_types.each_with_index.map do |arg_type, idx|
            param = parameters[idx]
            # @sg-ignore https://github.com/castwide/solargraph/pull/1494
            param_type = chain.base.infer(api_map, param, locals)
            # @sg-ignore https://github.com/castwide/solargraph/pull/1461
            unless arg_type.nil?
              # @sg-ignore https://github.com/castwide/solargraph/pull/1461
              if arg_type.generic? && param_type.defined?
                # @sg-ignore https://github.com/castwide/solargraph/pull/1393
                namespace_pin = api_map.get_namespace_pins(meth.namespace, closure.namespace).first
                # @sg-ignore https://github.com/castwide/solargraph/pull/1461
                arg_type.resolve_generics(namespace_pin, param_type)
              else
                # @sg-ignore https://github.com/castwide/solargraph/pull/1461
                arg_type.self_to_type(chain.base.infer(api_map, self, locals)).qualify(api_map, *meth.gates)
              end
            end
          end
          return param_types if param_types.all?(&:defined?)
        end
        parameters.map { ComplexType::UNDEFINED }
      end

      private

      # @param api_map [ApiMap]
      # @return [ComplexType]
      def maybe_rebind api_map
        enclosing = closure
        enclosing.rebind(api_map) if enclosing.is_a?(Block)
        return ComplexType::UNDEFINED unless receiver

        # @sg-ignore https://github.com/castwide/solargraph/pull/1399
        chain = Parser.chain(receiver, location.filename, node)
        # @sg-ignore https://github.com/castwide/solargraph/pull/1399
        locals = api_map.source_map(location.filename).locals_at(location)
        # @sg-ignore https://github.com/castwide/solargraph/pull/1393
        receiver_pin = chain.define(api_map, closure, locals).first
        return ComplexType::UNDEFINED unless receiver_pin

        types = receiver_pin.docstring.tag(:yieldreceiver)&.types
        return ComplexType::UNDEFINED unless types&.any?

        name_pin = self
        # if we have Foo.bar { |x| ... }, and the bar method references self...
        target = if chain.base.defined?
                   # figure out Foo
                   chain.base.infer(api_map, name_pin, locals)
                 else
                   # if not, any self there must be the context of our closure
                   # @sg-ignore https://github.com/castwide/solargraph/pull/1393
                   closure.full_context
                 end

        ComplexType.try_parse(*types).qualify(api_map, *receiver_pin.gates).self_to_type(target)
      end
    end
  end
end
