# frozen_string_literal: true

# HACK: Fix autoload issue
require 'solargraph/source/chain/link'

module Solargraph
  class Source
    #
    # Represents an expression as a single call chain at the parse
    # tree level, made up of constants, variables, and method calls,
    # each represented as a Link object.
    #
    # Computes Pins and/or ComplexTypes representing the interpreted
    # expression.
    #
    class Chain
      include Equality
      include Logging

      autoload :Link,             'solargraph/source/chain/link'
      autoload :Call,             'solargraph/source/chain/call'
      autoload :QCall,            'solargraph/source/chain/q_call'
      autoload :Variable,         'solargraph/source/chain/variable'
      autoload :ClassVariable,    'solargraph/source/chain/class_variable'
      autoload :Constant,         'solargraph/source/chain/constant'
      autoload :InstanceVariable, 'solargraph/source/chain/instance_variable'
      autoload :GlobalVariable,   'solargraph/source/chain/global_variable'
      autoload :Literal,          'solargraph/source/chain/literal'
      autoload :Head,             'solargraph/source/chain/head'
      autoload :If,               'solargraph/source/chain/if'
      autoload :Or,               'solargraph/source/chain/or'
      autoload :BlockVariable,    'solargraph/source/chain/block_variable'
      autoload :BlockSymbol,      'solargraph/source/chain/block_symbol'
      autoload :ZSuper,           'solargraph/source/chain/z_super'
      autoload :Hash,             'solargraph/source/chain/hash'
      autoload :Array,            'solargraph/source/chain/array'
      autoload :Parameter,        'solargraph/source/chain/parameter'

      @@inference_stack = []
      @@inference_depth = 0
      @@inference_invalidation_key = nil
      @@inference_cache = {}

      UNDEFINED_CALL = Chain::Call.new('<undefined>', nil)
      UNDEFINED_CONSTANT = Chain::Constant.new('<undefined>')

      # @return [::Array<Source::Chain::Link>]
      attr_reader :links

      attr_reader :node

      # @param node [Parser::AST::Node, nil]
      # @param links [::Array<Chain::Link>]
      # @param splat [Boolean]
      def initialize links, node = nil, splat = false
        @links = links.clone
        @links.push UNDEFINED_CALL if @links.empty?
        head = true
        @links.map! do |link|
          result = (head ? link.clone_head : link.clone_body)
          head = false
          result
        end
        @node = node
        @splat = splat
      end

      # @return [Chain]
      def base
        # @sg-ignore Need to add nil check here
        @base ||= Chain.new(links[0..-2])
      end

      # Determine potential Pins returned by this chain of words
      #
      # @param api_map [ApiMap]
      #
      # @param name_pin [Pin::Base] A pin representing the closure in
      #   which expression is evaluated (e.g., a Method pin, or a
      #   Module or Class pin if not run within a method - both in
      #   terms of the closure around the chain, as well as the self
      #   type used for any method calls in head position.
      #
      #   Requirements for name_pin:
      #
      #     * name_pin.context: This should be a type representing the
      #       namespace where we can look up non-local variables.  If
      #       it is a Class<X>, we will look up :class scoped
      #       instance variables.
      #
      #     * name_pin.binder: Used for method call lookups only
      #       (Chain::Call links).  For method calls as the first
      #       element in the chain, 'name_pin.binder' should be the
      #       same as name_pin.context above.  For method calls later
      #       in the chain, it changes.  (e.g., for 'b' in a.b.c, it
      #       should represent the type of 'a').
      #
      # @param narrowings [::Array<Pin::Narrowing>] variables and expression
      #   narrowings visible at this point
      #
      # @return [::Array<Pin::Base>] Pins representing possible return
      #   types of this method.
      def define api_map, name_pin, narrowings
        return [] if undefined?

        # working_pin is the surrounding closure pin for the link
        # being processed, whose #binder method will provide the LHS /
        # 'self type' of the next link (same as the  #return_type method
        # --the type of the result so far).
        #
        # @todo ProxyType uses 'type' for the binder, but '
        working_pin = name_pin
        # Lets Chain::Call find narrowings of repeated attr_reader and
        # pure calls; see Pin::ProxyType#receiver_steps
        # @type [::Array<::Array(:lvar, ::Symbol), ::Array(:ivar, ::Symbol),
        #     ::Array(:cvar, ::Symbol), ::Array(:self_call, ::Symbol),
        #     ::Array(:call, ::Symbol),
        #     ::Array(:call, :[], ::Array<::Array(:literal, :str, ::String),
        #       ::Array(:literal, :sym, ::Symbol), ::Array(:literal, :int, ::Integer),
        #       ::Array(:lvar, ::Symbol), ::Array(:ivar, ::Symbol),
        #       ::Array(:cvar, ::Symbol)>)>, nil]
        receiver_steps = []
        # @type [::Array<Pin::LocalVariable>]
        receiver_bindings = []
        # @sg-ignore Need to add nil check here
        links[0..-2].each do |link|
          pins = link.resolve(api_map, working_pin, narrowings)
          type = infer_from_definitions(pins, working_pin, api_map, narrowings)
          if type.undefined?
            logger.debug do
              "Chain#define(links=#{links.map(&:desc)}, name_pin=#{name_pin.inspect}, narrowings=#{narrowings}) => [] - undefined type from #{link.desc}"
            end
            return []
          end
          # We continue to use the context from the head pin, in case
          # we need it to, for instance, provide context for a block
          # evaluation.  However, we use the last link's return type
          # for the binder, as this is chaining off of it, and the
          # binder is now the lhs of the rhs we are evaluating.
          receiver_bindings = pins.grep(Pin::LocalVariable) if receiver_steps&.empty? && link.is_a?(Chain::Call)
          receiver_steps = next_receiver_steps(receiver_steps, link, pins)
          working_pin = Pin::ProxyType.anonymous(name_pin.context,
                                                 binder: type, closure: name_pin, source: :chain,
                                                 receiver_steps: receiver_steps, receiver_bindings: receiver_bindings)
          logger.debug do
            "Chain#define(links=#{links.map(&:desc)}, name_pin=#{name_pin.inspect}, narrowings=#{narrowings}) - after processing #{link.desc}, new working_pin=#{working_pin} with binder #{working_pin.binder}"
          end
        end
        # links is never empty -- the constructor pads an empty links
        # array with UNDEFINED_CALL -- but Array#last is typed nilable.
        last_link = links.last
        return [] if last_link.nil?

        last_link.last_context = working_pin
        last_link.resolve(api_map, working_pin, narrowings)
      end

      # @param api_map [ApiMap]
      # @param name_pin [Pin::Base] The pin for the closure in which this code runs
      # @param narrowings [::Array<Pin::Narrowing>]
      # @return [ComplexType]
      # @sg-ignore
      def infer api_map, name_pin, narrowings
        # includes binder as it is mutable in Pin::Block
        cache_key = [node, node&.location, links, name_pin&.return_type, name_pin&.binder, narrowings]
        if @@inference_invalidation_key == api_map.hash
          cached = @@inference_cache[cache_key]
          return cached if cached
        else
          @@inference_invalidation_key = api_map.hash
          @@inference_cache = {}
        end
        out = infer_uncached(api_map, name_pin, narrowings).downcast_to_literal_if_possible
        logger.debug do
          "Chain#infer() - caching result - cache_key_hash=#{cache_key.hash}, links.map(&:hash)=#{links.map(&:hash)}, links=#{links}, cache_key.map(&:hash) = #{cache_key.map(&:hash)}, cache_key=#{cache_key}"
        end
        @@inference_cache[cache_key] = out
      end

      # @param api_map [ApiMap]
      # @param name_pin [Pin::Base]
      # @param narrowings [::Array<Pin::Narrowing>]
      # @return [ComplexType, ComplexType::UniqueType]
      def infer_uncached api_map, name_pin, narrowings
        pins = define(api_map, name_pin, narrowings)
        if pins.empty?
          logger.debug do
            "Chain#infer_uncached(links=#{links.map(&:desc)}, narrowings=#{narrowings.map(&:desc)}) => undefined - no pins"
          end
          return ComplexType::UNDEFINED
        end
        # @sg-ignore https://github.com/castwide/solargraph/pull/1392
        type = infer_from_definitions(pins, links.last.last_context, api_map, narrowings)
        out = maybe_nil(type, api_map)
        logger.debug do
          "Chain#infer_uncached(links=#{links.map(&:desc)}, narrowings=#{narrowings.map(&:desc)}, " \
            "name_pin=#{name_pin}, name_pin.closure=#{name_pin&.closure&.inspect}, " \
            "name_pin.binder=#{name_pin&.binder}) => #{out.rooted_tags.inspect}"
        end
        out
      end

      # @return [Boolean]
      def literal?
        links.last.is_a?(Chain::Literal)
      end

      # @return [Boolean]
      def require_parameter?
        links.last.is_a?(Chain::Parameter) && links.last.require_parameter?
      end

      def undefined?
        links.any?(&:undefined?)
      end

      def defined?
        !undefined?
      end

      # @return [Boolean]
      def constant?
        links.last.is_a?(Chain::Constant)
      end

      def splat?
        @splat
      end

      # Whether this chain's inferred type should have nil added to it
      # because a `&.` earlier in the chain might have short-circuited
      # evaluation to nil.
      #
      # A `&.` only makes the *immediate* call nil-or-normal-result; a
      # later, non-safe-navigated call in the same chain is still
      # invoked on whatever that produced. If receiver is nil at that
      # point, Ruby calls the method on nil itself instead of skipping
      # it - so nil only continues to flow through subsequent links
      # that NilClass defines as returning `self` (e.g., #tap,
      # #itself). Any other subsequent call resolves to a concrete,
      # non-nil-including type (e.g. NilClass#== returns Boolean), and
      # nil no longer needs to be tracked past that point (unless a
      # later `&.` reintroduces it).
      #
      # @param api_map [ApiMap]
      # @return [Boolean]
      def nullable? api_map
        currently_nullable = false
        links.each do |link|
          if link.nullable?
            currently_nullable = true
            next
          end
          next unless currently_nullable
          next unless link.is_a?(Chain::Call)

          pin = api_map.get_method_stack('NilClass', link.word, scope: :instance).first
          # @sg-ignore Need to add nil check here
          currently_nullable = pin.nil? || pin.return_type.tag == 'self'
        end
        currently_nullable
      end

      include Logging

      # @return [String]
      def desc
        links.map(&:desc).to_s
      end

      def to_s
        desc
      end

      include Logging

      private

      # @param pins [::Array<Pin::Base>]
      # @param name_pin [Pin::Base]
      # @param api_map [ApiMap]
      # @param narrowings [::Array<Pin::Narrowing>]
      # @return [ComplexType, ComplexType::UniqueType]
      def infer_from_definitions pins, name_pin, api_map, narrowings
        # @type [::Array<ComplexType, ComplexType::UniqueType>]
        types = []
        unresolved_pins = []
        # @todo this param tag shouldn't be needed to probe the type
        # @todo ...but given it is needed, typecheck should complain that it is needed
        # @param pin [Pin::Base]
        pins.each do |pin|
          # Avoid infinite recursion
          next if @@inference_stack.include?(pin)

          @@inference_stack.push pin
          type = pin.typify(api_map)
          @@inference_stack.pop
          if type.defined?
            if type.generic?
              # @todo even at strong, no typechecking complaint
              #   happens when a [Pin::Base,nil] is passed into a method
              #   that accepts only [Pin::Namespace] as an argument
              # @sg-ignore Need to add nil check here
              type = type.resolve_generics(pin.closure, name_pin.binder)
            end
            types << type
          else
            unresolved_pins << pin
          end
        end

        # Limit method inference recursion
        return ComplexType::UNDEFINED if @@inference_depth >= 10 && pins.first.is_a?(Pin::Method)

        @@inference_depth += 1
        # @param pin [Pin::Base]
        unresolved_pins.each do |pin|
          # Avoid infinite recursion
          next if @@inference_stack.include?(pin.identity)

          @@inference_stack.push(pin.identity)
          type = pin.probe(api_map)
          @@inference_stack.pop
          types.push type if type
        end
        @@inference_depth -= 1

        type = if types.empty?
                 ComplexType::UNDEFINED
               elsif types.length > 1
                 # Move nil to the end by convention

                 # @param a [ComplexType::UniqueType]
                 sorted = types.flat_map(&:items).sort { |a, _| a.tag == 'nil' ? 1 : 0 }
                 ComplexType.new(sorted.uniq)
               else
                 ComplexType.new(types)
               end
        if name_pin.nil? || name_pin.context.undefined?
          # up to downstream to resolve self type
          return type
        end
        type.self_to_type(name_pin.context)
      end

      # Extends receiver steps (see #define) with the step `link` reads, or
      # breaks the chain (returns nil) once `link` is anything other than a
      # variable or an argument-less attr_reader or pure (RBS %a{pure})
      # call, the only ones known to return the same value on a repeat call.
      #
      # @param steps [::Array<::Array(:lvar, ::Symbol), ::Array(:ivar, ::Symbol),
      #     ::Array(:cvar, ::Symbol), ::Array(:self_call, ::Symbol),
      #     ::Array(:call, ::Symbol),
      #     ::Array(:call, :[], ::Array<::Array(:literal, :str, ::String),
      #       ::Array(:literal, :sym, ::Symbol), ::Array(:literal, :int, ::Integer),
      #       ::Array(:lvar, ::Symbol), ::Array(:ivar, ::Symbol),
      #       ::Array(:cvar, ::Symbol)>)>, nil] see Pin::ProxyType#receiver_steps
      # @param link [Chain::Link]
      # @param pins [::Array<Pin::Base>] what `link` resolved to
      # @return [::Array<::Array(:lvar, ::Symbol), ::Array(:ivar, ::Symbol),
      #     ::Array(:cvar, ::Symbol), ::Array(:self_call, ::Symbol),
      #     ::Array(:call, ::Symbol),
      #     ::Array(:call, :[], ::Array<::Array(:literal, :str, ::String),
      #       ::Array(:literal, :sym, ::Symbol), ::Array(:literal, :int, ::Integer),
      #       ::Array(:lvar, ::Symbol), ::Array(:ivar, ::Symbol),
      #       ::Array(:cvar, ::Symbol)>)>, nil]
      def next_receiver_steps steps, link, pins
        return nil if steps.nil?
        return nil unless steps.empty? || link.is_a?(Chain::Call)
        # explicit self, e.g. 'self' in 'self.location', reads like a bare call
        return steps if link.is_a?(Chain::Head) && link.word == 'self'
        return [[:ivar, link.word.to_sym]] if link.is_a?(Chain::InstanceVariable)
        return nil unless link.is_a?(Chain::Call) && !link.is_a?(Chain::ZSuper)
        return nil if link.with_block? || !link.arguments.empty? || pins.empty?
        return [[:lvar, link.word.to_sym]] if steps.empty? && pins.all?(Pin::LocalVariable)
        return nil unless pins.all? { |pin| pin.is_a?(Pin::Method) && (pin.attribute? || pin.pure?) }

        # a call with no receiver but self, e.g. 'location' in 'location.filename'
        steps + [[steps.empty? ? :self_call : :call, link.word.to_sym]]
      end

      # @param type [ComplexType, ComplexType::UniqueType]
      # @param api_map [ApiMap]
      # @return [ComplexType, ComplexType::UniqueType]
      def maybe_nil type, api_map
        return type if type.undefined? || type.void? || type.nullable?
        return type unless nullable?(api_map)
        ComplexType.new(type.items + [ComplexType::NIL])
      end

      protected

      # @sg-ignore Fix "Not enough arguments to Module#protected"
      def equality_fields
        [links, node]
      end
    end
  end
end
