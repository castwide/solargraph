# frozen_string_literal: true

module Solargraph
  class ApiMap
    # Queryable collection of Pins representing a Workspace, gems and the Ruby
    # core.
    #
    class Store
      attr_reader :indexes

      # @param pinsets [Array<Enumerable<Pin::Base>>]
      def initialize *pinsets
        catalog pinsets
      end

      # @return [Array<Solargraph::Pin::Base>]
      def pins
        index.pins
      end

      # @param pinsets [Array<Array<Pin::Base>>]
      # @return [Boolean] True if the index was updated
      def update *pinsets
        return catalog(pinsets) if pinsets.length != current.length

        pinsets = pinsets.map { |src| Pinset.normalize(src) }
        changed = pinsets.find_index.with_index { |pinset, idx| current[idx] != pinset }
        return false unless changed
        Solargraph.logger.warn "Changing at pinset #{changed}"
        # @sg-ignore https://github.com/castwide/solargraph/pull/1474
        return catalog(pinsets) if changed.zero?

        @current = pinsets
        # @todo Fix this map
        @fqns_pins_map = nil

        # @sg-ignore Unresolved call to each_with_index on Array<Array<Solargraph::Pin::Base>>, nil
        pinsets[changed..].each_with_index do |pinset, idx|
          indexes[changed + idx] = if pinset.pins.empty?
                                     indexes[changed + idx - 1]
                                   else
                                     indexes[changed + idx - 1].merge(pinset.pins)
                                   end
        end
        constants.clear
        cached_qualify_superclass.clear
        true
      end

      def to_s
        self.class.to_s
      end

      def inspect
        to_s
      end

      # @param fqns [String]
      # @param visibility [Array<Symbol>]
      # @return [Enumerable<Solargraph::Pin::Namespace, Solargraph::Pin::Constant>]
      def get_constants fqns, visibility = [:public]
        namespace_children(fqns).select do |pin|
          # @sg-ignore https://github.com/castwide/solargraph/pull/1494
          !pin.name.empty? && (pin.is_a?(Pin::Namespace) || pin.is_a?(Pin::Constant)) && visibility.include?(pin.visibility)
        end
      end

      # @param fqns [String]
      # @param scope [Symbol]
      # @param visibility [Array<Symbol>]
      # @return [Enumerable<Solargraph::Pin::Method>]
      def get_methods fqns, scope: :instance, visibility: [:public]
        namespace_children(fqns).select do |pin|
          pin.is_a?(Pin::Method) && pin.scope == scope && visibility.include?(pin.visibility)
        end
      end

      BOOLEAN_SUPERCLASS_PIN = Pin::Reference::Superclass.new(name: 'Boolean', closure: Pin::ROOT_PIN,
                                                              source: :solargraph)
      OBJECT_SUPERCLASS_PIN = Pin::Reference::Superclass.new(name: 'Object', closure: Pin::ROOT_PIN,
                                                             source: :solargraph)

      # @param fqns [String, nil]
      # @return [Pin::Reference::Superclass, nil]
      def get_superclass fqns
        return nil if fqns.nil? || fqns.empty?
        return BOOLEAN_SUPERCLASS_PIN if %w[TrueClass FalseClass].include?(fqns)

        # @sg-ignore https://github.com/castwide/solargraph/pull/1422
        superclass_references[fqns].first || try_special_superclasses(fqns)
      end

      # @param fq_sub_tag [String]
      # @return [String, nil]
      def qualify_superclass fq_sub_tag
        cached_qualify_superclass[fq_sub_tag] || qualify_and_cache_superclass(fq_sub_tag)
        type = ComplexType.try_parse(fq_sub_tag)
        return type.simplify_literals.to_s if type.literal?
        ref = get_superclass(fq_sub_tag)
        return unless ref
        res = constants.dereference(ref)
        return unless res
        res
      end

      # @param fqns [String]
      # @return [Array<Pin::Reference::Include>]
      def get_includes fqns
        include_references[fqns] || []
      end

      # @param fqns [String]
      # @return [Array<Pin::Reference::Prepend>]
      def get_prepends fqns
        prepend_references[fqns] || []
      end

      # @param fqns [String]
      # @return [Array<Pin::Reference::Extend>]
      def get_extends fqns
        extend_references[fqns] || []
      end

      # @param fqns [String]
      # @return [Array<Pin::Reference::IncludedMixin>]
      def get_included_mixins fqns
        index.included_mixin_references[fqns] || []
      end

      # @param path [String]
      # @return [Array<Solargraph::Pin::Base>]
      # @sg-ignore https://github.com/castwide/solargraph/pull/1494
      def get_path_pins path
        index.path_pin_hash[path]
      end

      # @param fqns [String, nil]
      # @param scope [Symbol] :class or :instance
      # @return [Enumerable<Solargraph::Pin::Base>]
      def get_instance_variables fqns, scope = :instance
        all_instance_variables.select do |pin|
          pin.binder.namespace == fqns && pin.binder.scope == scope
        end
      end

      # @param fqns [String]
      #
      # @return [Enumerable<Solargraph::Pin::ClassVariable>]
      def get_class_variables fqns
        namespace_children(fqns).select { |pin| pin.is_a?(Pin::ClassVariable) }
      end

      # @return [Enumerable<Solargraph::Pin::Base>]
      def get_symbols
        symbols.uniq(&:name)
      end

      # @param fqns [String]
      # @return [Boolean]
      def namespace_exists? fqns
        fqns_pins(fqns).any?
      end

      # @return [Enumerable<Solargraph::Pin::Namespace>]
      def namespace_pins
        pins_by_class(Solargraph::Pin::Namespace)
      end

      # @return [Set<Solargraph::Pin::Method>]
      def method_pins
        pins_by_class(Solargraph::Pin::Method)
      end

      # @return [Hash{String => YardMap::Macro}]
      def named_macros
        @named_macros ||= begin
          result = {}
          pins.each do |pin|
            pin.macros.select { |m| m.tag.tag_name == 'macro' && !m.tag.text.empty? }.each do |macro|
              next if macro.tag.name.nil? || macro.tag.name.empty?
              result[macro.tag.name] = macro
            end
          end
          result
        end
      end

      # @return [Enumerable<Pin::Block>]
      def block_pins
        pins_by_class(Pin::Block)
      end

      # @generic T
      # @param klass [Class<generic<T>>]
      # @return [Set<generic<T>>]
      def pins_by_class klass
        index.pins_by_class klass
      end

      # @param fqns [String, nil]
      # @return [Array<Solargraph::Pin::Namespace>]
      # @sg-ignore https://github.com/castwide/solargraph/pull/1494
      def fqns_pins fqns
        return [] if fqns.nil?
        if fqns.include?('::')
          parts = fqns.split('::')
          name = parts.pop
          base = parts.join('::')
        else
          base = ''
          name = fqns
        end
        fqns_pins_map[[base, name]]
      end

      # Get all ancestors (superclasses, includes, prepends, extends) for a namespace
      # @param fqns [String] The fully qualified namespace
      # @return [Array<String>] Array of ancestor namespaces including the original
      def get_ancestors fqns
        return [] if fqns.nil? || fqns.empty?

        ancestors = [fqns]
        visited = Set.new
        queue = [fqns]

        until queue.empty?
          current = queue.shift
          next if current.nil? || current.empty? || visited.include?(current)
          visited.add(current)

          current = current.gsub(/^::/, '')

          # Add superclass
          ref = get_superclass(current)
          superclass = ref && constants.dereference(ref)
          if superclass && !superclass.empty? && !visited.include?(superclass)
            ancestors << superclass
            queue << superclass
          end

          # Add includes, prepends, and extends
          # @type [Array<Array<Pin::Reference>>]
          ref_lists = [get_includes(current), get_prepends(current), get_extends(current)]
          ref_lists.each do |refs|
            next if refs.nil?
            # @param ref [String]
            refs.map(&:type).map(&:to_s).each do |ref|
              next if ref.nil? || ref.empty? || visited.include?(ref)
              ancestors << ref
              queue << ref
            end
          end
        end

        ancestors.compact.uniq
      end

      # Get factory parameters for a method pin.
      #
      # @param method_pin [Pin::Method]
      # @return [Array<Pin::FactoryParameter>]
      def factory_parameters_for_method method_pin
        factory_parameter_hash[method_pin.path] || []
      end

      # @param fqns [String]
      #
      # @return [Array<Solargraph::Pin::Reference>]
      def get_ancestor_references fqns
        (get_prepends(fqns) + get_includes(fqns) + [get_superclass(fqns)]).compact
      end

      # @return [Constants]
      def constants
        @constants ||= Constants.new(self)
      end

      # @param name [String]
      # @return [ComplexType, nil]
      def unalias name
        index.alias_hash[name]
      end

      # @return [Set<String>]
      def macro_method_names
        index.macro_method_names
      end

      # @return [Hash{String => Set<Pin::Method>}]
      def macro_method_name_pins
        index.macro_method_name_pins
      end

      private

      # @return [Index]
      def index
        indexes.last || Index.new
      end

      # @param pinsets [Array<Array<Pin::Base>>]
      #
      # @return [true]
      def catalog pinsets
        pinsets = pinsets.map { |src| Pinset.normalize(src) }
        # @type [Array<Index>]
        @indexes = []
        @current = pinsets
        pinsets.each do |pinset|
          # @sg-ignore https://github.com/castwide/solargraph/pull/1338
          if @indexes.last && pinset.pins.empty?
            @indexes.push @indexes.last
          else
            # @sg-ignore https://github.com/castwide/solargraph/pull/1338
            @indexes.push(@indexes.last&.merge(pinset.pins) || Solargraph::ApiMap::Index.new(pinset.pins))
          end
        end
        constants.clear
        cached_qualify_superclass.clear
        true
      end

      # @return [Hash{::Array(String, String) => ::Array<Pin::Namespace>}]
      def fqns_pins_map
        # @param h [Hash{::Array(String, String) => ::Array<Pin::Namespace>}]
        # @param base [String]
        # @param name [String]
        @fqns_pins_map ||= Hash.new do |h, (base, name)|
          value = namespace_children(base).select { |pin| pin.name == name && pin.is_a?(Pin::Namespace) }
          h[[base, name]] = value
        end
      end

      # @return [Enumerable<Solargraph::Pin::Symbol>]
      def symbols
        index.pins_by_class(Pin::Symbol)
      end

      # @return [Hash{String => Array<Pin::Reference::Superclass>}]
      def superclass_references
        index.superclass_references
      end

      # @return [Hash{String => Array<Pin::Reference::Include>}]
      def include_references
        index.include_references
      end

      # @return [Hash{String => Array<Solargraph::Pin::Reference::Include>}]
      def include_reference_pins
        index.include_reference_pins
      end

      # @return [Hash{String => Array<Pin::Reference::Prepend>}]
      def prepend_references
        index.prepend_references
      end

      # @return [Hash{String => Array<Pin::Reference::Extend>}]
      def extend_references
        index.extend_references
      end

      # @return [Hash{String => Array<Pin::FactoryParameter>}]
      def factory_parameter_hash
        index.factory_parameter_hash
      end

      # @param name [String]
      # @return [Enumerable<Solargraph::Pin::Base>]
      # @sg-ignore https://github.com/castwide/solargraph/pull/1422
      def namespace_children name
        return [] unless index.namespace_hash.key?(name)
        index.namespace_hash[name]
      end

      # @return [Enumerable<Pin::InstanceVariable>]
      def all_instance_variables
        index.pins_by_class(Pin::InstanceVariable)
      end

      # @param fqns [String]
      # @return [Pin::Reference::Superclass, nil]
      def try_special_superclasses fqns
        return OBJECT_SUPERCLASS_PIN if fqns == 'Boolean'
        return OBJECT_SUPERCLASS_PIN if !%w[BasicObject Object].include?(fqns) && namespace_exists?(fqns)

        sub = ComplexType.try_parse(fqns)
        return get_superclass(sub.simplify_literals.name) if sub.literal?

        get_superclass(sub.namespace) if sub.namespace != fqns
      end

      # @param fq_sub_tag [String]
      # @return [String, nil]
      # @sg-ignore https://github.com/castwide/solargraph/pull/1451
      def qualify_and_cache_superclass fq_sub_tag
        # @sg-ignore https://github.com/castwide/solargraph/pull/1451
        cached_qualify_superclass[fq_sub_tag] = uncached_qualify_superclass(fq_sub_tag)
      end

      # @return [Hash{String => String, nil}]
      def cached_qualify_superclass
        @cached_qualify_superclass ||= {}
      end

      # @param fq_sub_tag [String]
      # @return [String, nil]
      def uncached_qualify_superclass fq_sub_tag
        type = ComplexType.try_parse(fq_sub_tag)
        return type.simplify_literals.to_s if type.literal?
        ref = get_superclass(fq_sub_tag)
        return unless ref
        res = constants.dereference(ref)
        return unless res
        res + type.substring
      end

      # @return [Array<Pinset>]
      # @sg-ignore https://github.com/castwide/solargraph/pull/1338
      def current
        @current ||= []
      end
    end
  end
end
