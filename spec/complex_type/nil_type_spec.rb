# frozen_string_literal: true

describe Solargraph::ComplexType do
  describe '#nil_type?' do
    it 'is true only when every member is nil' do
      expect(described_class.parse('nil')).to be_nil_type
      expect(described_class.parse('nil', 'String')).not_to be_nil_type
    end

    it 'is false for the empty union' do
      expect(described_class.parse).not_to be_nil_type
    end
  end
end
