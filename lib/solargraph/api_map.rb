# frozen_string_literal: true

require 'pathname'
require 'yard'
require 'solargraph/yard_tags'

module Solargraph
  # An aggregate provider for information about Workspaces, Sources, gems, and
  # the Ruby core.
  #
  class ApiMap
    autoload :Cache,          'solargraph/api_map/cache'
    autoload :SourceToYard,   'solargraph/api_map/source_to_yard'
    autoload :Pinset,         'solargraph/api_map/pinset'
    autoload :Store,          'solargraph/api_map/store'
    autoload :Index,          'solargraph/api_map/index'
    autoload :Constants,      'solargraph/api_map/constants'

    include Equality

    # @param pins [Array<Solargraph::Pin::Base>]
    # @param loose_unions [Boolean] if true, a potential type can be
    #   inferred if ANY of the UniqueTypes in the base chain's
    #   ComplexType match it. If false, every single UniqueTypes in
    #   the base must be ALL able to independently provide this
    #   type.  The former is useful during completion, but the
    #   latter is best for typechecking at higher levels.
    #
    def initialize pins: [], store: nil, loose_unions: true
      @source_map_hash = {}
      @cache = Cache.new
      @loose_unions = loose_unions
      @store = store
      index pins
    end

    #
    # This is a mutable object, which is cached in the Chain class -
    # if you add any fields which change the results of calls (not
    # just caches), please also change `equality_fields` below.
    #

    # @param other [Object]
    def eql? other
      self.class == other.class &&
        # @sg-ignore flow sensitive typing needs to handle self.class == other.class
        equality_fields == other.equality_fields
    end

    # @param other [Object]
    def == other
      eql?(other)
    end

    # @return [Integer]
    def hash
      equality_fields.hash
    end

    attr_reader :loose_unions

    def to_s
      self.class.to_s
    end

    # avoid enormous dump
    def inspect
      to_s
    end

    # @param pins [Array<Pin::Base>]
    # @return [self]
    def index pins
      # @todo This implementation is incomplete. It should probably create a
      #   Bench.
      @source_map_hash = {}
      conventions_environ.clear
      cache.clear
      store.update Collection::Core.pinset, pins
      self
    end

    # Map a single source.
    #
    # @param source [Source]
    # @param live [Boolean] True for live source map (active editor file)
    # @return [self]
    def map source, live: false
      map = Solargraph::SourceMap.map(source)
      catalog Bench.new(source_maps: [map], live_map: live ? map : nil)
      self
    end

    # Catalog a bench.
    #
    # @param bench [Bench]
    # @return [self]
    def catalog bench
      start_time = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      @workspace = bench.workspace
      @source_map_hash = bench.source_map_hash
      # @type [Array<Pin::Base>]
      iced_pins = bench.icebox.flat_map(&:pins)
      live_pins = bench.live_map&.all_pins || []
      conventions_environ.clear
      source_map_hash.each_value do |map|
        conventions_environ.merge map.conventions_environ
      end
      external.update(bench.external_requires.to_a + conventions_environ.requires, addon.gem_names)
      if store.update(Collection::Core.pinset, external, conventions_environ.pins, addon.pins, iced_pins, live_pins)
        unless Convention.conventions.empty? || @convention_warning
          @convention_warning = true
          Solargraph.logger.warn 'Convention is deprecated and will be removed in a future release. Use a Plugin implementation instead.'
          Solargraph.logger.warn "Currently registered conventions: #{Convention.conventions.map(&:class).join(',')}"
        end
        cache.clear
        addon.clear
        Plugin.registry.each do |plugin|
          panel ||= Plugin::Panel.new(api_map: self, source_maps: bench.source_maps, live_map: bench.live_map, gem_names: external.configured_gem_names)
          added = plugin.new(panel).addon
          addon.gem_names.concat added.gem_names
          addon.pins.concat added.pins
        rescue StandardError => e
          Solargraph.logger.warn "#{plugin} failed - [#{e.class}] #{e.message}"
        end
        # @todo Determine what needs to be sent to global conventions
        conventions_environ.merge Convention.for_global(nil)
        external.update(bench.external_requires.to_a + conventions_environ.requires, addon.gem_names)
        cache.clear if store.update(Collection::Core.pinset, external, conventions_environ.pins, addon.pins, iced_pins, live_pins)
      end

      Solargraph.logger.info "Cataloging ApiMap finished in #{Process.clock_gettime(Process::CLOCK_MONOTONIC) - start_time} seconds"
      self
    end

    def external
      @external ||= External.new(workspace&.directory, [])
    end

    def unresolved_requires
      external.unresolved_requires
    end

    def unloaded_gems
      external.unloaded_gems
    end

    def macro_method_names
      store.macro_method_names
    end

    def macro_method_name_pins
      store.macro_method_name_pins
    end

    # @param name [String, nil]
    # @return [Solargraph::YardMap::Macro, nil]
    def named_macro name
      # @sg-ignore Need to add nil check here
      store.named_macros[name]
    end

    # @return [Set<String>]
    def required
      @required ||= Set.new
    end

    # @return [Environ]
    def conventions_environ
      @conventions_environ ||= Environ.new
    end

    # @param filename [String]
    # @param position [Position, Array(Integer, Integer)]
    # @return [Source::Cursor]
    def cursor_at filename, position
      position = Position.normalize(position)
      raise FileNotFoundError, "File not found: #{filename}" unless source_map_hash.key?(filename)
      source_map_hash[filename].cursor_at(position)
    end

    # Get a clip by filename and position.
    #
    # @param filename [String]
    # @param position [Position, Array(Integer, Integer)]
    # @return [SourceMap::Clip]
    def clip_at filename, position
      position = Position.normalize(position)
      clip(cursor_at(filename, position))
    end

    # Create an ApiMap with a workspace in the specified directory.
    #
    # @param directory [String]
    # @param loose_unions [Boolean] See #initialize
    #
    # @return [ApiMap]
    def self.load directory, loose_unions: true
      api_map = new(loose_unions: loose_unions)
      workspace = Solargraph::Workspace.new(directory)
      # api_map.catalog Bench.new(workspace: workspace)
      library = Library.new(workspace)
      library.map!
      api_map.catalog library.bench
      api_map
    end

    class << self
      include Logging
    end

    # Create an ApiMap with a workspace in the specified directory and cache
    # any missing gems.
    #
    #
    # @param directory [String]
    # @param out [IO, StringIO, nil] The output stream for messages
    # @param loose_unions [Boolean] See #initialize
    #
    # @return [ApiMap]
    def self.load_with_cache directory, out = $stderr, loose_unions: true
      api_map = load(directory, loose_unions: loose_unions)
      return api_map if api_map.external.unloaded_gems.empty?

      api_map.external.unloaded_gems.each do |metagem|
        out&.puts "Caching gem #{metagem.name} (#{metagem.cache_name})"
        Collection::Gem.load metagem, api_map.workspace.config.plugins
      end
      load(directory, loose_unions: loose_unions)
    end

    # @return [Array<Solargraph::Pin::Base>]
    def pins
      store.pins.clone.freeze
    end

    # An array of pins based on Ruby keywords (`if`, `end`, etc.).
    #
    # @return [Enumerable<Solargraph::Pin::Keyword>]
    def keyword_pins
      store.pins_by_class(Pin::Keyword)
    end

    # An array of pins based on factory parameters.
    #
    # @return [Enumerable<Solargraph::Pin::FactoryParameter>]
    def factory_parameter_pins
      store.pins_by_class(Pin::FactoryParameter)
    end

    # Get factory parameters for a method pin.
    #
    # @param method_pin [Solargraph::Pin::Method]
    # @return [Array<Solargraph::Pin::FactoryParameter>]
    def factory_parameters_for_method method_pin
      store.factory_parameters_for_method(method_pin)
    end

    # @param name [String]
    # @return [ComplexType, nil]
    def unalias name
      store.unalias(name)
    end

    # True if the namespace exists.
    #
    # @param name [String] The namespace to match
    # @param context [String] The context to search
    # @return [Boolean]
    def namespace_exists? name, context = ''
      !qualify(name, context).nil?
    end

    # Get suggestions for constants in the specified namespace. The result
    # may contain both constant and namespace pins.
    #
    # @param namespace [String] The namespace
    # @param contexts [Array<String>] The contexts
    # @return [Array<Solargraph::Pin::Constant, Solargraph::Pin::Namespace>]
    def get_constants namespace, *contexts
      namespace ||= ''
      gates = contexts.clone
      gates.push '' if contexts.empty? && namespace.empty?
      gates.push namespace unless namespace.empty?
      store.constants
           .collect(gates)
           .select { |pin| namespace.empty? || contexts.empty? || pin.namespace == namespace }
           .select { |pin| pin.visibility == :public || pin.namespace == namespace }
    end

    # @param namespace [String]
    # @param context [String]
    # @return [Array<Pin::Namespace>]
    def get_namespace_pins namespace, context
      store.fqns_pins(qualify(namespace, context))
    end

    # Determine fully qualified tag for a given tag used inside the
    # definition of another tag ("context"). This method will start
    # the search in the specified context until it finds a match for
    # the tag.
    #
    # Does not recurse into qualifying the type parameters, but
    # returns any which were passed in unchanged.
    #
    # @param tag [String, nil] The namespace to
    #   match, complete with generic parameters set to appropriate
    #   values if available
    # @param gates [Array<String>] The fully qualified context in which
    #   the tag was referenced; start from here to resolve the name.
    #   Should not be prefixed with '::'.
    # @return [String, nil] fully qualified tag
    def qualify tag, *gates
      store.constants.qualify(tag, *gates)
    end

    # @see Store::Constants#resolve
    #
    # @param name [String]
    # @param gates [Array<String, Array<String>>]
    # @return [String, nil]
    def resolve name, *gates
      store.constants.resolve(name, *gates)
    end

    # Get a fully qualified namespace from a reference pin.
    #
    # @param pin [Pin::Reference]
    # @return [String, nil]
    def dereference pin
      store.constants.dereference(pin)
    end

    # @param fqns [String]
    # @return [Array<Pin::Reference::Extend>]
    def get_extends fqns
      store.get_extends(fqns)
    end

    # @param fqns [String]
    # @return [Array<Pin::Reference::Include>]
    def get_includes fqns
      store.get_includes(fqns)
    end

    # Get an array of instance variable pins defined in specified namespace
    # and scope.
    #
    # @param namespace [String] A fully qualified namespace
    # @param scope [Symbol] :instance or :class
    # @return [Array<Solargraph::Pin::InstanceVariable>]
    def get_instance_variable_pins namespace, scope = :instance
      result = []
      [namespace]
      result.concat store.get_instance_variables(namespace, scope)
      sc_fqns = namespace
      while (sc = store.get_superclass(sc_fqns))
        # @sg-ignore flow sensitive typing needs to handle "if foo = bar"
        sc_fqns = store.constants.dereference(sc)
        result.concat store.get_instance_variables(sc_fqns, scope)
      end
      result
    end

    # Find a variable pin by name and where it is used.
    #
    # Resolves our most specific view of this variable's type by
    # preferring pins created by flow-sensitive typing when we have
    # them based on the Closure and Location.
    #
    # @param candidates [Array<Pin::BaseVariable>]
    # @param name [String]
    # @param closure [Pin::Closure]
    # @param location [Location, nil]
    #
    # @return [Pin::BaseVariable, nil]
    def var_at_location candidates, name, closure, location
      return unless location

      visible_vars(candidates, name, closure, location).inject(&:combine_with)
    end

    # Find every definition of a variable visible where it is used.
    #
    # Where #var_at_location returns the visible candidates merged into
    # one pin, this returns that merged pin once per definition location,
    # so each definition still carries the merged type. A candidate that
    # stands for several definitions contributes each of its
    # Pin::Base#definition_locations.
    #
    # @param candidates [Array<Pin::BaseVariable>]
    # @param name [String]
    # @param closure [Pin::Closure]
    # @param location [Location, nil]
    #
    # @return [Array<Pin::BaseVariable>] One pin per distinct location,
    #   sorted by file and position
    def var_definitions_at candidates, name, closure, location
      return [] unless location

      visible = visible_vars(candidates, name, closure, location)
      merged = visible.inject(&:combine_with)
      return [] unless merged

      visible.flat_map(&:definition_locations)
             .uniq
             .sort_by { |loc| [loc.filename.to_s, loc.range.start.line, loc.range.start.character] }
             .map { |loc| merged.at_location(loc) }
    end

    # Get an array of class variable pins for a namespace.
    #
    # @param namespace [String] A fully qualified namespace
    # @return [Enumerable<Solargraph::Pin::ClassVariable>]
    def get_class_variable_pins namespace
      prefer_non_nil_variables(store.get_class_variables(namespace))
    end

    # @return [Enumerable<Solargraph::Pin::Base>]
    def get_symbols
      store.get_symbols
    end

    # @return [Enumerable<Solargraph::Pin::GlobalVariable>]
    def get_global_variable_pins
      store.pins_by_class(Pin::GlobalVariable)
    end

    # Pins that declare the type of a global variable, from the highest
    # rank that declares one: core (core RBS and Solargraph's core fills),
    # then non-core RBS (stdlib, gem and RBS collection signatures) and
    # YARD tags in gem source as equals, whose types are unioned, then the
    # workspace. Assignments neither widen nor narrow the declared type.
    # An `untyped` declaration counts as none, so a concrete type of a
    # lower rank beats it, and without one the assignments decide.
    #
    # @param name [String]
    # @return [Array<Solargraph::Pin::GlobalVariable>]
    def get_declared_global_variable_pins name
      declared = get_global_variable_pins.select do |pin|
        pin.name == name && pin.docstring.has_tag?('type') && !pin.typify(self).undefined?
      end
      top_rank = declared.map { |pin| declaration_rank(pin) }.min
      declared.select { |pin| declaration_rank(pin) == top_rank }
    end

    # @return [Enumerable<Solargraph::Pin::Block>]
    def get_block_pins
      store.pins_by_class(Pin::Block)
    end

    # Get an array of methods available in a particular context.
    #
    # @param rooted_tag [String] The fully qualified namespace to search for methods
    # @param scope [Symbol] :class or :instance
    # @param visibility [Array<Symbol>] :public, :protected, and/or :private
    # @param deep [Boolean] True to include superclasses, mixins, etc.
    # @return [Array<Solargraph::Pin::Method>]
    def get_methods rooted_tag, scope: :instance, visibility: [:public], deep: true
      rooted_type = ComplexType.try_parse(rooted_tag)
      fqns = rooted_type.namespace
      namespace_pin = store.get_path_pins(fqns).select { |p| p.is_a?(Pin::Namespace) }.first
      cached = cache.get_methods(rooted_tag, scope, visibility, deep)
      return cached.clone unless cached.nil?
      # @type [Array<Solargraph::Pin::Method>]
      result = []
      skip = Set.new
      if rooted_tag == ''
        # @todo Implement domains
        conventions_environ.domains.each do |domain|
          type = ComplexType.try_parse(domain)
          next if type.undefined?
          result.concat inner_get_methods(type.name, type.scope, visibility, deep, skip)
        end
        result.concat inner_get_methods(rooted_tag, :class, visibility, deep, skip)
        result.concat inner_get_methods(rooted_tag, :instance, visibility, deep, skip)
        result.concat inner_get_methods('Kernel', :instance, visibility, deep, skip)
      else
        result.concat inner_get_methods(rooted_tag, scope, visibility, deep, skip)
        unless %w[Class Class<Class>].include?(rooted_tag)
          result.map! do |pin|
            next pin unless pin.path == 'Class#new'
            init_pin = get_method_stack(rooted_tag, 'initialize').first
            next pin unless init_pin

            type = ComplexType::SELF
            new_pin = Pin::Method.new(
              name: 'new',
              scope: :class,
              location: init_pin.location,
              return_type: type,
              comments: init_pin.comments,
              closure: init_pin.closure,
              source: init_pin.source,
              type_location: init_pin.type_location
            )
            new_pin.parameters = init_pin.parameters.map do |init_param|
              param = init_param.clone
              param.closure = new_pin
              param.reset_generated!
              param
            end.freeze
            new_pin.signatures = init_pin.signatures.map do |init_sig|
              sig = init_sig.proxy(type)
              sig.parameters = init_sig.parameters.map do |param|
                param = param.clone
                param.closure = new_pin
                param.reset_generated!
                param
              end.freeze
              sig.closure = new_pin
              sig.reset_generated!
              sig
            end.freeze
            new_pin
          end
        end
        result.concat inner_get_methods('Kernel', :instance, [:public], deep, skip) if visibility.include?(:private)
        result.concat inner_get_methods('Module', scope, visibility, deep, skip) if scope == :module
      end
      result = resolve_method_aliases(result, visibility)
      if namespace_pin && rooted_tag != rooted_type.name
        result = result.map { |method_pin| method_pin.resolve_generics(namespace_pin, rooted_type) }
      end
      cache.set_methods(rooted_tag, scope, visibility, deep, result)
      result
    end

    # Get an array of method pins for a complex type.
    #
    # The type's namespace and the context should be fully qualified. If the
    # context matches the namespace type or is a subclass of the type,
    # protected methods are included in the results. If protected methods are
    # included and internal is true, private methods are also included.
    #
    # @example
    #   api_map = Solargraph::ApiMap.new
    #   type = Solargraph::ComplexType.parse('String')
    #   api_map.get_complex_type_methods(type)
    #
    # @param complex_type [Solargraph::ComplexType] The complex type of the namespace
    # @param context [String] The context from which the type is referenced
    # @param internal [Boolean] True to include private methods
    # @return [Array<Solargraph::Pin::Base>]
    def get_complex_type_methods complex_type, context = '', internal = false
      # This method does not qualify the complex type's namespace because
      # it can cause conflicts between similar names, e.g., `Foo` vs.
      # `Other::Foo`. It still takes a context argument to determine whether
      # protected and private methods are visible.
      return [] if complex_type.undefined? || complex_type.void?
      result = Set.new
      complex_type.each do |type|
        if type.duck_type?
          result.add Pin::DuckMethod.new(name: type.to_s[1..], source: :api_map)
          result.merge get_methods('Object')
        else
          unless type.nil? || type.name == 'void'
            visibility = [:public]
            if type.namespace == context || super_and_sub?(type.namespace, context)
              visibility.push :protected
              visibility.push :private if internal
            end
            result.merge get_methods(type.tag, scope: type.scope, visibility: visibility)
          end
        end
      end
      result.to_a
    end

    # Get a stack of method pins for a method name in a potentially
    # parameterized namespace. The order of the pins corresponds to
    # the ancestry chain, with highest precedence first.
    #
    # @example
    #   api_map.get_method_stack('Subclass', 'method_name')
    #     #=> [ <Subclass#method_name pin>, <Superclass#method_name pin> ]
    #
    # @param rooted_tag [String] Parameterized namespace, fully qualified
    # @param name [String] Method name to look up
    # @param scope [Symbol] :instance or :class
    # @param visibility [Array<Symbol>] :public, :protected, and/or :private
    # @param preserve_generics [Boolean] True to preserve any
    #   unresolved generic parameters, false to erase them
    # @return [Array<Solargraph::Pin::Method>]
    def get_method_stack rooted_tag, name, scope: :instance, visibility: %i[private protected public],
                         preserve_generics: false
      rooted_type = ComplexType.parse(rooted_tag)
      fqns = rooted_type.namespace
      namespace_pin = store.get_path_pins(fqns).first
      methods = if namespace_pin.is_a?(Pin::Constant)
                  type = namespace_pin.typify(self)
                  type = namespace_pin.probe(self) unless type.defined?
                  if type.defined?
                    namespace_pin = store.get_path_pins(type.namespace).first
                    get_methods(type.namespace, scope: scope, visibility: visibility).select { |p| p.name == name }
                  else
                    []
                  end
                else
                  get_methods(rooted_tag, scope: scope, visibility: visibility).select { |p| p.name == name }
                end
      methods = erase_generics(namespace_pin, rooted_type, methods) unless preserve_generics
      methods
    end

    # Get an array of all suggestions that match the specified path.
    #
    # @deprecated Use #get_path_pins instead.
    #
    # @param path [String] The path to find
    # @return [Array<Solargraph::Pin::Base>]
    def get_path_suggestions path
      return [] if path.nil?
      resolve_method_aliases store.get_path_pins(path)
    end

    # Get an array of pins that match the specified path.
    #
    # @example
    #   api_map.get_pins_by_path('String#split')
    #
    # @param path [String]
    # @return [Array<Pin::Base>]
    def get_path_pins path
      get_path_suggestions(path)
    end

    # Get a list of documented paths that match the query.
    #
    # @example
    #   api_map.query('str') # Results will include `String` and `Struct`
    #
    # @param query [String] The text to match
    # @return [Array<String>]
    def search query
      pins.map(&:path)
          .compact
          .select { |path| path.downcase.include?(query.downcase) }
    end

    # @deprecated This method is likely superfluous. Calling #get_path_pins
    #   directly should be sufficient.
    #
    # @param path [String] The path to find
    # @return [Enumerable<Pin::Base>]
    def document path
      get_path_pins(path)
    end

    # Get an array of all symbols in the workspace that match the query.
    #
    # @param query [String]
    # @return [Array<Pin::Base>]
    def query_symbols query
      Pin::Search.new(
        source_map_hash.values.flat_map(&:document_symbols),
        query
      ).results
    end

    # @param location [Solargraph::Location]
    # @return [Array<Solargraph::Pin::Base>]
    def locate_pins location
      return [] if location.nil? || !source_map_hash.key?(location.filename)
      resolve_method_aliases source_map_hash[location.filename].locate_pins(location)
    end

    # @raise [FileNotFoundError] if the cursor's file is not in the ApiMap
    # @param cursor [Source::Cursor]
    # @return [SourceMap::Clip]
    def clip cursor
      raise FileNotFoundError, "ApiMap did not catalog #{cursor.filename}" unless source_map_hash.key?(cursor.filename)

      SourceMap::Clip.new(self, cursor)
    end

    # Get an array of document symbols from a file.
    #
    # @param filename [String]
    # @return [Array<Pin::Symbol>]
    def document_symbols filename
      return [] unless source_map_hash.key?(filename) # @todo Raise error?
      resolve_method_aliases source_map_hash[filename].document_symbols
    end

    # @return [Array<SourceMap>]
    def source_maps
      source_map_hash.values
    end

    # Get a source map by filename.
    #
    # @param filename [String]
    # @return [SourceMap]
    def source_map filename
      raise FileNotFoundError, "Source map for `#{filename}` not found" unless source_map_hash.key?(filename)
      source_map_hash[filename]
    end

    # True if the specified file was included in a bundle, i.e., it's either
    # included in a workspace or open in a library.
    #
    # @param filename [String]
    def bundled? filename
      source_map_hash.keys.include?(filename)
    end

    # Check if a class is a superclass of another class.
    #
    # @param sup [String] The superclass
    # @param sub [String] The subclass
    # @return [Boolean]
    def super_and_sub? sup, sub
      sup = ComplexType.try_parse(sup)
      sub = ComplexType.try_parse(sub)
      # @todo If two literals are different values of the same type, it would
      #   make more sense for super_and_sub? to return true, but there are a
      #   few callers that currently expect this to be false.
      # @sg-ignore flow-sensitive typing should be able to handle redefinition
      return false if sup.literal? && sub.literal? && sup.to_s != sub.to_s
      # @sg-ignore flow sensitive typing should be able to handle redefinition
      sup = sup.simplify_literals.to_s
      # @sg-ignore flow sensitive typing should be able to handle redefinition
      sub = sub.simplify_literals.to_s
      return true if sup == sub
      sc_fqns = sub
      while (sc = store.get_superclass(sc_fqns))
        # @sg-ignore flow sensitive typing needs to handle "if foo = bar"
        sc_new = store.constants.dereference(sc)
        # Cyclical inheritance is invalid
        return false if sc_new == sc_fqns
        sc_fqns = sc_new
        return true if sc_fqns == sup
      end
      false
    end

    # Check if the host class includes the specified module, ignoring
    # type parameters used.
    #
    # @param host_ns [String] The class namesapce (no type parameters)
    # @param module_ns [String] The module namespace (no type parameters)
    #
    # @return [Boolean]
    def type_include? host_ns, module_ns
      store.get_includes(host_ns).map { |inc_tag| inc_tag.type.name }.include?(module_ns)
    end

    # @param pins [Enumerable<Pin::Base>]
    # @param visibility [Enumerable<Symbol>]
    # @return [Array<Pin::Base>]
    def resolve_method_aliases pins, visibility = %i[public private protected]
      with_resolved_aliases = pins.map do |pin|
        next pin unless pin.is_a?(Pin::MethodAlias)
        resolved = resolve_method_alias(pin)
        # @sg-ignore Need to add nil check here
        next nil if resolved.respond_to?(:visibility) && !visibility.include?(resolved.visibility)
        resolved
      end.compact
      logger.debug do
        "ApiMap#resolve_method_aliases(pins=#{pins.map(&:name)}, visibility=#{visibility}) => #{with_resolved_aliases.map(&:name)}"
      end
      with_resolved_aliases
    end

    # @return [Workspace, nil]
    def workspace
      @workspace
    end

    # @param fq_reference_tag [String] A fully qualified whose method should be pulled in
    # @param namespace_pin [Pin::Base] Namespace pin for the rooted_type
    #   parameter - used to pull generics information
    # @param type [ComplexType] The type which is having its
    #   methods supplemented from fq_reference_tag
    # @param scope [Symbol] :class or :instance
    # @param visibility [Array<Symbol>] :public, :protected, and/or :private
    # @param deep [Boolean]
    # @param skip [Set<String>]
    # @param no_core [Boolean] Skip core classes if true
    # @return [Array<Pin::Base>]
    def inner_get_methods_from_reference fq_reference_tag, namespace_pin, type, scope, visibility, deep, skip, no_core
      logger.debug { "ApiMap#add_methods_from_reference(type=#{type}) starting" }

      # Ensure the types returned by the methods in the referenced
      # type are relative to the generic values passed in the
      # reference.  e.g., Foo<String> might include Enumerable<String>
      #
      # @todo perform the same translation in the other areas
      #  here after adding a spec and handling things correctly
      #  in ApiMap::Store and RbsMap::Conversions for each
      resolved_reference_type = ComplexType.parse(fq_reference_tag).force_rooted.resolve_generics(namespace_pin, type)
      # @todo Can inner_get_methods be cached?  Lots of lookups of base types going on.
      methods = inner_get_methods(resolved_reference_type.tag, scope, visibility, deep, skip, no_core)
      if namespace_pin && !resolved_reference_type.all_params.empty?
        reference_pin = store.get_path_pins(resolved_reference_type.name).select { |p| p.is_a?(Pin::Namespace) }.first
        # logger.debug { "ApiMap#add_methods_from_reference(type=#{type}) - resolving generics with #{reference_pin.generics}, #{resolved_reference_type.rooted_tags}" }
        methods = methods.map do |method_pin|
          method_pin.resolve_generics(reference_pin, resolved_reference_type)
        end
      end
      # logger.debug { "ApiMap#add_methods_from_reference(type=#{type}) - resolved_reference_type: #{resolved_reference_type} for type=#{type}: #{methods.map(&:name)}" }
      methods
    end

    # Mixins that +self.included+ hooks of the modules included in fqns apply
    # to it, e.g. +base.extend ClassMethods+
    #
    # @param fqns [String]
    # @param keywords [Array<::Symbol>] which of :include, :prepend and :extend
    # @return [Array<String>]
    def included_hook_mixins fqns, keywords
      store.get_includes(fqns).flat_map do |ref|
        included = dereference(ref)
        next [] if included.nil?
        store.get_included_mixins(ComplexType.parse(included).namespace)
             .select { |mixin| keywords.include?(mixin.keyword) }
             .filter_map { |mixin| dereference(mixin) }
      end
    end

    # @param fq_sub_tag [String]
    # @return [String, nil]
    def qualify_superclass fq_sub_tag
      store.qualify_superclass fq_sub_tag
    end

    private

    # @param pin [Pin::GlobalVariable]
    # @return [Integer] 0 for core, 1 for non-core RBS and gem source,
    #   2 for the workspace
    def declaration_rank pin
      return 0 if core_global_variable_pins.any? { |core_pin| core_pin.equal?(pin) }
      filename = pin.location&.filename
      return 1 if filename.nil? || !bundled?(filename)
      2
    end

    # @return [Array<Pin::GlobalVariable>]
    def core_global_variable_pins
      @core_global_variable_pins ||= core_pins.grep(Pin::GlobalVariable)
    end

    # @param candidates [Array<Pin::BaseVariable>]
    # @param name [String]
    # @param closure [Pin::Closure]
    # @param location [Location]
    # @return [Array<Pin::BaseVariable>]
    def visible_vars candidates, name, closure, location
      candidates.select do |pin|
        # visible_at? excludes the starting position, but we want to
        # include it for this purpose
        pin.name == name && (pin.visible_at?(closure, location) || pin.starts_at?(location))
      end
    end

    # A hash of source maps with filename keys.
    #
    # @return [Hash{String => SourceMap}]
    attr_reader :source_map_hash

    # @param rooted_tag [String] A fully qualified namespace, with
    #   generic parameter values if applicable
    # @param scope [Symbol] :class or :instance
    # @param visibility [Array<Symbol>] :public, :protected, and/or :private
    # @param deep [Boolean]
    # @param skip [Set<String>]
    # @param no_core [Boolean] Skip core classes if true
    # @return [Array<Pin::Base>]
    def inner_get_methods rooted_tag, scope, visibility, deep, skip, no_core = false
      rooted_type = ComplexType.parse(rooted_tag).force_rooted
      fqns = rooted_type.namespace
      rooted_type.all_params
      namespace_pin = store.get_path_pins(fqns).select { |p| p.is_a?(Pin::Namespace) }.first
      return [] if no_core && fqns =~ /^(Object|BasicObject|Class|Module)$/
      reqstr = "#{fqns}|#{scope}|#{visibility.sort}|#{deep}"
      return [] if skip.include?(reqstr)
      skip.add reqstr
      result = []
      environ = Convention.for_object(self, rooted_tag, scope, visibility, deep, skip, no_core)
      # ensure we start out with any immediate methods in this
      # namespace so we roughly match the same ordering of get_methods
      # and obey the 'deep' instruction
      direct_convention_methods, convention_methods_by_reference = environ.pins.partition do |p|
        p.namespace == rooted_tag
      end
      result.concat direct_convention_methods

      if deep && scope == :instance
        store.get_prepends(fqns).reverse.each do |im|
          fqim = store.constants.dereference(im)
          result.concat inner_get_methods(fqim, scope, visibility, deep, skip, true) unless fqim.nil?
        end
      end
      # Store#get_methods doesn't know about full tags, just
      # namespaces; resolving the generics in the method pins is this
      # class' responsibility
      methods = store.get_methods(fqns, scope: scope, visibility: visibility).sort { |a, b| a.name <=> b.name }
      logger.debug do
        "ApiMap#inner_get_methods(rooted_tag=#{rooted_tag.inspect}, scope=#{scope.inspect}, visibility=#{visibility.inspect}, deep=#{deep.inspect}, skip=#{skip.inspect}, fqns=#{fqns}) - added from store: #{methods}"
      end
      result.concat methods
      if deep
        result.concat convention_methods_by_reference

        if scope == :instance
          store.get_includes(fqns).reverse.each do |ref|
            in_tag = dereference(ref)
            # @sg-ignore Need to add nil check here
            result.concat inner_get_methods_from_reference(in_tag, namespace_pin, rooted_type, scope, visibility, deep,
                                                           skip, true)
          end
          included_hook_mixins(fqns, %i[include prepend]).each do |mixin|
            result.concat inner_get_methods(mixin, scope, visibility, deep, skip, true)
          end
          rooted_sc_tag = qualify_superclass(rooted_tag)
          unless rooted_sc_tag.nil?
            result.concat inner_get_methods_from_reference(rooted_sc_tag, namespace_pin, rooted_type, scope,
                                                           visibility, true, skip, no_core)
          end
        else
          logger.debug do
            "ApiMap#inner_get_methods(#{fqns}, #{scope}, #{visibility}, #{deep}, #{skip}) - looking for get_extends() from #{fqns}"
          end
          store.get_extends(fqns).reverse.each do |em|
            fqem = dereference(em)
            result.concat inner_get_methods(fqem, :instance, visibility, deep, skip, true) unless fqem.nil?
          end
          included_hook_mixins(fqns, [:extend]).each do |mixin|
            result.concat inner_get_methods(mixin, :instance, visibility, deep, skip, true)
          end
          rooted_sc_tag = qualify_superclass(rooted_tag)
          unless rooted_sc_tag.nil?
            result.concat inner_get_methods_from_reference(rooted_sc_tag, namespace_pin, rooted_type, scope,
                                                           visibility, true, skip, true)
          end
          unless no_core || fqns.empty?
            type = get_namespace_type(fqns)
            result.concat inner_get_methods('Class', :instance, visibility, deep, skip, no_core) if type == :class
            result.concat inner_get_methods('Module', :instance, visibility, deep, skip, no_core)
          end
        end
      end
      result
    end

    # @return [Hash]
    def path_macros
      @path_macros ||= {}
    end

    # Get the namespace's type (Class or Module).
    #
    # @param fqns [String] A fully qualified namespace
    # @return [Symbol, nil] :class, :module, or nil
    def get_namespace_type fqns
      return nil if fqns.nil?
      # @type [Pin::Namespace, nil]
      pin = store.get_path_pins(fqns).select { |p| p.is_a?(Pin::Namespace) }.first
      return nil if pin.nil?
      pin.type
    end

    # Sort an array of pins to put nil or undefined variables last.
    #
    # @param pins [Enumerable<Pin::BaseVariable>]
    # @return [Enumerable<Pin::BaseVariable>]
    def prefer_non_nil_variables pins
      result = []
      nil_pins = []
      pins.each do |pin|
        if pin.variable? && pin.nil_assignment?
          nil_pins.push pin
        else
          result.push pin
        end
      end
      result + nil_pins
    end

    include Logging

    # @param alias_pin [Pin::MethodAlias]
    # @return [Pin::Method, nil]
    def resolve_method_alias alias_pin
      ancestors = store.get_ancestors(alias_pin.full_context.reduce_class_type.tag)
      # @type [Pin::Method, nil]
      original = nil

      # Search each ancestor for the original method
      ancestors.each do |ancestor_fqns|
        next if ancestor_fqns.nil?
        ancestor_method_path = if alias_pin.original == 'new' && alias_pin.scope == :class
                                 "#{ancestor_fqns}#initialize"
                               else
                                 "#{ancestor_fqns}#{alias_pin.scope == :instance ? '#' : '.'}#{alias_pin.original}"
                               end

        # Search for the original method in the ancestor
        original = store.get_path_pins(ancestor_method_path).find do |candidate_pin|
          next if candidate_pin == alias_pin

          if candidate_pin.is_a?(Pin::MethodAlias)
            # recursively resolve method aliases
            resolved = resolve_method_alias(candidate_pin)
            break resolved if resolved
          end

          candidate_pin.is_a?(Pin::Method)
        end

        break if original
      end
      if original.nil?
        # :nocov:
        Solargraph.assert_or_log(:alias_target_missing) do
          "Rejecting alias - target is missing while looking for #{alias_pin.full_context.tag} #{alias_pin.original} in #{alias_pin.scope} scope = #{alias_pin.inspect}"
        end
        return nil
        # :nocov:
      end

      # @sg-ignore ignore `received nil` for original
      create_resolved_alias_pin(alias_pin, original)
    end

    # Fast path for creating resolved alias pins without individual method stack lookups
    # @param alias_pin [Pin::MethodAlias] The alias pin to resolve
    # @param original [Pin::Method] The original method pin that was already found
    # @return [Pin::Method] The resolved method pin
    def create_resolved_alias_pin alias_pin, original
      # Build the resolved method pin directly (same logic as resolve_method_alias but without lookup)
      args = {
        location: alias_pin.location,
        type_location: original.type_location,
        closure: alias_pin.closure,
        name: alias_pin.name,
        comments: original.comments,
        scope: original.scope,
        visibility: original.visibility,
        signatures: original.signatures.map(&:clone).freeze,
        attribute: original.attribute?,
        generics: original.generics.clone,
        return_type: original.return_type,
        source: :resolve_method_alias
      }
      resolved_pin = Pin::Method.new(**args)

      # Clone signatures and parameters
      resolved_pin.signatures.each do |sig|
        sig.parameters = sig.parameters.map(&:clone).freeze
        sig.source = :resolve_method_alias
        sig.parameters.each do |param|
          param.closure = resolved_pin
          param.source = :resolve_method_alias
          param.reset_generated!
        end
        sig.closure = resolved_pin
        sig.reset_generated!
      end

      resolved_pin
    end

    # @param namespace_pin [Pin::Namespace]
    # @param rooted_type [ComplexType]
    # @param pins [Enumerable<Pin::Base>]
    # @return [Array<Pin::Base>]
    def erase_generics namespace_pin, rooted_type, pins
      return pins unless should_erase_generics_when_done?(namespace_pin, rooted_type)

      logger.debug("Erasing generics on namespace_pin=#{namespace_pin} / rooted_type=#{rooted_type}")
      pins.map do |method_pin|
        method_pin.erase_generics(namespace_pin.generics)
      end
    end

    # @param namespace_pin [Pin::Namespace]
    # @param rooted_type [ComplexType]
    def should_erase_generics_when_done? namespace_pin, rooted_type
      has_generics?(namespace_pin) && !can_resolve_generics?(namespace_pin, rooted_type)
    end

    # @param namespace_pin [Pin::Namespace, Pin::Constant]
    def has_generics? namespace_pin
      namespace_pin.is_a?(Pin::Namespace) && !namespace_pin.generics.empty?
    end

    # @param namespace_pin [Pin::Namespace]
    # @param rooted_type [ComplexType]
    def can_resolve_generics? namespace_pin, rooted_type
      has_generics?(namespace_pin) && !rooted_type.all_params.empty?
    end

    def addon
      @addon ||= Plugin::Addon.new
    end

    def addon
      @addon ||= Plugin::Addon.new
    end

    protected

    # @return [Solargraph::ApiMap::Cache]
    attr_reader :cache

    # @return [ApiMap::Store]
    def store
      @store ||= Store.new
    end

    # @todo need to model type def statement in chains as a symbol so
    #   that this overload of 'protected' will typecheck @sg-ignore
    # @sg-ignore
    def equality_fields
      # External is compared by identity and generation instead of by its pins:
      # Chain#infer hashes the ApiMap on every inference, and Array#hash would
      # walk every gem pin on each of those calls.
      [@source_map_hash, conventions_environ, @external, @external&.generation,
       @unresolved_requires, @loose_unions]
    end
  end
end
