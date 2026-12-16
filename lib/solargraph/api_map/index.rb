# frozen_string_literal: true

module Solargraph
  class ApiMap
    class Index
      include Logging

      # @return [Array<String>]
      attr_reader :macro_method_names

      # @return [Hash{String => Array<Pin::Method>}]
      attr_reader :macro_method_name_pins

      attr_reader :original

      # Methods that carry call site templates, by name. Computed on first
      # use: only conventions mapping call sites need it.
      #
      # @return [Hash{String => Array<Pin::Method>}]
      def call_site_template_pins
        @call_site_template_pins ||= pins_by_class(Pin::Method).reject { |pin| pin.call_site_templates.empty? }
                                                               .group_by(&:name)
      end

      # @param pins [Array<Pin::Base>]
      def initialize pins = []
        @original = pins
        catalog pins
      end

      # @return [Array<Pin::Base>]
      def pins
        @pins ||= []
      end

      # @return [Hash{String => Array<Pin::Namespace>}]
      def namespace_hash
        # @param h [String]
        # @param k [Array<Pin::Namespace>]
        @namespace_hash ||= Hash.new { |h, k| h[k] = [] }
      end

      # @return [Hash{String => Array<Pin::Base>}]
      def pin_class_hash
        # @param h [String]
        # @param k [Array<Pin::Base>]
        @pin_class_hash ||= Hash.new { |h, k| h[k] = [] }
      end

      # @return [Hash{String => Array<Pin::Base>}]
      def path_pin_hash
        # @param h [String]
        # @param k [Array<Pin::Base>]
        @path_pin_hash ||= Hash.new { |h, k| h[k] = [] }
      end

      # @return [Hash{String => ComplexType}]
      def alias_hash
        @alias_hash ||= {}
      end

      # @generic T
      # @param klass [Class<generic<T>>]
      # @return [Set<generic<T>>]
      def pins_by_class klass
        # @type [Set<generic<T>>]
        s = Set.new
        # @sg-ignore need to support destructured args in blocks
        @pin_select_cache[klass] ||= pin_class_hash.each_with_object(s) { |(key, o), n| n.merge(o) if key <= klass }
      end

      # @return [Hash{String => Array<Pin::Reference::Include>}]
      def include_references
        # @param h [String]
        # @param k [Array<String>]
        @include_references ||= Hash.new { |h, k| h[k] = [] }
      end

      # @return [Hash{String => Array<Pin::Reference::Include>}]
      def include_reference_pins
        # @param h [String]
        # @param k [Array<Pin::Reference::Include>]
        @include_reference_pins ||= Hash.new { |h, k| h[k] = [] }
      end

      # @return [Hash{String => Array<Pin::Reference::Extend>}]
      def extend_references
        # @param h [String]
        # @param k [Array<String>]
        @extend_references ||= Hash.new { |h, k| h[k] = [] }
      end

      # @return [Hash{String => Array<Pin::Reference::Prepend>}]
      def prepend_references
        # @param h [String]
        # @param k [Array<String>]
        @prepend_references ||= Hash.new { |h, k| h[k] = [] }
      end

      # @return [Hash{String => Array<Pin::Reference::IncludedMixin>}]
      def included_mixin_references
        # @param h [String]
        # @param k [Array<Pin::Reference::IncludedMixin>]
        @included_mixin_references ||= Hash.new { |h, k| h[k] = [] }
      end

      # @return [Hash{String => Array<Pin::Reference::Superclass>}]
      def superclass_references
        # @param h [String]
        # @param k [Array<String>]
        @superclass_references ||= Hash.new { |h, k| h[k] = [] }
      end

      # @return [Hash{String => Array<Pin::FactoryParameter>}]
      def factory_parameter_hash
        @factory_parameter_hash ||= Hash.new { |h, k| h[k] = [] }
      end

      # @param pins [Enumerable<Pin::Base>]
      # @return [self]
      def merge pins
        deep_clone.catalog pins
      end

      protected

      attr_writer :pins, :pin_select_cache, :namespace_hash, :pin_class_hash, :path_pin_hash, :include_references,
                  :extend_references, :prepend_references, :superclass_references, :factory_parameter_hash,
                  :macro_method_names, :macro_method_name_pins, :included_mixin_references

      # @return [self]
      def deep_clone
        Index.allocate.tap do |copy|
          copy.pin_select_cache = {}
          copy.pins = pins.clone
          copy.macro_method_names = macro_method_names
          %i[
            namespace_hash pin_class_hash path_pin_hash include_references extend_references prepend_references
            superclass_references macro_method_name_pins included_mixin_references
          ].each do |sym|
            copy.send("#{sym}=", send(sym).clone)
            copy.send(sym)&.transform_values!(&:clone)
          end
        end
      end

      # @param new_pins [Enumerable<Pin::Base>]
      #
      # @return [self]
      def catalog new_pins
        # @type [Hash{Class<generic<T>> => Set<generic<T>>}]
        @pin_select_cache = {}
        pins.concat new_pins
        set = new_pins.to_set
        # @param k [String]
        # @param v [Set<Pin::Base>]
        set.classify(&:class)
           .map { |k, v| pin_class_hash[k].concat v.to_a }
        # @param k [String]
        # @param v [Set<Pin::Namespace>]
        set.classify(&:namespace)
           .map { |k, v| namespace_hash[k].concat v.to_a }
        # @param k [String]
        # @param v [Set<Pin::Base>]
        set.classify(&:path)
           .map { |k, v| path_pin_hash[k].concat v.to_a }
        @namespaces = path_pin_hash.keys.compact.to_set
        map_references Pin::Reference::Include, include_references
        map_references Pin::Reference::Prepend, prepend_references
        map_references Pin::Reference::Extend, extend_references
        map_references Pin::Reference::Superclass, superclass_references
        map_references Pin::Reference::IncludedMixin, included_mixin_references
        macro_pins = pins_by_class(Pin::Method).select { |pin| pin.macros.any? }
        @macro_method_names = macro_pins.to_set(&:name)
        @macro_method_name_pins = macro_pins.to_set.classify(&:name)
        @call_site_template_pins = nil
        map_factory_parameters
        map_overrides
        pins_by_class(Pin::Reference::TypeAlias).each { |pin| alias_hash[pin.name] = pin.return_type }
        self
      end

      # @generic T
      # @param klass [Class<generic<T>>]
      # @param hash [Hash{String => Array<generic<T>>}]
      #
      # @return [void]
      def map_references klass, hash
        # @param pin [generic<T>]
        pins_by_class(klass).each do |pin|
          hash[pin.namespace].push pin
        end
      end

      # @return [void]
      def map_overrides
        # @todo should complain when type for 'ovr' is not provided
        # @param ovr [Pin::Reference::Override]
        pins_by_class(Pin::Reference::Override).each do |ovr|
          logger.debug { "ApiMap::Index#map_overrides: Looking at override #{ovr} for #{ovr.name}" }
          pins = path_pin_hash[ovr.name]
          logger.debug { "ApiMap::Index#map_overrides: pins for path=#{ovr.name}: #{pins}" }
          pins.each do |pin|
            new_pin = (path_pin_hash[pin.path.sub('#initialize', '.new')].first if pin.path.end_with?('#initialize'))
            (ovr.tags.map(&:tag_name) + ovr.delete).uniq.each do |tag|
              # @sg-ignore Wrong argument type for
              #   YARD::Docstring#delete_tags: name expected String,
              #   received String, Symbol - delete_tags is ok with a
              #   _ToS, but we should fix anyway
              pin.docstring.delete_tags tag
              new_pin&.docstring&.delete_tags tag
            end
            ovr.tags.each do |tag|
              pin.docstring.add_tag(tag)
              redefine_return_type pin, tag
              pin.reset_generated!

              next unless new_pin

              new_pin.docstring.add_tag(tag)
              redefine_return_type new_pin, tag
              new_pin.reset_generated!
            end
          end
        end
      end

      # @param pin [Pin::Base]
      # @param tag [YARD::Tags::Tag]
      # @return [void]
      def redefine_return_type pin, tag
        # @todo can this be made to not mutate existing pins and use
        #   proxy() / proxy_with_signatures() instead?
        return unless pin && tag.tag_name == 'return'
        pin.instance_variable_set(:@return_type, ComplexType.try_parse(tag.type))
        # Only methods carry signatures; constants and other pins have
        # just the one return type set above.
        return unless pin.is_a?(Pin::Method)
        pin.signatures.each do |sig|
          sig.instance_variable_set(:@return_type, ComplexType.try_parse(tag.type))
        end
      end

      # @return [void]
      def map_factory_parameters
        pins_by_class(Pin::FactoryParameter).each do |fp|
          factory_parameter_hash[fp.method_path] << fp
        end
      end
    end
  end
end
