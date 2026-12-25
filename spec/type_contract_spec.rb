# frozen_string_literal: true

describe Solargraph::Type do
  # The contract is written as @!method directives, so read it the way
  # Solargraph reads any source file.
  let(:contract) do
    path = File.expand_path('../lib/solargraph/type.rb', __dir__)
    Solargraph::SourceMap.load(path).pins
                         .select { |pin| pin.is_a?(Solargraph::Pin::Method) && pin.path.start_with?('Solargraph::Type#') }
                         .map { |pin| pin.name.to_sym }
  end

  # Listed rather than found through ObjectSpace, which would also find
  # test doubles depending on load order. Type and Typedef::Typeset are
  # abstract.
  let(:implementations) do
    [Solargraph::Typedef::Concrete, Solargraph::Typedef::Union]
  end

  # Where a method comes from when no implementation defines it
  let(:fallback_owners) { [described_class, Object, Kernel, BasicObject] }

  it 'declares methods' do
    expect(contract).to include(:generic?, :nullable?)
  end

  it 'is implemented by every type class' do
    expect(implementations).to all(be < described_class)
  end

  it 'is defined by each implementation' do
    gaps = implementations.to_h do |klass|
      [klass, contract.reject do |name|
        klass.public_method_defined?(name) && !fallback_owners.include?(klass.instance_method(name).owner)
      end]
    end
    expect(gaps).to eq(implementations.to_h { |klass| [klass, []] })
  end

  it 'declares every public method the implementations share' do
    shared = implementations.map(&:public_instance_methods).reduce(:&) - Object.public_instance_methods
    expect(shared - contract).to be_empty
  end
end
