# frozen_string_literal: true

module Solargraph
  class Source
    # A change to be applied to text.
    #
    class Change
      include EncodingFixes

      # @return [Range, nil]
      attr_reader :range

      # @return [String]
      attr_reader :new_text

      # @param range [Range, nil] The starting and ending positions of the change.
      #   If nil, the original text will be overwritten.
      # @param new_text [String] The text to be changed.
      def initialize range, new_text
        @range = range
        @new_text = new_text
      end

      # Write the change to the specified text.
      #
      # @param text [String] The text to be changed.
      # @param nullable [Boolean] If true, minor changes that could generate
      #   syntax errors will be repaired.
      # @return [String] The updated text.
      def write text, nullable = false
        if nullable && !range.nil? && new_text.match(/[.\[{(@$:]$/)
          [':', '@'].each do |dupable|
            next unless new_text == dupable
            # @sg-ignore flow sensitive typing needs to handle attrs
            offset = Position.to_offset(text, range.start)
            if text[offset - 1] == dupable
              p = Position.from_offset(text, offset - 1)
              # @sg-ignore flow sensitive typing needs to handle attrs
              r = Change.new(Range.new(p, range.start), ' ')
              text = r.write(text)
            end
            break
          end
          commit text, "#{new_text[0..-2]} "
        elsif range.nil?
          new_text
        else
          commit text, new_text
        end
      end

      # Repair an update by replacing the new text with similarly formatted
      # whitespace.
      #
      # @param text [String] The text to be changed.
      # @return [String] The updated text.
      def repair text
        fixed = new_text.gsub(/[^\s]/, ' ')
        return fixed if range.nil?

        result = commit text, fixed
        # @sg-ignore flow sensitive typing needs to handle attrs
        off = Position.to_offset(text, range.start)
        before = Solargraph.must(result[0, off]) { "Offset #{off} is past the end of the repaired text" }
        after = Solargraph.must(result[off..]) { "Offset #{off} is past the end of the repaired text" }
        blank_trailing_operator(before, after)
      end

      private

      # @param before [String] The text before the change
      # @param after [String] The text from the change on
      # @return [String] Both texts, with spaces for any . or : ending before
      def blank_trailing_operator before, after
        match = before.match(/[.:]+\z/)
        return before + after unless match

        before.sub(/#{match}\z/, ' ' * match.to_s.length) + after
      end

      # @param text [String]
      # @param insert [String]
      # @return [String]
      def commit text, insert
        # @sg-ignore Need to add nil check here
        start_offset = Position.to_offset(text, range.start)
        # @sg-ignore Need to add nil check here
        end_offset = Position.to_offset(text, range.ending)
        (start_offset.zero? ? '' : text[0..(start_offset - 1)].to_s) + normalize(insert) + text[end_offset..].to_s
      end
    end
  end
end
