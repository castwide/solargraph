# frozen_string_literal: true

module Solargraph
  module Collection
    # Cacheable gem pins.
    #
    class Gem < Base
      PIN_FILTER = [
        Pin::Reference, Pin::ClassVariable, Pin::Constant,
        Pin::DelegatedMethod, Pin::GlobalVariable, Pin::InstanceVariable,
        Pin::Method, Pin::Namespace, Pin::Signature, Pin::Singleton
      ].freeze

      include Logging

      attr_reader :metagem, :plugins

      @@path_source_cache = {}

      # @param metagem [Metagem]
      # @param plugins [Array<String>]
      def initialize metagem, plugins = []
        super()
        @metagem = metagem
        @plugins = plugins
      end

      def cache_file
        File.join CacheDir.gem_dir, *plugin_directories, "#{metagem.cache_name}.ser"
      end

      # @sg-ignore https://github.com/castwide/solargraph/pull/1364
      def load
        return super if metagem.cacheable? && plugins_cacheable?
        @@path_source_cache[metagem.full_path] ||= pins
      end

      def pins
        @pins ||= without_yard
      end

      def cacheable?
        plugins_cacheable? && metagem.cacheable?
      end

      # @param metagem [Metagem]
      # @param plugins [Array<String>]
      def self.cached? metagem, plugins = []
        coll = new(metagem, plugins)
        coll.cacheable? && File.exist?(coll.cache_file)
      end

      private

      # @return [Array<Metagem>]
      def plugin_metagems
        @plugin_metagems ||= plugins.map do |plugin|
          gem = ::Gem::Specification.find_by_name(plugin)
          Metagem.from_specification(gem)
        rescue ::Gem::MissingSpecError => _e
          Solargraph.logger.warn "Failed to load plugin #{plugin}"
          nil
        end.compact
      end

      # @return [Array<String>]
      def plugin_directories
        plugin_metagems.select(&:cacheable?).map(&:cache_name)
      end

      def plugins_cacheable?
        plugin_metagems.all?(&:cacheable?)
      end

      # @return [Array<Pin::Base>]
      def with_yard
        code_objects = Yardoc.load!(metagem)
        yard_pins = YardMap::Mapper.new(code_objects, metagem).map
        rbs_pins = RbsMap::Gem.pins(metagem)
        RbsMap::Helpers.combine(yard_pins, rbs_pins)
      end

      # @return [Array<Pin::Base>]
      def without_yard
        files = metagem.require_paths.flat_map { |path| Dir.glob(File.join(metagem.full_path, path, '**', '*.rb')) }
        source_maps = files.map { |file| Solargraph::SourceMap.load(file) }

        # Generating an ApiMap is necessary for processing macros
        bench = Bench.new(source_maps: source_maps)
        api_map = ApiMap.new.catalog(bench)
        source_pins = api_map.pins - Collection::Core.pinset.pins - api_map.external.pins

        rbs_pins = RbsMap::Gem.pins(metagem)
        RbsMap::Helpers.combine(source_pins, rbs_pins)
                       .select { |pin| PIN_FILTER.any? { |klass| pin.is_a?(klass) } }
      end
    end
  end
end
