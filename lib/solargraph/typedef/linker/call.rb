# frozen_string_literal: true

module Solargraph
  module Typedef
    module Linker
      # @!method link
      #   return [Source::Chain::Call]
      class Call < Base
        # @todo Candidate for deprecation
        include Solargraph::Parser::NodeMethods

        def resolve
          flow_sensitive_pins || pins
        end

        private

        # Narrow the type of a variable reference using the control flow of
        # the enclosing conditions, e.g., within the +then+ branch of
        # +if a.is_a?(String)+, a reference to +a+ is narrowed to +String+.
        #
        # @return [Array<Pin::Base>, nil]
        def flow_sensitive_pins
          return unless pins.first.is_a?(Pin::BaseVariable)

          range = Range.from_node(dictionary.chain.node)
          tree = dictionary.source_map
                           .source
                           .tree_at(range.start.line, range.start.column)
                           .select { |node| %i[if while until and or].include?(node.type) }
                           .select do |node|
            here = Range.from_node(node)
            dictionary.closure.location.range.contain?(here.start)
          end
          return if tree.empty?

          first_type = pins.first.typedef_typeset
          flow_type = VariableFlow.new(link.word, range.start, pins.first.typedef_typeset, tree).reduce
          [Pin::ProxyType.anonymous(flow_type.to_complex_type)] if flow_type.defined? && flow_type.to_s != first_type.to_s
        end

        def pins
          @pins ||= local_variable || yield_call || super_call || method_call
        end

        def local_variable
          found = if link.head?
                    source_map.locals_at(dictionary.location)
                              .reverse
                              .select { |pin| pin.name == link.word }
                  end
          reduce_local_type(found) if found&.any?
        end

        # Local variables supersede parameters
        #
        # @param pins [Array<Pin::LocalVariable>]
        # @return [Array<Pin::LocalVariable>]
        # @param [Object] pins
        def reduce_local_type pins
          return pins if pins.first.is_a?(Pin::Parameter)
          pins.grep_v(Pin::Parameter)
        end

        def yield_call
          yield_receivers if link.head? && link.word == 'yield'
        end

        def super_call
          super_pins if link.head? && link.word == 'super'
        end

        def method_call
          # @todo A Class#new exception is necessary because the current pin from
          #   RBS core has return type `undefined`. A better solution is a
          #   CoreFills override of `Class#new => self`, but it interferes with
          #   the existing chain inference.
          if link.word == 'new' && ['Class', 'Class[Class]'].include?(receiver.typedef_typeset.to_s)
            return [Pin::ProxyType.anonymous(ComplexType.parse('::Class'))]
          end
          # @todo Quick and dirty hack to force UniqueType to ComplexType
          types = ComplexType.new([receiver.context]).to_typedef_typeset.types
          # Each member of a union of types defines the call on its own, e.g.,
          # +nil?+ returns +true+ for +nil+ and +false+ for every other type, so
          # unions are resolved one type at a time, and each member binds +self+
          # in the result to itself.
          pins = if types.length > 1
                   union_method_pins(types)
                 else
                   method_pins_from(types)
                 end
          return pins unless link.nullable? && receiver.typedef_typeset.nullable?

          pins.map { |pin| pin.proxy(ComplexType.new([pin.return_type, ComplexType::NIL])) }
        end

        # The pins that define a method call for every member of a union of
        # types.
        #
        # A member that does not define the call is disregarded unless the call
        # cannot be determined for it at all, e.g., a bare +Class+ responds to
        # +new+ but nothing is known about the type it creates, so +new+ on
        # +Class<Beta> | Class+ is undefined. When unions are not loose, every
        # member of the union must define the call.
        #
        # @param types [Array<Typedef::Concrete>]
        # @return [Array<Pin::Base>]
        def union_method_pins types
          resolved = []
          unresolved = []
          types.each do |type|
            pins = union_member_pins type
            if pins.empty?
              unresolved.push type
            else
              resolved.concat pins
            end
          end
          return [] if unresolved.any? && !api_map.loose_unions
          return [] if unresolved.any? { |type| indeterminate_type? type }

          resolved
        end

        # The pins that define a method call for a single member of a union of
        # types. The member supersedes the types it derives from, and it binds
        # +self+ in the return type to itself, e.g., +Symbol#to_sym+ returns
        # +self+, which must resolve to +Symbol+ even when the receiver is a
        # union such as +String | Symbol+.
        #
        # @param type [Typedef::Concrete]
        # @return [Array<Pin::Base>]
        def union_member_pins type
          pins = method_pins_from([type])
          winner = pins.find { |pin| pin.typedef_typeset.defined? } || pins.first
          return [] unless winner

          [bind_self_to(winner, type)]
        end

        # True if no namespace can be resolved for the type, which leaves every
        # call on it undefined. A class-scoped type names the class it refers to
        # with a parameter, e.g., +Class<Beta>+, so a bare +Class+ names none.
        #
        # @param type [Typedef::Concrete]
        # @return [Boolean]
        def indeterminate_type? type
          type.class? && type.params.empty?
        end

        # @param pin [Pin::Base]
        # @param type [Typedef::Concrete]
        # @return [Pin::Base]
        def bind_self_to pin, type
          typeset = pin.typedef_typeset
          return pin unless typeset.defined?

          pin.proxy(typeset.expand({ 'self' => Union.new([type]) }).to_complex_type)
        end

        # The pins that define a method call for the specified types. Methods
        # inherited from superclasses and modules are included, so the first pin
        # that declares a return type takes precedence over the rest. If none of
        # them are declared, the first pin is kept since its type can still be
        # inferred from the method's body.
        #
        # @param types [Array<Typedef::Concrete>]
        # @return [Array<Pin::Base>]
        def method_pins_from types
          pins = types.flat_map { |type| get_methods(type) }
                      .select { |pin| pin.name == link.word }
                      .map { |pin| find_matching_signature(pin, receiver) }
                      .map { |pin| expand_macros_from_arguments(pin) }
                      .map { |pin| expand_generic_parameters_from_arguments(pin) }
                      .map { |pin| expand_generic_parameters_from_block(pin) }
          return pins if types.length < 2

          [pins.find { |pin| pin.typedef_typeset.defined? } || pins.first].compact
        end

        # @param pin [Pin::Method]
        # @return [Pin::Signature, Pin::Method]
        # @param receiver [Pin::Closure]
        def find_matching_signature pin, receiver
          signatures = pin.is_a?(Pin::Method) ? pin.signatures : [pin]
          signatures.each do |signature|
            next unless arity_matches?(signature, link.arguments, link.with_block?)
            next if !signature.block? && link.with_block?

            arguments = link.arguments.map do |arg|
              Dictionary.new(api_map, source_map, arg).infer
            end
            match = true
            signature.parameters.each.with_index do |par, idx|
              next if compatible_arg?(par, arguments[idx])
              match = false
              break
            end
            return signature if match
          end
          pin
        end

        def compatible_arg? parameter, argument
          return true if parameter.typedef_typeset.to_complex_type.undefined? ||
                         parameter.typedef_typeset.any_generic?
          # @todo Conformance needs to work for typesets
          atype = argument&.to_complex_type || ComplexType::UNDEFINED
          atype.conforms_to?(api_map, parameter.typedef_typeset.to_complex_type, :method_call, %i[allow_empty_params allow_undefined])
        end

        # Expanding generic parameters needs to be done here because we need to
        # infer values from the call link's arguments.
        #
        def expand_generic_parameters_from_arguments pin
          return pin unless pin.is_a?(Pin::Callable)
          # return pin unless pin.typedef_typeset.any_generic?
          return pin unless pin.parameters.map(&:typedef_typeset).any?(&:any_generic?)

          named_values = {}
          pin.parameters.map.with_index do |param, idx|
            arg = Dictionary.new(api_map, source_map, link.arguments[idx]).infer
            next_hash = param.typedef_typeset.extract_generics(arg)
            named_values.merge! next_hash
          end
          expanded = pin.typedef_typeset.expand(named_values)
          pin.proxy(expanded.to_complex_type)
        end

        # Expands the generic parameters of a method call using the block
        # passed at the call site.
        #
        # Some methods declare return types that are determined entirely by
        # their blocks, e.g., +Mutex#synchronize+ is +( +{ () -> generic<X> }
        # -> generic<X> )+. Neither the receiver nor the arguments supply a
        # value for +X+, so it has to be inferred from the block itself.
        #
        # Only the generics shared by the block's return type and the method's
        # return type are bound, leaving generics resolved by the receiver or
        # the arguments untouched.
        #
        # @param pin [Pin::Method, Pin::Signature]
        # @return [Pin::Base]
        def expand_generic_parameters_from_block pin
          return pin unless link.with_block?
          return pin unless pin.is_a?(Pin::Callable)
          return pin if pin.block.nil?

          typeset = pin.typedef_typeset
          return pin unless typeset.any_generic?

          names = (generic_names(pin.block.typedef_typeset) & generic_names(typeset)).uniq
          return pin if names.empty?
          return pin if block_passed_by_reference?

          inferred = Dictionary.new(api_map, source_map, link.block).infer
          return pin if inferred.undefined?

          named_values = names.to_h { |name| [name, inferred] }
          pin.proxy(typeset.expand(named_values).to_complex_type)
        end

        # Blocks that are not written at the call site cannot be inferred, e.g.
        # +&:to_s+ passes a symbol and +&blk+ passes a variable, and calls
        # without a block have no block chain at all.
        #
        # @return [Boolean]
        def block_passed_by_reference?
          return true if link.block.nil? || link.block.node.nil?

          link.block.links.any? do |block_link|
            block_link.is_a?(Source::Chain::BlockSymbol) || block_link.is_a?(Source::Chain::BlockVariable)
          end
        end

        # The names, e.g., +generic<X>+, of the generic tokens within a
        # Typedef node.
        #
        # @param node [Typedef::Typeset, Typedef::Concrete, Typedef::Path, Typedef::Token]
        # @return [Array<String>]
        def generic_names node
          case node
          when Typedef::Typeset
            node.types.flat_map { |type| generic_names type }
          when Typedef::Concrete
            node.all.flat_map { |part| generic_names part }
          when Typedef::Token
            node.generic? ? [node.name] : node.params.flat_map { |par| generic_names Typedef.tokenize(par) }
          else
            []
          end
        end

        # Expands the return type of a method call using YARD macros.
        #
        # @param pin [Pin::Method, Pin::Signature]
        # @return [Pin::Base]
        def expand_macros_from_arguments pin
          anonymous = anonymous_macros(pin)
          names = macro_reference_names(pin)
          return pin unless names.any? || anonymous.any?

          types = names.filter_map do |mac|
            macro = api_map.named_macro(mac)
            next unless macro
            return_types_from_macro(macro, pin)
          end.flatten
          anonymous.each do |macro|
            types.concat return_types_from_macro(macro, pin)
          end
          return pin if types.empty?

          pin = pin.proxy(ComplexType.try_parse(*types))
          named_values = {}
          pin.parameters.each_with_index do |param, idx|
            arg = link.arguments[idx]
            next if arg.nil?
            token = Typedef.tokenize(Solargraph::Parser::ParserGem::NodeMethods.simple_convert(arg.node))
            named_values[param.name] = Union.new([Concrete.new(token)])
          end
          pin.proxy(pin.typedef_typeset.expand(named_values).to_complex_type)
        end

        # The named macros referenced by the pin's docstring. When the pin is
        # an @overload signature, the references may be documented on the
        # method instead of on the signature.
        #
        # @param pin [Pin::Method, Pin::Signature]
        # @return [Array<String>]
        def macro_reference_names pin
          names = pin.macro_names
          names += pin.closure.macro_names if pin.is_a?(Pin::Signature) && pin.closure
          names.uniq
        end

        # Anonymous macros are @!macro directives with no name that carry
        # their macro data inline. Named macro definitions and references
        # are excluded.
        #
        # @param pin [Pin::Method, Pin::Signature]
        # @return [Array<Solargraph::YardMap::Macro>]
        def anonymous_macros pin
          return [] unless pin.closure&.maybe_directives?
          declarations = pin.closure.directives.select do |directive|
            directive.tag.tag_name == 'macro' && directive.tag.name.to_s.empty? && !directive.tag.text.to_s.empty?
          end
          declarations.map { |directive| Solargraph::YardMap::Macro.from_directive(directive, pin.closure) }
        end

        # @param macro [Solargraph::YardMap::Macro]
        # @param pin [Pin::Method, Pin::Signature]
        # @return [Array<String>]
        def return_types_from_macro macro, pin
          expanded = macro.macro_object.expand([pin.name, *pin.parameter_names])
          Solargraph::Source.parse_docstring(expanded).to_docstring.tags(:return).flat_map(&:types)
        end

        # @return [::Array<Pin::Base>]
        def super_pins
          return [] unless nearest_method_pin
          api_map.get_method_stack(nearest_method_pin.namespace, nearest_method_pin.name, scope: nearest_method_pin.context.scope)
                 .reject { |pin| pin.path == nearest_method_pin.path }
                 .map { |pin| expand_self_type(pin) }
        end

        # A superclass method may declare a return type of +self+, which
        # should resolve to the type of the calling context. Detection of
        # +self+ is performed entirely within the Typedef typeset
        # structure, avoiding any reliance on ComplexType.
        #
        # @param pin [Pin::Base]
        # @return [Pin::Base]
        def expand_self_type pin
          typeset = pin.typedef_typeset
          return pin unless selfy?(typeset)
          pin.proxy(typeset.expand({ 'self' => nearest_method_pin.context.to_typedef_typeset }).to_complex_type)
        end

        # True if the given Typedef node contains a +self+ token, either
        # as a base or nested within parameters.
        #
        # @param node [Typedef::Typeset, Typedef::Concrete, Typedef::Token, Typedef::Path]
        # @return [Boolean]
        def selfy? node
          case node
          when Typedef::Typeset
            node.types.any? { |type| selfy?(type) }
          when Typedef::Concrete
            node.all.any? { |part| selfy?(part) }
          when Typedef::Token
            node.name == 'self' || node.params.any? { |par| selfy?(Typedef.tokenize(par)) }
          else
            false
          end
        end

        def nearest_method_pin
          @nearest_method_pin ||= begin
            method_pin = receiver
            method_pin = method_pin.closure until method_pin.is_a?(Pin::Method) || method_pin.nil?
            method_pin
          end
        end

        def yield_receivers
          return [] unless nearest_method_pin

          nearest_method_pin.signatures
                            .map(&:block)
                            .compact
        end

        # @param type [Typedef::Concrete]
        def get_methods type
          namespace = if type.class?
                        # @todo Handle multiple
                        type.params.first.to_s
                      # @todo Exception for tuples
                      elsif type.base.to_s == 'Tuple'
                        'Array'
                      else
                        type.base.to_s
                      end
          scope = if type.class?
                    :class
                  else
                    :instance
                  end
          visibility = method_visibility(type)
          dictionary.api_map.get_methods(namespace, scope: scope, visibility: visibility)
                    .select { |pin| pin.name == link.word }
        end

        # @param type [Typedef::Concrete]
        # @return [Array<Symbol>]
        def method_visibility type
          return %i[public private protected] if link.head?
          # @todo Stop depending on complex types
          return %i[public protected] if type.to_complex_type.to_s == dictionary.closure.context.to_s
          [:public]
        end

        # @todo Callable#arity_matches? doesn't work with Typedef, so it's reimplemented here
        def arity_matches? signature, arguments, with_block
          argcount = arguments.length
          parcount = signature.parameters.count(&:arg?)
          parcount -= 1 if !signature.parameters.empty? && signature.parameters.last.block?
          return false if signature.block? && signature.block_required? && !with_block
          # @todo this and its caller should be changed so that this can
          #   look at the kwargs provided and check names against what
          #   we acccept
          return true if argcount == parcount || (argcount == parcount - 1 && signature.parameters.last.restarg?)
          parcount += signature.parameters.count(&:optarg?)
          return false if argcount > parcount && !(argcount == parcount - 1 && signature.parameters.last.restarg?)
          true
        end
      end
    end
  end
end
