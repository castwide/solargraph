# frozen_string_literal: true

require 'yaml'

module Solargraph
  module Diagnostics
    # Utility methods for the RuboCop diagnostics reporter.
    #
    module RubocopHelpers
      # The environment variable that can opt the current workspace into
      # trusting RuboCop configuration files. Set to `true` or `1` to trust.
      TRUSTED_WORKSPACE_ENV = 'SOLARGRAPH_TRUSTED_WORKSPACE'

      class << self
        # Whether the language server has explicitly been configured to trust
        # the current workspace, e.g. from its `trustedWorkspace` option.
        #
        # @return [Boolean, nil]
        attr_accessor :trusted_workspace
      end

      module_function

      # Is the current workspace trusted to load RuboCop configuration files?
      #
      # RuboCop renders `.rubocop.yml` as an ERB template before parsing it as
      # YAML, and it `require`s every entry under the config's `require:` key.
      # A malicious config in an untrusted workspace can therefore execute
      # arbitrary Ruby code inside the Solargraph process (GHSL-2026-215).
      #
      # Trust can only be granted by sources the workspace itself cannot
      # control: the language server's `trustedWorkspace` option (client
      # settings), the global Solargraph config, or the environment. The
      # workspace's own `.solargraph.yml` is not a trust source because it is
      # attacker-controlled along with the rest of the workspace.
      #
      # @return [Boolean]
      def trusted_workspace?
        return true if RubocopHelpers.trusted_workspace
        return true if ENV.fetch(TRUSTED_WORKSPACE_ENV, nil) =~ /\A(true|1)\z/i
        trusted_by_global_config?
      end

      # Has the global Solargraph config marked RuboCop configs as trusted?
      #
      # @example
      #   # In the global config (e.g. ~/.config/solargraph/config.yml),
      #   # set `trusted: true` under a top-level `rubocop` key.
      #
      # @return [Boolean]
      def trusted_by_global_config?
        config_path = ENV['SOLARGRAPH_GLOBAL_CONFIG'] ||
                      File.join(Dir.home, '.config', 'solargraph', 'config.yml')
        return false unless File.file?(config_path)
        config = YAML.safe_load_file(config_path)
        config.is_a?(Hash) && config.dig('rubocop', 'trusted') == true
      rescue StandardError
        false
      end

      # Requires a specific version of rubocop, or the latest installed version
      # if _version_ is `nil`.
      #
      # @param version [String, nil]
      # @raise [InvalidRubocopVersionError] if _version_ is not installed
      # @return [void]
      def require_rubocop version = nil
        begin
          # @type [String]
          gem_path = Gem::Specification.find_by_name('rubocop', version).full_gem_path
          gem_lib_path = File.join(gem_path, 'lib')
          # @sg-ignore Should better support meaning of '&' in RBS
          $LOAD_PATH.unshift(gem_lib_path) unless $LOAD_PATH.include?(gem_lib_path)
        rescue Gem::MissingSpecVersionError => e
          # @type [Array<Gem::Specification>]
          specs = e.specs
          raise InvalidRubocopVersionError,
                "could not find '#{e.name}' (#{e.requirement}) - " \
                "did find: [#{specs.map { |s| s.version.version }.join(', ')}]"
        end
        require 'rubocop'
      end

      # Generate command-line options for the specified filename and code.
      #
      # @param filename [String]
      # @param code [String]
      # @return [Array(Array<String>, Array<String>)]
      def generate_options filename, code
        args = ['-f', 'j', '--force-exclusion', filename]
        base_options = RuboCop::Options.new
        options, paths = base_options.parse(args)
        # @sg-ignore
        options[:stdin] = code
        [options, paths]
      end

      # RuboCop internally uses capitalized drive letters for Windows paths,
      # so we need to convert the paths provided to the command.
      #
      # @param path [String]
      # @return [String]
      def fix_drive_letter path
        return path unless path.match(/^[a-z]:/)
        # @sg-ignore Need to add nil check here
        path[0].upcase + path[1..]
      end

      # @todo This is a smelly way to redirect output, but the RuboCop specs do
      #   the same thing.
      # @return [String]
      def redirect_stdout
        redir = StringIO.new
        $stdout = redir
        yield if block_given?
        $stdout = STDOUT
        redir.string
      end
    end
  end
end
