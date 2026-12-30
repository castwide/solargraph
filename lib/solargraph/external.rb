# frozen_string_literal: true

require 'set'

module Solargraph
  # @todo This class might need a way to track changes to the repo, e.g.,
  #   bundle or dependency updates
  #
  class External
    # @return [String, nil]
    attr_reader :directory

    # @return [Array<String>]
    attr_reader :requires

    attr_reader :extra_gem_names

    # @param directory [String, nil]
    # @param requires [Array<String>]
    # @param extra_gem_names [Array<String>]
    def initialize directory, requires, extra_gem_names = []
      @repo = Repo.new(directory)
      @plugins = if directory
                   Workspace::Config.new(directory).plugins
                 else
                   []
                 end
      @directory = directory
      @requires = requires
      @extra_gem_names = extra_gem_names
      update!
    end

    # @return [Array<String>]
    def configured_gem_names
      loaded_gems.map(&:name) + unloaded_gems.map(&:name) + extra_gem_names
    end

    # @return [Array<String>]
    def unresolved_requires
      @unresolved_requires ||= []
    end

    # @return [Array<String>]
    def unresolved_dependencies
      @unresolved_dependencies ||= []
    end

    # @return [Set<Metagem>]
    def loaded_gems
      @loaded_gems ||= Set.new
    end

    # @return [Set<Metagem>]
    def unloaded_gems
      @unloaded_gems ||= Set.new
    end

    # @return [Array<String>]
    def unfound_gem_names
      @unfound_gem_names ||= []
    end

    # @return [Set<String>]
    def loaded_stdlibs
      @loaded_stdlibs ||= Set.new
    end

    # @return [Array<Pin::Base>]
    def pins
      @pins ||= []
    end

    # @return [Integer] incremented whenever the external pin set is rebuilt
    def generation
      @generation ||= 0
    end

    # @param new_requires [Array<String>]
    # @param new_gem_names [Array<String>]
    # @return [Boolean]
    def update new_requires, new_gem_names = []
      return false if requires == new_requires && new_gem_names == extra_gem_names && !cache_changed?

      requires.replace new_requires
      extra_gem_names.replace new_gem_names
      update!
      true
    end

    private

    # @return [void]
    def update!
      @generation = generation + 1
      clear_all
      load_requires
      load_gem_names
      # load_rbs_collection
    end

    def cache_changed?
      unloaded_gems.any? { |gem| Collection::Gem.cached?(gem, @plugins) }
    end

    # @return [void]
    def load_requires
      bundler_require = false

      requires.uniq.each do |path|
        if path == 'bundler/require'
          bundler_require = true
        end
        if RbsMap::Stdlib.has?(path)
          pins.concat Collection::Stdlib.load(path) if loaded_stdlibs.add?(path)
        else
          metagem = @repo.find_by_path(path)
          next unresolved_requires.push(path) unless metagem
          process_gem metagem
        end
      end

      return unless bundler_require

      @repo.find_by_group(:default).each { |metagem| process_gem metagem }
    end

    # @return [void]
    def load_gem_names
      extra_gem_names.uniq.each do |gem|
        metagem = @repo.find_by_name(gem)
        next unfound_gem_names.push(gem) unless metagem
        process_gem metagem
      end
    end

    # @return [RbsCollection]
    def rbs_collection
      @rbs_collection ||= RbsCollection.new(rbs_collection_lockfile)
    end

    # @return [String, nil]
    def rbs_collection_lockfile
      # @sg-ignore https://github.com/castwide/solargraph/pull/1258
      return if directory.nil? || directory.empty? || directory == '*'
      lockfile = File.join(directory, 'rbs_collection.lock.yaml')
      lockfile if File.file?(lockfile)
    end

    # @return [void]
    def clear_all
      pins.clear
      unresolved_requires.clear
      unresolved_dependencies.clear
      loaded_gems.clear
      unloaded_gems.clear
      loaded_stdlibs.clear
      unfound_gem_names.clear
    end

    # @param metagem [Metagem]
    # @return [void]
    def process_gem metagem
      return if loaded_gems.include?(metagem) || unloaded_gems.include?(metagem)

      if metagem.cacheable? && !Collection::Gem.cached?(metagem, @plugins)
        unloaded_gems.add metagem
      else
        loaded_gems.add metagem
        base_pins = Collection::Gem.load(metagem, @plugins)
        rbsc_pins = rbs_collection.load(metagem)
        if rbsc_pins.empty? && RbsMap::Stdlib.has?(metagem.name)
          pins.concat stdlib_combined_pins(metagem, base_pins)
        elsif rbsc_pins.empty?
          pins.concat base_pins
        else
          pins.concat RbsMap::Helpers.combine(base_pins, rbsc_pins)
        end
        # Gems might not declare stdlib dependencies as gem dependencies
        # (e.g., `activesupport` requires `date`)
        base_pins.select { |pin| pin.is_a?(Pin::Reference::Require) && RbsMap::Stdlib.has?(pin.name) }
                 .each do |pin|
                   pins.concat Collection::Stdlib.load(pin.name) if loaded_stdlibs.add?(pin.name)
                 end
      end
      load_dependencies metagem
    end

    # A default gem (e.g., benchmark) is typed by stdlib RBS rather than by
    # its own sig/ or the RBS collection, so combine its source pins with
    # those signatures. Leave out the stdlib-only pins if a require already
    # loaded them.
    #
    # @param metagem [Metagem]
    # @param base_pins [Array<Pin::Base>]
    # @return [Array<Pin::Base>]
    def stdlib_combined_pins metagem, base_pins
      stdlib_pins = Collection::Stdlib.load(metagem.name)
      combined = RbsMap::Helpers.combine(base_pins, stdlib_pins)
      return combined if loaded_stdlibs.add?(metagem.name)

      # combine returns the base pins, combined, ahead of the stdlib-only ones
      combined.first(base_pins.length)
    end

    # @param parent [Metagem]
    # @return [void]
    def load_dependencies parent
      parent.dependencies.each do |name|
        next if loaded_gems.map(&:name).include?(name) || unloaded_gems.map(&:name).include?(name)
        metagem = @repo.find_by_name(name)
        next unresolved_dependencies.push(name) unless metagem
        process_gem metagem
      end
    end
  end
end
