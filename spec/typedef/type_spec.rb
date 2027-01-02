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
    let(:generic_array) { described_class.new('Array', 'generic<U>') }
    let(:nested_array) { described_class.new('Array', described_class.new('Array', 'String')) }

    it 'binds a generic parameter to the whole parameterized argument' do
      expect(generic_array.extract_generics(nested_array).transform_values(&:to_s))
        .to eq('generic<U>' => 'Array[String]')
    end

    it 'expands the binding back into a nested type' do
      expanded = generic_array.expand(generic_array.extract_generics(nested_array))
      expect(expanded.to_s).to eq('Array[Array[String]]')
    end
  end
end
