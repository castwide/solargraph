# frozen_string_literal: true

require 'benchmark'
require 'thor'
require 'yard'
require 'yaml'
require 'pathname'
require 'sord'
require 'tmpdir'

module Solargraph
  class Shell < Thor
    include Solargraph::ServerMethods
    include ApiMap::SourceToYard

    # Tell Thor to ensure the process exits with status 1 if any error happens.
    def self.exit_on_failure?
      true
    end

    map %w[--version -v] => :version

    desc '--version, -v', 'Print the version'
    # @return [void]
    def version
      puts Solargraph::VERSION
    end

    desc 'socket', 'Run a Solargraph socket server'
    option :host, type: :string, aliases: :h, desc: 'The server host', default: '127.0.0.1'
    option :port, type: :numeric, aliases: :p, desc: 'The server port', default: 7658
    # @return [void]
    def socket
      require 'backport'
      port = options[:port]
      port = available_port if port.zero?
      Backport.run do
        Signal.trap('INT') do
          Backport.stop
        end
        Signal.trap('TERM') do
          Backport.stop
        end
        # @sg-ignore Wrong argument type for Backport.prepare_tcp_server: adapter expected Backport::Adapter, received Module<Solargraph::LanguageServer::Transport::Adapter>
        Backport.prepare_tcp_server host: options[:host], port: port, adapter: Solargraph::LanguageServer::Transport::Adapter
        $stderr.puts "Solargraph is listening PORT=#{port} PID=#{Process.pid}"
      end
    end

    desc 'stdio', 'Run a Solargraph stdio server'
    # @return [void]
    def stdio
      require 'backport'
      Backport.run do
        Signal.trap('INT') do
          Backport.stop
        end
        Signal.trap('TERM') do
          Backport.stop
        end
        # @sg-ignore Wrong argument type for Backport.prepare_stdio_server: adapter expected Backport::Adapter, received Module<Solargraph::LanguageServer::Transport::Adapter>
        Backport.prepare_stdio_server adapter: Solargraph::LanguageServer::Transport::Adapter
        $stderr.puts "Solargraph is listening on stdio PID=#{Process.pid}"
      end
    end

    desc 'config [DIRECTORY]', 'Create or overwrite a default configuration file'
    option :extensions, type: :boolean, aliases: :e, desc: 'Add installed extensions', default: true
    # @param directory [String]
    # @return [void]
    def config directory = '.'
      matches = []
      if options[:extensions]
        Gem::Specification.each do |g|
          if g.name.match(/^solargraph-[A-Za-z0-9_-]*?-ext/)
            require g.name
            matches.push g.name
          end
        end
      end
      conf = Solargraph::Workspace::Config.new.raw_data
      unless matches.empty?
        matches.each do |m|
          conf['extensions'].push m
        end
      end
      # @param file [File]
      File.open(File.join(directory, '.solargraph.yml'), 'w') do |file|
        file.puts conf.to_yaml
      end
      $stdout.puts 'Configuration file initialized.'
    end

    desc 'clear', 'Delete all cached documentation'
    long_desc %(
      This command will delete all core and gem documentation from the cache.
    )
    # @return [void]
    def clear
      puts 'Deleting all cached documentation (gems, core and stdlib)'
      Solargraph::CacheDir.clear
    end
    map 'clear-cache' => :clear
    map 'clear-cores' => :clear

    desc 'uncache GEM [...GEM]', 'Delete specific cached gem documentation'
    long_desc %(
      Specify one or more gem names to clear. 'core' or 'stdlib' may
      also be specified to clear cached system documentation.
      Documentation will be regenerated as needed.
    )
    option :directory, type: :string, desc: 'Workspace directory', default: Dir.pwd
    # @param gems [Array<String>]
    # @return [void]
    def uncache *gems
      raise ArgumentError, 'No gems specified.' if gems.empty?
      repo = Solargraph::Repo.new(options[:directory])
      plugins = if options[:directory]
                  Solargraph::Workspace::Config.new(options[:directory]).plugins
                else
                  []
                end
      gems.each do |gem|
        if gem == 'core'
          Solargraph::Collection::Core.uncache
        elsif gem == 'stdlib'
          FileUtils.rm_rf CacheDir.stdlib_dir
        else
          metagem = repo.find_by_name(gem)
          Solargraph::Collection::Gem.uncache(metagem, plugins) if metagem
        end
      end
    end

    desc 'cache GEM_NAME [...GEM_NAME] [core]', 'Cache documentation for
         installed libraries'
    long_desc %( This command will cache the
    generated type documentation for the specified libraries.  While
    Solargraph will generate this on the fly when needed, it takes
    time.  This command will generate it in advance, which can be
    useful for CI scenarios.

        With no arguments, it will cache all libraries in the current
        workspace.  If a gem or standard library name is specified, it
        will cache that library's type documentation.

        An equals sign after a gem will allow a specific gem version
        to be cached.

        The 'core' argument can be used to cache the type
        documentation for the core Ruby libraries.

        If the library is already cached, it will be rebuilt if the
        --rebuild option is set.

        Cached documentation is stored in #{CacheDir.base_dir}, which
        can be stored between CI runs.
    )
    option :directory, type: :string, desc: 'Workspace directory', default: Dir.pwd
    option :rebuild, type: :boolean, desc: 'Rebuild existing documentation', default: false
    # @param gem_names [Array<String>]
    # @return [void]
    # @param [Array<Object>] gem_names
    def cache *gem_names
      repo = Solargraph::Repo.new(options[:directory])
      plugins = require_directory_plugins
      metagems = if gem_names.empty?
                   if repo.bundled?
                     repo.bundled.select(&:cacheable?)
                   else
                     Gem::Specification.all_names
                                       .map { |name| Gem::Specification.find_by_full_name(name) }
                                       .map { |gemspec| Metagem.from_specification(gemspec) }
                   end
                 else
                   gem_names.each_with_object([]) do |name, result|
                     if name == 'core'
                       Collection::Core.uncache if options[:rebuild]
                       puts 'Caching core'
                       Collection::Core.load
                     else
                       # @todo Quick and dirty hack for solargraph-rspec require bug
                       #   (see https://github.com/lekemula/solargraph-rspec/pull/38)
                       #   TL;DR: `repo.find_by_path` should not be necessary
                       found = repo.find_by_name(name) || repo.find_by_path(name)
                       if found
                         result.push found
                       else
                         # @sg-ignore https://github.com/castwide/solargraph/pull/1439
                         $stderr.puts "Gem '#{name}' not found"
                       end
                     end
                   rescue Gem::MissingSpecError
                     # @sg-ignore https://github.com/castwide/solargraph/pull/1439
                     $stderr.puts "Gem '#{name}' not found"
                   rescue Gem::Requirement::BadRequirementError => e
                     # @sg-ignore https://github.com/castwide/solargraph/pull/1439
                     $stderr.puts "Gem '#{name}' failed while loading"
                     # @sg-ignore https://github.com/castwide/solargraph/pull/1439
                     $stderr.puts e.message
                   end
                 end
      metagems.each do |metagem|
        Collection::Gem.uncache(metagem, plugins) if options[:rebuild]
        puts "Caching #{metagem.name} #{metagem.version} (#{metagem.cache_name})"
        Collection::Gem.load(metagem, plugins)
      end
      puts "Documentation cached for #{metagems.count} gems."
    end
    map 'gems' => :cache

    desc 'bundle', 'Cache all bundled gems'
    option :directory, type: :string, desc: 'Workspace directory', default: Dir.pwd
    def bundle
      repo = Solargraph::Repo.new(options[:directory])
      raise "Bundle not found in #{options[:directory]}" unless repo.bundled?

      plugins = require_directory_plugins
      repo.bundled.each do |metagem|
        next if Collection::Gem.cached?(metagem, plugins) || !Collection::Gem.new(metagem, plugins).cacheable?

        puts "Caching #{metagem.name} #{metagem.version}"
        Collection::Gem.load(metagem, plugins)
      end
    end

    desc 'reporters', 'Get a list of diagnostics reporters'
    # @return [void]
    def reporters
      puts Solargraph::Diagnostics.reporters
    end

    desc 'typecheck [FILE(s)]', 'Run the type checker'
    long_desc %(
      Perform type checking on one or more files in a workspace. Check the
      entire workspace if no files are specified.

      Type checking levels are normal, typed, strict, and strong.
    )
    option :level, type: :string, aliases: %i[mode m l], desc: 'Type checking level', default: 'normal'
    option :directory, type: :string, aliases: :d, desc: 'The workspace directory', default: '.'
    # @return [void]
    def typecheck *files
      directory = File.realpath(options[:directory])
      workspace = Solargraph::Workspace.new(directory)
      level = options[:level].to_sym
      rules = workspace.rules(level)
      api_map =
        Solargraph::ApiMap.load_with_cache(directory, $stdout,
                                           loose_unions:
                                             !rules.require_all_unique_types_support_call?)
      probcount = 0
      if files.empty?
        files = api_map.source_maps.map(&:filename)
      else
        files.map! { |file| File.realpath(file) }
      end
      filecount = 0
      time = Benchmark.measure do
        files.each do |file|
          checker = TypeChecker.new(file, api_map: api_map, rules: rules, level: options[:level].to_sym,
                                          workspace: workspace)
          problems = checker.problems
          next if problems.empty?
          problems.sort! { |a, b| a.location.range.start.line <=> b.location.range.start.line }
          puts problems.map { |prob|
            "#{prob.location.filename}:#{prob.location.range.start.line + 1}: #{prob.message}"
          }.join("\n")
          filecount += 1
          probcount += problems.length
        end
      end
      puts "Typecheck finished in #{time.real} seconds."
      puts "#{probcount} problem#{if probcount != 1
                                    's'
                                  end} found#{if files.length != 1
                                                                  " in #{filecount} of #{files.length} files"
                                                                end}."
      # "
      exit 1 if probcount.positive?
    end

    desc 'scan', 'Test the workspace for problems'
    long_desc %(
      A scan loads the entire workspace to make sure that the ASTs and
      maps do not raise errors during analysis. It does not perform any type
      checking or validation; it only confirms that the analysis itself is
      error-free.
    )
    option :directory, type: :string, aliases: :d, desc: 'The workspace directory', default: '.'
    option :verbose, type: :boolean, aliases: :v, desc: 'Verbose output', default: false
    # @return [void]
    def scan
      directory = File.realpath(options[:directory])
      # @type [Solargraph::ApiMap, nil]
      api_map = nil
      time = Benchmark.measure do
        api_map = Solargraph::ApiMap.load_with_cache(directory, $stdout)
        # @sg-ignore flow sensitive typing should be able to handle redefinition
        api_map.pins.each do |pin|
          puts pin_description(pin) if options[:verbose]
          pin.typify api_map
          pin.probe api_map
        rescue StandardError => e
          # @todo to add nil check here
          # @todo should warn on nil dereference below
          $stderr.puts "Error testing #{pin_description(pin)} #{if pin.location
                                                          "at #{pin.location.filename}:#{pin.location.range.start.line + 1}"
                                                        end}"
          $stderr.puts "[#{e.class}]: #{e.message}"
          # @todo Need to add nil check here
          # @todo flow sensitive typing should be able to handle redefinition
          $stderr.puts e.backtrace.join("\n")
          exit 1
        end
      end
      # @sg-ignore Need to add nil check here
      puts "Scanned #{directory} (#{api_map.pins.length} pins) in #{time.real} seconds."
    end

    desc 'list', 'List the files in the workspace and the total count'
    option :count, type: :boolean, aliases: :c, desc: 'Display the file count only', default: false
    option :directory, type: :string, aliases: :d, desc: 'The directory to read', default: '.'
    # @return [void]
    def list
      workspace = Solargraph::Workspace.new(options[:directory])
      puts workspace.filenames unless options[:count]
      puts "#{workspace.filenames.length} files total."
    end

    desc 'pin [PATH]', 'Describe a pin'
    option :rbs, type: :boolean, desc: 'Output the pin as RBS', default: false
    option :typify, type: :boolean, desc: 'Output the calculated return type of the pin from annotations',
                    default: false
    option :references, type: :boolean, desc: 'Show references', default: false
    option :probe, type: :boolean, desc: 'Output the calculated return type of the pin from annotations and inference',
                   default: false
    option :stack, type: :boolean, desc: 'Show entire stack of a method pin by including definitions in superclasses',
                   default: false
    option :resolve, type: :boolean, default: true,
                     desc: 'Follow Ruby method lookup when the path names no pin of its own, describing the ' \
                           'definition a call would reach; --no-resolve describes only the exact path'
    # @param path [String] The path to the method pin, e.g. 'Class#method' or 'Class.method'
    # @return [void]
    def pin path
      api_map = Solargraph::ApiMap.load_with_cache('.', $stderr)
      pins = if options[:stack] && path.match?(/[#.]/)
               method_stack_for_path(api_map, path)
             else
               api_map.get_path_pins path
             end
      # @type [Hash{Symbol => Pin::Base}]
      references = {}
      pin = pins.first
      if pin.nil?
        # --stack already walks the ancestry, so resolution applies only to
        # the single-pin default.
        resolved = options[:stack] || !options[:resolve] ? nil : method_stack_for_path(api_map, path).first
        if resolved.nil?
          # $stderr.puts instead of Kernel#warn: bin/solargraph disables Ruby
          # warnings ($VERBOSE = nil), which also silences Kernel#warn, so
          # warn-based CLI messages never reach the user.
          # @sg-ignore https://github.com/castwide/solargraph/pull/1439
          $stderr.puts "Pin not found for path '#{path}'"
          exit 1
        else
          pins = [resolved]
          pin = resolved
        end
      end
      case pin
      when Pin::Namespace
        if options[:references]
          # @sg-ignore Need to add nil check here
          superclass_tag = api_map.qualify_superclass(pin.return_type.tag)
          superclass_pin = api_map.get_path_pins(superclass_tag).first if superclass_tag
          references[:superclass] = superclass_pin if superclass_pin
        end
      end

      pins.each do |pin|
        if options[:typify] || options[:probe]
          type = ComplexType::UNDEFINED
          type = pin.typify(api_map) if options[:typify]
          type = pin.probe(api_map) if options[:probe] && type.undefined?
          print_type(type)
          next
        end

        print_pin(pin)
      end
      references.each do |key, refpin|
        puts "\n# #{key.to_s.capitalize}:\n\n"
        print_pin(refpin)
      end
    end

    desc 'profile [FILE]', 'Profile go-to-definition performance using vernier'
    option :directory, type: :string, aliases: :d, desc: 'The workspace directory', default: '.'
    option :output_dir, type: :string, aliases: :o, desc: 'The output directory for profiles', default: './tmp/profiles'
    option :line, type: :numeric, aliases: :l, desc: 'Line number (0-based)', default: 4
    option :column, type: :numeric, aliases: :c, desc: 'Column number', default: 10
    option :memory, type: :boolean, aliases: :m, desc: 'Include memory usage counter', default: true
    # @param file [String, nil]
    # @return [void]
    def profile file = nil
      begin
        require 'vernier'
      rescue LoadError
        $stderr.puts 'vernier gem not found. Please install this dependency:'
        $stderr.puts
        $stderr.puts "  gem 'vernier', '>1.0', '<2'"

        return
      end

      hooks = []
      hooks << :memory_usage if options[:memory]

      directory = File.realpath(options[:directory])
      FileUtils.mkdir_p(options[:output_dir])

      host = Solargraph::LanguageServer::Host.new
      host.client_capabilities.merge!({ 'window' => { 'workDoneProgress' => true } })
      # @param method [String] The message method
      # @param params [Hash] The method parameters
      # @return [void]
      def host.send_notification method, params
        puts "Notification: #{method} - #{params}"
      end

      parse_path = File.join(options[:output_dir], 'parse_benchmark.json.gz')
      catalog_path = File.join(options[:output_dir], 'catalog_benchmark.json.gz')
      definition_path = File.join(options[:output_dir], 'definition_benchmark.json.gz')

      prepare_time = catalog_time = definition_time = nil

      # Trap CTRL-C so the in-progress Vernier.profile block can unwind through
      # its ensure clause and still write its output file. A second CTRL-C
      # restores default handling for a hard exit.
      interrupted = false
      previous_int_trap = Signal.trap('INT') do
        if interrupted
          Signal.trap('INT', 'DEFAULT')
          Process.kill('INT', Process.pid)
        else
          interrupted = true
          puts "\nInterrupted. Finishing current profile (CTRL-C again to force exit)..."
          raise Interrupt
        end
      end

      begin
        puts 'Parsing and mapping source files...'
        prepare_start = Time.now
        Vernier.profile(out: parse_path, hooks: hooks) do
          puts 'Mapping libraries'
          host.prepare(directory)
          sleep 0.2 until host.libraries.all?(&:mapped?)
        end
        prepare_time = Time.now - prepare_start

        puts 'Building the catalog...'
        catalog_start = Time.now
        Vernier.profile(out: catalog_path, hooks: hooks) do
          host.catalog
        end
        catalog_time = Time.now - catalog_start

        # Determine test file
        if file
          test_file = File.join(directory, file)
        else
          test_file = File.join(directory, 'lib', 'other.rb')
          unless File.exist?(test_file)
            # Fallback to any Ruby file in the workspace
            workspace = Solargraph::Workspace.new(directory)
            test_file = workspace.filenames.find { |f| f.end_with?('.rb') }
            unless test_file
              puts 'No Ruby files found in workspace'
              return
            end
          end
        end

        file_uri = Solargraph::LanguageServer::UriHelpers.file_to_uri(File.absolute_path(test_file))

        puts "Profiling go-to-definition for #{test_file}"
        puts "Position: line #{options[:line]}, column #{options[:column]}"

        definition_start = Time.now
        Vernier.profile(out: definition_path, hooks: hooks) do
          message = Solargraph::LanguageServer::Message::TextDocument::Definition.new(
            host, {
              'params' => {
                'textDocument' => { 'uri' => file_uri },
                'position' => { 'line' => options[:line], 'character' => options[:column] }
              }
            }
          )
          puts 'Processing go-to-definition request...'
          result = message.process

          puts "Result: #{result.inspect}"
        end
        definition_time = Time.now - definition_start
      rescue Interrupt
        puts "\nProfile run interrupted; partial profile(s) have been written."
      ensure
        Signal.trap('INT', previous_int_trap || 'DEFAULT')

        puts "\n=== Timing Results ==="
        puts "Parsing & mapping: #{(prepare_time * 1000).round(2)}ms" if prepare_time
        puts "Catalog building: #{(catalog_time * 1000).round(2)}ms" if catalog_time
        puts "Go-to-definition: #{(definition_time * 1000).round(2)}ms" if definition_time
        if prepare_time && catalog_time && definition_time
          total_time = prepare_time + catalog_time + definition_time
          puts "Total time: #{(total_time * 1000).round(2)}ms"
        end

        saved = [parse_path, catalog_path, definition_path].select { |p| File.exist?(p) }
        unless saved.empty?
          puts "\nProfiles saved to:"
          saved.each { |p| puts "  - #{File.expand_path(p)}" }

          puts "\nUpload the JSON files to https://vernier.prof/ to view the profiles."
          puts 'Or use https://rubygems.org/gems/profile-viewer to view them locally.'
        end
      end
    end

    desc 'rbs', 'Generate RBS definitions'
    option :filename, type: :string, alias: :f, desc: 'Generated file name', default: 'sig.rbs'
    option :inference, type: :boolean, desc: 'Enhance definitions with type inference', default: true
    def rbs
      api_map = Solargraph::ApiMap.load('.')
      pins = api_map.source_maps.flat_map(&:pins)
      store = Solargraph::ApiMap::Store.new(pins)
      if options[:inference]
        puts 'Inferring untyped methods...'
        store.method_pins.each do |pin|
          next unless pin.return_type.undefined?
          type = pin.typify(api_map)
          type = pin.probe(api_map) if type.undefined?
          pin.docstring.add_tag YARD::Tags::Tag.new('return', nil, type.items.map(&:to_s))
          pin.instance_variable_set(:@return_type, type)
        end
      end
      puts 'Generating yardocs...'
      rake_yard(store)
      work_dir = Dir.pwd
      Dir.mktmpdir do |tmpdir|
        Dir.chdir tmpdir do
          yardoc = File.join(tmpdir, '.yardoc')
          YARD::Registry.save(false, yardoc)
          YARD::Registry.load(yardoc)
          rel_dir = File.join('sig', options[:filename])
          puts "Writing #{rel_dir}..."
          target = File.join(work_dir, rel_dir)
          FileUtils.mkdir_p(File.join(work_dir, 'sig'))
          `sord #{target} --rbs --no-regenerate`
        end
      end
      puts 'Done.'
    end

    private

    # @param pin [Solargraph::Pin::Base]
    # @return [String]
    def pin_description pin
      desc = if pin.path.nil? || pin.path.empty?
               if pin.closure
                 # @sg-ignore Need to add nil check here
                 "#{pin.closure.path} | #{pin.name}"
               else
                 "#{pin.context.namespace} | #{pin.name}"
               end
             else
               pin.path
             end
      # @sg-ignore Need to add nil check here
      desc += " (#{pin.location.filename} #{pin.location.range.start.line})" if pin.location
      desc
    end

    # @param type [ComplexType, ComplexType::UniqueType]
    # @return [void]
    def print_type type
      if options[:rbs]
        puts type.to_rbs
      else
        puts type.rooted_tag
      end
    end

    # Resolve a method path through the receiver's ancestry, for suggesting
    # (e.g.) 'Comparable#between?' when 'Integer#between?' has no pin of its
    # own.
    #
    # @param api_map [Solargraph::ApiMap]
    # @param path [String]
    # @return [Array<Solargraph::Pin::Method>]
    def method_stack_for_path api_map, path
      ns, meth = path.split(/[#.]/, 2)
      return [] if meth.nil?
      api_map.get_method_stack(ns, meth, scope: path.include?('#') ? :instance : :class)
    end

    # @param pin [Solargraph::Pin::Base]
    # @return [void]
    def print_pin pin
      if options[:rbs]
        puts pin.to_rbs
      else
        puts pin.inspect
      end
    end

    # @return [Array<String>] Configured plugin names
    def require_directory_plugins
      plugins = if options[:directory]
                  Solargraph::Workspace::Config.new(options[:directory]).plugins
                else
                  []
                end
      plugins.each do |plugin|
        require plugin
      rescue LoadError => e
        Solargraph.logger.warn "Error loading plugin #{plugin}: [#{e.class}] #{e.message}"
      end
      plugins
    end
  end
end
