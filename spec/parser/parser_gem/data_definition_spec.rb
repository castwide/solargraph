# frozen_string_literal: true

describe Solargraph::Parser::ParserGem::NodeProcessors::DataDefinition do
  it 'maps Data.define with assertions on' do
    with_env_var('SOLARGRAPH_ASSERTS', 'on') do
      source = Solargraph::SourceMap.load_string(%(
        Foo = Data.define(:bar)
      ), 'test.rb')

      expect(source.pins.map(&:path)).to include('Foo', 'Foo#initialize', 'Foo#bar')
    end
  end
end
