# frozen_string_literal: true

describe Solargraph::Typedef::Union do
  describe '.new' do
    it 'accepts multiple types' do
      type1 = Solargraph::Typedef::Concrete.new(Solargraph::Typedef.tokenize('Array'))
      type2 = Solargraph::Typedef::Concrete.new(Solargraph::Typedef.tokenize('String'))
      union = described_class.new([type1, type2])
      expect(union.to_s).to eq('Array | String')
    end

    it 'reduces to unique types' do
      type1 = Solargraph::Typedef::Concrete.new(Solargraph::Typedef.tokenize('Array'))
      type2 = Solargraph::Typedef::Concrete.new(Solargraph::Typedef.tokenize('String'))
      type3 = Solargraph::Typedef::Concrete.new(Solargraph::Typedef.tokenize('Array'))
      union = described_class.new([type1, type2, type3])
      expect(union.to_s).to eq('Array | String')
    end
  end

  describe '#to_complex_type' do
    it 'converts to complex types' do
      type1 = Solargraph::Typedef::Concrete.new(Solargraph::Typedef.tokenize('Array'))
      type2 = Solargraph::Typedef::Concrete.new(Solargraph::Typedef.tokenize('String'))
      union = described_class.new([type1, type2])
      complex_type = union.to_complex_type
      expect(complex_type).to be_a(Solargraph::ComplexType)
      expect(complex_type.to_s).to eq('Array, String')
    end
  end

  describe '#expand' do
    it 'expands all types' do
      type1 = Solargraph::ComplexType.parse('Array<generic<T>>').to_typedef_type
      type2 = Solargraph::ComplexType.parse('Set<generic<T>>').to_typedef_type
      union = described_class.new([type1, type2])
      named_values = { 'generic<T>' => 'String' }
      expanded = union.expand(named_values)
      expect(expanded.to_s).to eq('Array[String] | Set[String]')
    end

    it 'expands parameterized types' do
      # expanded = pin.proxy(pin.typedef_type.expand({ 'self' => receiver.namespace }).to_complex_type)

      selfset = Solargraph::ComplexType.parse('self').to_typedef_type
      union = Solargraph::ComplexType.parse('Class, Class<Beta>').to_typedef_type
      named_values = { 'self' => union.to_s }
      expanded = selfset.expand(named_values).to_complex_type
      expect(expanded.to_s).to eq('Class | Class[Beta]')
    end
  end

  describe '#rooted?' do
    it 'is true only if every branch is rooted' do
      type1 = Solargraph::Typedef::Concrete.new(Solargraph::Typedef::Path.new('String', rooted: true))
      type2 = Solargraph::Typedef::Concrete.new(Solargraph::Typedef::Path.new('Array', rooted: true))
      union = described_class.new([type1, type2])
      expect(union).to be_rooted
    end

    it 'is false if any branch is unrooted' do
      rooted = Solargraph::Typedef::Concrete.new(Solargraph::Typedef::Path.new('::String', rooted: true))
      unrooted = Solargraph::Typedef::Concrete.new(Solargraph::Typedef::Path.new('Array', rooted: false))
      union = described_class.new([rooted, unrooted])
      expect(union).not_to be_rooted
    end
  end

  describe '#resolved?' do
    it 'is true only if every branch is resolved' do
      type1 = Solargraph::Typedef::Concrete.new(Solargraph::Typedef.tokenize('nil'))
      type2 = Solargraph::Typedef::Concrete.new(Solargraph::Typedef.tokenize('undefined'))
      union = described_class.new([type1, type2])
      expect(union).to be_resolved
    end

    it 'is false if any branch is unresolved' do
      resolved = Solargraph::Typedef::Concrete.new(Solargraph::Typedef.tokenize('nil'))
      unresolved = Solargraph::Typedef::Concrete.new(Solargraph::Typedef.tokenize('foo'))
      union = described_class.new([resolved, unresolved])
      expect(union).not_to be_resolved
    end
  end

  describe '#expanded?' do
    it 'is true only if every branch is expanded' do
      type1 = Solargraph::Typedef::Concrete.new(Solargraph::Typedef.tokenize('nil'))
      type2 = Solargraph::Typedef::Concrete.new(Solargraph::Typedef.tokenize('undefined'))
      union = described_class.new([type1, type2])
      expect(union).to be_expanded
    end

    it 'is false if any branch is unexpanded' do
      expanded = Solargraph::Typedef::Concrete.new(Solargraph::Typedef.tokenize('nil'))
      unexpanded = Solargraph::Typedef::Concrete.new(Solargraph::Typedef.tokenize('foo'))
      union = described_class.new([expanded, unexpanded])
      expect(union).not_to be_expanded
    end
  end

  describe '#nullable?' do
    it 'returns true with a nil return type' do
      complex_type = Solargraph::ComplexType.parse('String, nil')
      union = complex_type.to_typedef_type
      expect(union).to be_nullable
    end

    it 'returns false without a nil return type' do
      complex_type = Solargraph::ComplexType.parse('String')
      union = complex_type.to_typedef_type
      expect(union).not_to be_nullable
    end
  end

  # Although these tests are for a ComplexType method, they're collected here
  # because they're specific to the Typedef library. They'll eventually get
  # deprecated along with the ComplexType library itself.
  describe 'ComplexType#to_typedef_type' do
    it 'handles complex types with hashes' do
      complex_type = Solargraph::ComplexType.parse('Hash{String => Integer}')
      expect(complex_type.to_typedef_type.to_s).to eq('Hash[String, Integer]')
    end

    it 'handles complex types with hashes and non-hash parameters' do
      complex_type = Solargraph::ComplexType.parse('Hash<String, Integer>')
      expect(complex_type.to_typedef_type.to_s).to eq('Hash[String, Integer]')
    end

    it 'handles complex types with inline hashes' do
      complex_type = Solargraph::ComplexType.parse('Array<undefined>, Hash{String => undefined}, String, Integer')
      expect(complex_type.to_typedef_type.to_s).to eq('Array[undefined] | Hash[String, undefined] | String | Integer')
    end

    it 'handles complex types with inline hashes and non-hash parameters' do
      complex_type = Solargraph::ComplexType.parse('Array<undefined>, Hash<String, undefined>, String, Integer')
      expect(complex_type.to_typedef_type.to_s).to eq('Array[undefined] | Hash[String, undefined] | String | Integer')
    end
  end
end
