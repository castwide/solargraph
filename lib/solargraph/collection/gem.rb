# frozen_string_literal: true

module Solargraph
  module Collection
    # Cacheable gem pins.
    #
    class Gem < Base
      include Logging

      attr_reader :metagem, :plugins

      @@path_source_cache = {}

      # @param metagem [Metagem]
      # @param plugins [Array<String>]
      # @param repo [Repo, nil] the gems that resolve the metagem's dependencies
      def initialize metagem, plugins = [], repo: nil
        super()
        @metagem = metagem
        @plugins = plugins
        @repo = repo
      end

      def cache_file
        File.join CacheDir.gem_dir, *plugin_directories, "#{metagem.cache_name}.ser"
      end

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

      def self.cached? metagem, plugins = []
        coll = new(metagem, plugins)
        coll.cacheable? && File.exist?(coll.cache_file)
      end

      private

      def plugin_metagems
        @plugin_metagems ||= plugins.map do |plugin|
          gem = ::Gem::Specification.find_by_name(plugin)
          Metagem.from_specification(gem)
        rescue ::Gem::MissingSpecError => _e
          Solargraph.logger.warn "Failed to load plugin #{plugin}"
          nil
        end.compact
      end

      def plugin_directories
        plugin_metagems.select(&:cacheable?).map(&:cache_name)
      end

      def plugins_cacheable?
        plugin_metagems.all?(&:cacheable?)
      end

      def with_yard
        code_objects = Yardoc.load!(metagem)
        yard_pins = YardMap::Mapper.new(code_objects, metagem).map
        rbs_pins = RbsMap::Gem.pins(metagem)
        RbsMap::Helpers.combine(yard_pins, rbs_pins)
      end

      def without_yard
        files = metagem.require_paths.flat_map { |path| Dir.glob(File.join(metagem.full_path, path, '**', '*.rb')) }
        source_maps = files.map { |file| Solargraph::SourceMap.load(file) }

        # Generating an ApiMap is necessary for processing macros
        bench = Bench.new(source_maps: source_maps, workspace: Workspace.new(metagem: metagem, repo: @repo))
        api_map = ApiMap.new.catalog(bench)
        source_pins = api_map.pins - ApiMap.core_pins - api_map.external.pins

        rbs_pins = RbsMap::Gem.pins(metagem)
        RbsMap::Helpers.combine(source_pins, rbs_pins)
      end
    end
  end
end
