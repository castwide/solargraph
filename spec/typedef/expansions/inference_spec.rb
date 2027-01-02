# frozen_string_literal: true

describe Solargraph::Typedef::Expansions::Inference do
  def dictionary_for code, position
    source = Solargraph::Source.load_string(code, 'test.rb')
    api_map = Solargraph::ApiMap.new.map(source)
    Solargraph::Typedef::Dictionary.at(api_map, 'test.rb', position)
  end

  it 'detects block parameter return types from @yieldparam tags' do
    code = %(
      # @yieldparam [Array]
      def yielder; end
      yielder do |things|
        things
      end
    )

    typeset = dictionary_for(code, [4, 11]).infer
    expect(typeset.to_s).to eq('Array')
  end

  it 'ignores method pins without nodes' do
    api_map = Solargraph::ApiMap.new
    pin = api_map.get_path_pins('String#upcase').first
    typeset = described_class.expand(api_map, pin, pin.closure)
    expect(typeset).to be_undefined
  end

  it 'returns undefined for a pin in a file the api map has not mapped' do
    api_map = Solargraph::ApiMap.new
    location = Solargraph::Location.new('unmapped.rb', Solargraph::Range.from_to(0, 0, 0, 3))
    pin = Solargraph::Pin::Method.new(name: 'foo', location: location, closure: Solargraph::Pin::ROOT_PIN)
    expect(described_class.expand(api_map, pin, pin.closure)).to be_undefined
  end

  it 'returns undefined for an assignment in a file the api map has not mapped' do
    source = Solargraph::Source.load_string("FOO = 'foo'", 'unmapped.rb')
    pin = Solargraph::SourceMap.map(source).pins.find { |p| p.is_a?(Solargraph::Pin::Constant) }
    expect(described_class.expand(Solargraph::ApiMap.new, pin, pin.closure)).to be_undefined
  end
end
