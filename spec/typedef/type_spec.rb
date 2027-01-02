# frozen_string_literal: true

describe Solargraph::Typedef::Type do
  describe '#expand' do
    it 'resolves simple named tokens to paths' do
      named_values = { 'foo' => 'String' }
      type = described_class.new('foo')
      resolved = type.expand(named_values)
      expect(resolved.to_s).to eq('String')
    end

    it 'resolves simple named tokens to rooted paths' do
      named_values = { 'foo' => '::String' }
      type = described_class.new('foo')
      resolved = type.expand(named_values)
      expect(resolved.to_s).to eq('String')
      expect(resolved).to be_resolved
    end

    it 'returns unresolved types' do
      named_values = { 'foo' => 'String' }
      type = described_class.new('bar')
      unresolved = type.expand(named_values)
      expect(unresolved.to_s).to eq('bar')
      expect(unresolved).not_to be_resolved
    end
  end

  describe '#generic?' do
    it 'is true if any parameter is generic' do
      type = Solargraph::ComplexType.parse('Array<generic<T>>').to_typedef_typeset
      expect(type).to be_generic
    end

    it 'is false if no parameters are generic' do
      type = Solargraph::ComplexType.parse('Array<String>').to_typedef_typeset
      expect(type).not_to be_generic
    end
  end

  describe '#extract_generics' do
    it 'pairs with the first alternative of a typeset' do
      type = Solargraph::ComplexType.parse('Array<generic<T>>').to_typedef_typeset
      typeset = Solargraph::ComplexType.parse('Array<String>, nil').to_typedef_typeset
      expect(type.extract_generics(typeset).transform_values(&:to_s)).to eq({ 'generic<T>' => 'String' })
    end

    it 'binds a generic parameter to a whole nested argument' do
      type = described_class.new('Array', 'generic<U>')
      other = described_class.new('Array', described_class.new('Array', 'String'))
      extracted = type.extract_generics(other)
      expect(extracted.transform_values(&:to_s)).to eq({ 'generic<U>' => 'Array[String]' })
      expect(type.expand(extracted).to_s).to eq('Array[Array[String]]')
    end
  end
end
