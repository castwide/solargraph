# frozen_string_literal: true

describe Solargraph::Pin::Documenting do
  let(:object) do
    Class.new do
      include Solargraph::Pin::Documenting

      attr_accessor :docstring
    end.new
  end

  it 'parses indented code blocks' do
    object.docstring = YARD::Docstring.new(%(Method overview

Example code:

  class Foo; end
))
    expect(object.documentation).to include("```ruby\nclass Foo; end\n```")
  end

  it 'allows unclosed tags' do
    object.docstring = YARD::Docstring.new('comment <tt>code')
    expect(object.documentation).to include('comment `code`')
  end

  it 'adds YARD note tags' do
    comment = <<~DOC
      Normal comment

      @note Additional note
    DOC
    object.docstring = YARD::Docstring.new(comment)
    expect(object.documentation).to include('- Additional note')
  end

  describe '#malformed_type_tags' do
    # @param comment [String]
    # @return [Array<Hash{Symbol => Object}>]
    def malformed comment
      object.docstring = YARD::Docstring.new(comment)
      object.malformed_type_tags.map do |tag|
        { tag_name: tag.tag_name, name: tag.name, types: tag.types, reason: tag.reason }
      end
    end

    it 'reports type tags written without brackets' do
      expect(malformed("@type Hash{Symbol => String}\n@return String\n@param name String")).to contain_exactly(
        { tag_name: 'type', name: 'Hash', types: ['Symbol => String'], reason: :bracketless },
        { tag_name: 'return', name: nil, types: nil, reason: :bracketless },
        { tag_name: 'param', name: 'name', types: nil, reason: :bracketless }
      )
    end

    it 'accepts prose after or in place of a type' do
      expect(malformed("@type [String] The greeting\n@return True if the name is set")).to be_empty
    end

    it 'reports types it cannot parse' do
      expect(malformed('@return [Array<String]')).to contain_exactly(
        { tag_name: 'return', name: nil, types: ['Array<String]'], reason: :unparseable }
      )
    end

    it 'reports duplicate param tags' do
      expect(malformed("@param name [String]\n@param name [String]")).to contain_exactly(
        { tag_name: 'param', name: 'name', types: nil, reason: :duplicate }
      )
    end
  end
end
