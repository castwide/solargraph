# frozen_string_literal: true

require 'stringio'

module Solargraph
  module Diagnostics
    # This reporter provides linting through RuboCop.
    #
    class Rubocop < Base
      include RubocopHelpers

      # Conversion of RuboCop severity names to LSP constants
      SEVERITIES = {
        'info' => Severities::HINT,
        'refactor' => Severities::HINT,
        'convention' => Severities::INFORMATION,
        'warning' => Severities::WARNING,
        'error' => Severities::ERROR,
        'fatal' => Severities::ERROR
      }.freeze

      # @param source [Solargraph::Source]
      # @param api_map [Solargraph::ApiMap]
      # @return [Array<Hash>]
      def diagnose source, api_map
        @source = source
        require_rubocop(rubocop_version)
        # @sg-ignore Need to add nil check here
        options, paths = generate_options(source.filename, source.code)
        store = RuboCop::ConfigStore.new
        store.force_default_config! unless trusted_workspace?
        runner = RuboCop::Runner.new(options, store)
        # Ensure only one instance of RuboCop::Runner is running at
        # a time - it uses 'chdir' to read config files with ERB,
        # which can conflict with other chdirs.
        result = Solargraph::CHDIR_MUTEX.synchronize do
          redirect_stdout { runner.run(paths) }
        end

        return [] if result.empty?

        make_array JSON.parse(result)
      rescue RuboCop::ValidationError, RuboCop::ConfigNotFoundError => e
        raise DiagnosticsError, "Error in RuboCop configuration: #{e.message}"
      rescue JSON::ParserError => e
        raise DiagnosticsError, "RuboCop returned invalid data: #{e.message}"
      end

      private

      # Extracts the rubocop version from _args_
      #
      # @return [String]
      def rubocop_version
        args.find { |a| a =~ /version=/ }.to_s.split('=').last
      end

      # @param resp [Hash{String => Array<Hash{String => Array<Hash{String => undefined}>}>}]
      # @return [Array<Hash>]
      def make_array resp
        diagnostics = []
        resp.fetch('files').each do |file|
          # @sg-ignore https://github.com/castwide/solargraph/pull/1266
          file.fetch('offenses').each do |off|
            diagnostics.push offense_to_diagnostic(off)
          end
        end
        diagnostics
      end

      # Convert a RuboCop offense to an LSP diagnostic
      #
      # @param off [Hash{String => unknown}] Offense received from Rubocop
      # @return [Hash{Symbol => Hash, String, Integer}] LSP diagnostic
      def offense_to_diagnostic off
        {
          range: offense_range(off).to_hash,
          # 1 = Error, 2 = Warning, 3 = Information, 4 = Hint
          severity: SEVERITIES[off['severity']],
          source: 'rubocop',
          code: off['cop_name'],
          message: off['message'].gsub(/^#{off['cop_name']}:/, '')
        }
      end

      # @param off [Hash]
      # @return [Range]
      def offense_range off
        Range.new(offense_start_position(off), offense_ending_position(off))
      end

      # @param off [Hash{String => Hash{String => Integer}}]
      # @return [Position]
      def offense_start_position off
        Position.new(off.fetch('location').fetch('start_line') - 1, off.fetch('location').fetch('start_column') - 1)
      end

      # @param off [Hash{String => Hash{String => Integer}}]
      # @return [Position]
      def offense_ending_position off
        if off.fetch('location').fetch('start_line') == off.fetch('location').fetch('last_line')
          start_line = off.fetch('location').fetch('start_line') - 1
          # @sg-ignore https://github.com/castwide/solargraph/pull/1266
          # @type [Integer]
          last_column = off.fetch('location').fetch('last_column')
          line = @source.code.lines[start_line]
          col_off = if line.nil? || line.empty?
                      1
                    else
                      0
                    end

          Position.new(
            start_line, last_column - col_off
          )
        else
          Position.new(off.fetch('location').fetch('start_line'), 0)
        end
      end
    end
  end
end
