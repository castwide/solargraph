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

  it 'is undefined for a block parameter from a file the api map lacks' do
    source = Solargraph::Source.load_string(%(
      [1].each do |x|
        x
      end
    ), 'test.rb')
    source_map = Solargraph::ApiMap.new.map(source).source_map('test.rb')
    block = source_map.pins.grep(Solargraph::Pin::Block).first
    param = source_map.locals.find { |pin| pin.name == 'x' }
    expect(described_class.expand(Solargraph::ApiMap.new, param, block)).to be_undefined
  end
end
