# frozen_string_literal: true

Encoding.default_external = 'UTF-8'

require 'bundler'
require 'set'
require 'yard-activesupport-concern'
require 'yard-solargraph'
require 'solargraph/yard_tags'
require 'solargraph/version'

# The top-level namespace for the Solargraph code mapping, documentation,
# static analysis, and language server libraries.
#
module Solargraph
  class InvalidOffsetError         < RangeError;    end
  class DiagnosticsError           < RuntimeError;  end
  class FileNotFoundError          < RuntimeError;  end
  class SourceNotAvailableError    < StandardError; end
  class ComplexTypeError           < StandardError; end
  class WorkspaceTooLargeError     < RuntimeError;  end
  class BundleNotFoundError        < StandardError; end
  class InvalidRubocopVersionError < RuntimeError;  end

  autoload :Position,         'solargraph/position'
  autoload :Range,            'solargraph/range'
  autoload :Location,         'solargraph/location'
  autoload :Shell,            'solargraph/shell'
  autoload :Source,           'solargraph/source'
  autoload :SourceMap,        'solargraph/source_map'
  autoload :ApiMap,           'solargraph/api_map'
  autoload :Yardoc,           'solargraph/yardoc'
  autoload :YardMap,          'solargraph/yard_map'
  autoload :Pin,              'solargraph/pin'
  autoload :Metagem,          'solargraph/metagem'
  autoload :Repo,             'solargraph/repo'
  autoload :External,         'solargraph/external'
  autoload :Collection,       'solargraph/collection'
  autoload :ServerMethods,    'solargraph/server_methods'
  autoload :LanguageServer,   'solargraph/language_server'
  autoload :Workspace,        'solargraph/workspace'
  autoload :Page,             'solargraph/page'
  autoload :Library,          'solargraph/library'
  autoload :Diagnostics,      'solargraph/diagnostics'
  autoload :ComplexType,      'solargraph/complex_type'
  autoload :Bench,            'solargraph/bench'
  autoload :Logging,          'solargraph/logging'
  autoload :TypeChecker,      'solargraph/type_checker'
  autoload :Environ,          'solargraph/environ'
  autoload :Equality,         'solargraph/equality'
  autoload :Convention,       'solargraph/convention'
  autoload :Parser,           'solargraph/parser'
  autoload :RbsMap,           'solargraph/rbs_map'
  autoload :CacheDir,         'solargraph/cache_dir'
  autoload :RbsTranslator,    'solargraph/rbs_translator'
  autoload :RbsCollection,    'solargraph/rbs_collection'
  autoload :Plugin,           'solargraph/plugin'

  dir = File.dirname(__FILE__)
  VIEWS_PATH = File.join(dir, 'solargraph', 'views')

  CHDIR_MUTEX = Mutex.new

  def self.asserts_on?
    # @sg-ignore Translate to something flow sensitive typing understands
    if ENV['SOLARGRAPH_ASSERTS'].nil? || ENV['SOLARGRAPH_ASSERTS'].empty?
      false
    elsif ENV['SOLARGRAPH_ASSERTS'] == 'on'
      true
    else
      logger.warn "Unrecognized SOLARGRAPH_ASSERTS value: #{ENV['SOLARGRAPH_ASSERTS']}"
      false
    end
  end

  # @param type [Symbol] The type of assertion to perform.
  # @param msg [String, nil] An optional message to log
  # @param block [Proc] A block that returns a message to log
  # @return [void]
  def self.assert_or_log type, msg = nil, &block
    if asserts_on?
      # @type [String, nil]
      msg ||= block.call

      raise "No message given for #{type.inspect}" if msg.nil?

      # conditional aliases to handle compatibility corner cases
      # @sg-ignore flow sensitive typing needs to handle 'raise if'
      return if type == :alias_target_missing && msg.include?('highline/compatibility.rb')
      # @sg-ignore flow sensitive typing needs to handle 'raise if'
      return if type == :alias_target_missing && msg.include?('lib/json/add/date.rb')
      # @sg-ignore flow sensitive typing needs to handle 'raise if'
      return if type == :alias_target_missing && msg.include?('rubocop-ast.rbs')
      # @todo :combine_with_visibility is not ready for prime time -
      #  lots of disagreements found in practice that heuristics need
      #  to be created for and/or debugging needs to resolve in pin
      #  generation.
      # @todo :api_map_namespace_pin_stack triggers in a badly handled
      #   self type case - 'keeps track of self type in method
      #   parameters in subclass' in call_spec.rb
      return if %i[api_map_namespace_pin_stack combine_with_visibility].include?(type)

      raise msg
    end
    logger.info msg, &block
  end

  # Return a value the caller knows is set, raising if it is nil.
  #
  # @generic T
  # @param value [generic<T>, nil]
  # @yieldreturn [String] The error message, built only when value is nil
  # @return [generic<T>]
  def self.must value
    return value unless value.nil?

    raise yield
  end

  # A convenience method for Solargraph::Logging.logger.
  #
  # @return [Logger]
  def self.logger
    Solargraph::Logging.logger
  end

  # A helper method that runs Bundler.with_unbundled_env or falls back to
  # Bundler.with_clean_env for earlier versions of Bundler.
  #
  # @generic T
  # @yieldreturn [generic<T>]
  # @sg-ignore dynamic call, but both functions behave the same
  # @return [generic<T>]
  def self.with_clean_env(&)
    if Bundler.respond_to?(:with_original_env)
      Bundler.with_original_env(&)
    else
      Bundler.with_clean_env(&)
    end
  end
end

# Ensure that ParserGem node processors are properly loaded to avoid conflicts
# with Convention node processors
require 'solargraph/parser/parser_gem/node_processors'
