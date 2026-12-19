# frozen_string_literal: true

require 'kramdown'
require 'kramdown-parser-gfm'
require 'yard'
require 'reverse_markdown'
require 'solargraph/converters/dl'
require 'solargraph/converters/dt'
require 'solargraph/converters/dd'
require 'solargraph/converters/misc'

# @todo upstream this definition

# @!parse
#   module ::Kramdown
#     class Document
#       # @return [String]
#       def to_html; end
#     end
#   end
#   module ReverseMarkdown
#     # @param input [String]
#     # @param options [Hash]
#     # @return [String]
#     def self.convert(input, options = {}); end
#   end

module Solargraph
  module Pin
    # A module to add the Pin::Base#documentation method.
    #
    module Documenting
      # @!method docstring
      #   @abstract
      #   @return [YARD::Docstring]

      # A documentation formatter that either performs Markdown conversion for
      # text, or applies backticks for code blocks.
      #
      class DocSection
        # @return [String]
        attr_reader :plaintext

        # @param code [Boolean] True if this section is a code block
        def initialize code
          @plaintext = String.new('')
          @code = code
        end

        def code?
          @code
        end

        # @param text [String]
        # @return [String]
        def concat text
          @plaintext.concat text
        end

        def to_s
          return to_code if code?
          to_markdown
        end

        private

        # @return [String]
        def to_code
          "\n```ruby\n#{Documenting.normalize_indentation(@plaintext)}#{"\n" unless @plaintext.end_with?("\n")}```\n\n"
        end

        # @return [String]
        def to_markdown
          ReverseMarkdown.convert Kramdown::Document.new(@plaintext, input: 'GFM').to_html
        end
      end

      # @return [String]
      def documentation
        @documentation ||= begin
          # Using DocSections allows for code blocks that start with an empty
          # line and at least two spaces of indentation. This is a common
          # convention in Ruby core documentation, e.g., String#split.
          sections = [DocSection.new(false)]
          Documenting.normalize_indentation(Documenting.strip_html_comments(docstring.to_s.gsub("\t",
                                                                                                '  '))).lines.each do |l|
            if l.start_with?('  ')
              # Code block
              sections.push DocSection.new(true) unless sections.last.code?
            elsif sections.last.code?
              # Regular documentation
              sections.push DocSection.new(false)
            end
            sections.last.concat l
          end
          note_tags = docstring.tags(:note)
          unless note_tags.empty?
            note_section = DocSection.new(false)
            text = "Notes:\n"
            text += note_tags.map { |tag| "* #{tag.text}" }.join("\n")
            note_section.concat text
            sections.push note_section
          end
          sections.map(&:to_s).join.strip
        end
      end

      # @param text [String]
      # @return [String]
      def self.strip_html_comments text
        text.gsub(/<!--([\s\S]*?)-->/, '').strip
      end

      # @param text [String]
      # @return [String]
      def self.normalize_indentation text
        left = text.lines.map do |line|
          match = line.match(/^ +/)
          next 0 unless match
          # @sg-ignore Need to add nil check here
          match[0].length
        end.min
        return text if left.nil? || left.zero?
        text.lines.map { |line| line[left..] }.join
      end

      # A type tag Solargraph reads no type from, and why: :bracketless,
      # :unparseable or :duplicate.
      class MalformedTag
        # @return [String]
        attr_reader :tag_name

        # @return [String, nil]
        attr_reader :name

        # @return [Array<String>, nil]
        attr_reader :types

        # @return [::Symbol]
        attr_reader :reason

        # @param tag_name [String]
        # @param name [String, nil]
        # @param types [Array<String>, nil]
        # @param reason [::Symbol]
        def initialize tag_name:, name:, types:, reason:
          @tag_name = tag_name
          @name = name
          @types = types
          @reason = reason
        end
      end

      # Tags whose types YARD reads from brackets.
      TYPED_TAGS = %w[type return param yieldparam yieldreturn option].freeze

      # Text that is a bare constant or a constant opening type parameters,
      # such as "String" or "Hash{Symbol => String}".
      BRACKETLESS_TYPE = /\A(?:::)?[A-Z]\w*(?:::\w+)*(?:[<{(]|\z)/
      private_constant :TYPED_TAGS, :BRACKETLESS_TYPE

      # @return [Array<MalformedTag>]
      def malformed_type_tags
        tags = docstring.tags.select { |tag| TYPED_TAGS.include?(tag.tag_name) }
        tags.filter_map { |tag| malformed_type_tag(tag) } + duplicate_param_tags
      end

      private

      # @param tag [YARD::Tags::Tag]
      # @return [MalformedTag, nil]
      def malformed_type_tag tag
        typed = tag.is_a?(YARD::Tags::OptionTag) ? tag.pair : tag
        types = typed&.types
        reason = if bracketless_tag?(tag, typed)
                   :bracketless
                 elsif unparseable_types?(types)
                   :unparseable
                 end
        MalformedTag.new(tag_name: tag.tag_name, name: tag.name, types: types, reason: reason) if reason
      end

      # YARD reads "@type Hash{K => V}" as a tag named Hash with types
      # "K => V", and "@return String" as text with no types.
      #
      # @param tag [YARD::Tags::Tag]
      # @param typed [YARD::Tags::Tag, nil] The tag, or an @option tag's pair
      def bracketless_tag? tag, typed
        return typed&.types.nil? && typed&.text.to_s.lines.first.to_s.strip.match?(BRACKETLESS_TYPE) if tag.tag_name != 'type'
        return true if tag.types.nil?

        # "@type [String] The name" puts its type first, so the capitalized name is prose.
        tag.name.to_s.match?(/\A[A-Z:]/) && !docstring.all.match?(/^\s*@type\s*\[/)
      end

      # @param types [Array<String>, nil]
      def unparseable_types? types
        return false if types.nil? || types.empty? || types.include?('undefined')

        ComplexType.try_parse(*types).undefined?
      end

      # @return [Array<MalformedTag>]
      def duplicate_param_tags
        names = docstring.tags(:param).map(&:name).compact
        names.select { |name| names.count(name) > 1 }.uniq.map do |name|
          # @sg-ignore https://github.com/castwide/solargraph/pull/1451
          MalformedTag.new(tag_name: 'param', name: name, types: nil, reason: :duplicate)
        end
      end
    end
  end
end
