# frozen_string_literal: true

describe Solargraph::Typedef::Token do
  it 'does not resolve unreserved names' do
    token = described_class.new('test')
    expect(token).not_to be_resolved
  end

  it 'resolves undefined' do
    token = described_class.new('undefined')
    expect(token).to be_resolved
  end

  it 'resolves nil' do
    token = described_class.new('nil')
    expect(token).to be_resolved
  end

  describe '#expand' do
    let(:token) { described_class.new('self') }

    it 'expands self bound to a bare Class type to undefined' do
      type = Solargraph::ComplexType.parse('Class').items.first.to_typedef_typeset
      expect(type).to be_a(Solargraph::Typedef::Type)
      expect(token.expand({ 'self' => type }).to_s).to eq('undefined')
    end

    it 'expands self bound to a bare Module type to undefined' do
      type = Solargraph::ComplexType.parse('Module').items.first.to_typedef_typeset
      expect(token.expand({ 'self' => type }).to_s).to eq('undefined')
    end

    it 'expands self bound to a Class<String> type to String' do
      type = Solargraph::Typedef::Type.new('Class', 'String')
      expect(token.expand({ 'self' => type }).to_s).to eq('String')
    end

    it 'expands self bound to a typeset of Class<String> and Integer to String | Integer' do
      typeset = Solargraph::Typedef::Typeset.new(
        [Solargraph::Typedef::Type.new('Class', 'String'), Solargraph::Typedef::Type.new('Integer')]
      )
      expect(token.expand({ 'self' => typeset }).to_s).to eq('String | Integer')
    end

    it 'expands self bound to a type whose base is a typeset' do
      typeset = Solargraph::Typedef::Typeset.new(
        [Solargraph::Typedef::Type.new('Class', 'String'), Solargraph::Typedef::Type.new('Integer')]
      )
      type = Solargraph::Typedef::Type.new(typeset)
      expect(token.expand({ 'self' => type }).to_s).to eq('String | Integer')
    end

    it 'expands self bound to a path to that path' do
      unwrapped = token.expand({ 'self' => Solargraph::Typedef::Type.new('Class', 'String') })
      expect(unwrapped).to be_a(Solargraph::Typedef::Path)
      expect(token.expand({ 'self' => unwrapped }).to_s).to eq('String')
    end

    it 'expands self bound to a type parameter to that type' do
      type = Solargraph::ComplexType.parse('Array<Array<Integer>>').to_typedef_typeset
      param = type.params.first
      expect(param).to be_a(Solargraph::Typedef::Type)
      expect(token.expand({ 'self' => param }).to_s).to eq('Array[Integer]')
    end

    it 'expands self bound to an instance type to that type' do
      type = Solargraph::Typedef::Type.new('String')
      expect(token.expand({ 'self' => type }).to_s).to eq('String')
    end
  end
end
