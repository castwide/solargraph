# frozen_string_literal: true

describe Solargraph::Typedef::Typeset do
  describe '.new' do
    it 'accepts multiple types' do
      type1 = Solargraph::Typedef::Type.new(Solargraph::Typedef.tokenize('Array'))
      type2 = Solargraph::Typedef::Type.new(Solargraph::Typedef.tokenize('String'))
      typeset = described_class.new([type1, type2])
      expect(typeset.to_s).to eq('Array | String')
    end

    it 'reduces to unique types' do
      type1 = Solargraph::Typedef::Type.new(Solargraph::Typedef.tokenize('Array'))
      type2 = Solargraph::Typedef::Type.new(Solargraph::Typedef.tokenize('String'))
      type3 = Solargraph::Typedef::Type.new(Solargraph::Typedef.tokenize('Array'))
      typeset = described_class.new([type1, type2, type3])
      expect(typeset.to_s).to eq('Array | String')
    end
  end

  describe '.union' do
    it 'returns the lone type' do
      type = Solargraph::Typedef::Type.new('String')
      expect(described_class.union([type, Solargraph::Typedef::Type.new('String')])).to be(type)
    end

    it 'returns Boolean for true and false' do
      union = described_class.union([Solargraph::Typedef::Type.new('true'), Solargraph::Typedef::Type.new('false')])
      expect(union).to be(Solargraph::Typedef::Typeset::BOOLEAN)
    end

    it 'returns a typeset for several types' do
      union = described_class.union([Solargraph::Typedef::Type.new('String'), Solargraph::Typedef::Type.new('Integer')])
      expect(union.to_s).to eq('String | Integer')
    end
  end

  it 'asserts it was not built with one member' do
    with_env_var('SOLARGRAPH_ASSERTS', 'on') do
      expect { described_class.new([Solargraph::Typedef::Type.new('String')]) }
        .to raise_error(RuntimeError, /Typeset built with the one member String/)
    end
  end

  describe '#to_complex_type' do
    it 'converts to complex types' do
      type1 = Solargraph::Typedef::Type.new(Solargraph::Typedef.tokenize('Array'))
      type2 = Solargraph::Typedef::Type.new(Solargraph::Typedef.tokenize('String'))
      typeset = described_class.new([type1, type2])
      complex_type = typeset.to_complex_type
      expect(complex_type).to be_a(Solargraph::ComplexType)
      expect(complex_type.to_s).to eq('Array, String')
    end
  end

  describe '#expand' do
    it 'expands all types' do
      type1 = Solargraph::ComplexType.parse('Array<generic<T>>').to_typedef_typeset
      type2 = Solargraph::ComplexType.parse('Set<generic<T>>').to_typedef_typeset
      typeset = described_class.new([type1, type2])
      named_values = { 'generic<T>' => 'String' }
      expanded = typeset.expand(named_values)
      expect(expanded.to_s).to eq('Array[String] | Set[String]')
    end

    it 'expands parameterized types' do
      # expanded = pin.proxy(pin.typedef_typeset.expand({ 'self' => receiver.namespace }).to_complex_type)

      selfset = Solargraph::ComplexType.parse('self').to_typedef_typeset
      typeset = Solargraph::ComplexType.parse('Class, Class<Beta>').to_typedef_typeset
      named_values = { 'self' => typeset.to_s }
      expanded = selfset.expand(named_values).to_complex_type
      expect(expanded.to_s).to eq('Class | Class[Beta]')
    end
  end

  describe '#nullable?' do
    it 'returns true with a nil return type' do
      complex_type = Solargraph::ComplexType.parse('String, nil')
      typeset = complex_type.to_typedef_typeset
      expect(typeset).to be_nullable
    end

    it 'returns false without a nil return type' do
      complex_type = Solargraph::ComplexType.parse('String')
      typeset = complex_type.to_typedef_typeset
      expect(typeset).not_to be_nullable
    end
  end

  # Although these tests are for a ComplexType method, they're collected here
  # because they're specific to the Typedef library. They'll eventually get
  # deprecated along with the ComplexType library itself.
  describe 'ComplexType#to_typedef_typeset' do
    # @param node [Solargraph::Typedef::Typeset, Solargraph::Typedef::Type, Solargraph::Typedef::Path,
    #   Solargraph::Typedef::Token]
    # @return [String]
    def shape node
      case node
      when Solargraph::Typedef::Typeset
        "Typeset { #{node.types.map { |member| shape(member) }.join(', ')} }"
      when Solargraph::Typedef::Type
        return shape(node.base) if node.params.empty?

        "#{shape(node.base)} [ #{node.params.map { |param| shape(param) }.join(', ')} ]"
      else
        node.to_s
      end
    end

    {
      'String' => 'String',
      'String, Integer' => 'Typeset { String, Integer }',
      'Array<String, Integer>' => 'Array [ Typeset { String, Integer } ]',
      'Array<Array<Integer>>' => 'Array [ Array [ Integer ] ]',
      'Array(String, Integer)' => 'Tuple [ String, Integer ]',
      'Hash{String => Integer}' => 'Hash [ String, Integer ]'
    }.each do |tag, expected|
      it "converts #{tag} to #{expected}" do
        expect(shape(Solargraph::ComplexType.parse(tag).to_typedef_typeset)).to eq(expected)
      end
    end

    it 'handles complex types with hashes' do
      complex_type = Solargraph::ComplexType.parse('Hash{String => Integer}')
      expect(complex_type.to_typedef_typeset.to_s).to eq('Hash[String, Integer]')
    end

    it 'handles complex types with hashes and non-hash parameters' do
      complex_type = Solargraph::ComplexType.parse('Hash<String, Integer>')
      expect(complex_type.to_typedef_typeset.to_s).to eq('Hash[String, Integer]')
    end

    it 'handles complex types with inline hashes' do
      complex_type = Solargraph::ComplexType.parse('Array<undefined>, Hash{String => undefined}, String, Integer')
      expect(complex_type.to_typedef_typeset.to_s).to eq('Array[undefined] | Hash[String, undefined] | String | Integer')
    end

    it 'handles complex types with inline hashes and non-hash parameters' do
      complex_type = Solargraph::ComplexType.parse('Array<undefined>, Hash<String, undefined>, String, Integer')
      expect(complex_type.to_typedef_typeset.to_s).to eq('Array[undefined] | Hash[String, undefined] | String | Integer')
    end
  end

  describe '#rooted?' do
    it 'is true when every member is rooted' do
      typeset = described_class.union(%w[::String ::Integer].map { |name| Solargraph::Typedef::Type.new(name) })
      expect(typeset).to be_rooted
    end

    it 'is false when a member is not rooted' do
      typeset = described_class.union(%w[::String Integer].map { |name| Solargraph::Typedef::Type.new(name) })
      expect(typeset).not_to be_rooted
    end
  end

  describe '#extract_generics' do
    it 'extracts generics from a single type' do
      typeset = Solargraph::ComplexType.parse('generic<T>, nil').to_typedef_typeset
      type = Solargraph::ComplexType.parse('String').to_typedef_typeset
      expect(typeset.extract_generics(type).transform_values(&:to_s)).to eq({ 'generic<T>' => 'String' })
    end
  end
end
