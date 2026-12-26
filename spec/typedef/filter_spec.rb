# frozen_string_literal: true

describe Solargraph::Typedef::Filter do
  describe '#type' do
    it 'selects the first declared method pin' do
      pins = [
        Solargraph::Pin::Method.new(return_type: Solargraph::ComplexType::UNDEFINED),
        Solargraph::Pin::Method.new(return_type: Solargraph::ComplexType.parse('Integer'))
      ]
      type = described_class.new(nil, pins, nil).type
      expect(type.to_s).to eq('Integer')
    end
  end
end
