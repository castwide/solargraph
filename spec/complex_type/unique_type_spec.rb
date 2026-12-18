# frozen_string_literal: true

describe Solargraph::ComplexType::UniqueType do
  describe '#any?' do
    let(:type) { described_class.parse('String') }

    it 'yields one and only one type, itself' do
      types_encountered = []
      type.any? { |t| types_encountered << t }
      expect(types_encountered).to eq([type])
    end
  end

  describe '.parse_single' do
    it 'parses a tag naming one type' do
      expect(described_class.parse_single('Array<String>').to_s).to eq('Array<String>')
    end

    it 'raises on a tag naming more than one type' do
      expect { described_class.parse_single('String, Integer') }.to raise_error(Solargraph::ComplexTypeError)
    end
  end

  describe '.try_parse_single' do
    it 'returns undefined for a tag naming more than one type' do
      expect(described_class.try_parse_single('String, Integer')).to be_undefined
    end

    it 'returns undefined for a syntax error' do
      expect(described_class.try_parse_single('Array<String')).to be_undefined
    end
  end

  describe '#qualify' do
    it 'leaves nil unqualified' do
      api_map = Solargraph::ApiMap.new
      expect(described_class.parse('nil').qualify(api_map).to_s).to eq('nil')
    end
  end
end
