# frozen_string_literal: true

# #qualify_parts hands each named part of a type to the block and
# rebuilds the type from the answers.
describe Solargraph::ComplexType do
  describe '#qualify_parts' do
    it 'rebuilds a union from what the block returns for each member' do
      type = described_class.parse('Foo', 'Bar')
      result = type.qualify_parts { |part| part.recreate(make_rooted: true) }
      expect(result.rooted_tags).to eq('::Foo, ::Bar')
    end

    it 'is nil when the block cannot resolve any one member' do
      type = described_class.parse('Foo', 'Bar')
      expect(type.qualify_parts { |part| part.name == 'Bar' ? nil : part }).to be_nil
    end

    it 'hands a single type to the block as itself' do
      type = described_class.parse('Foo').items.first
      expect(type.qualify_parts { |part| [part] }).to eq([type])
    end
  end
end
