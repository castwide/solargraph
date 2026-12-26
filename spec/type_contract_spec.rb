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

  # Every subclass defined under lib/, so a new type class is checked
  # without being listed. Solargraph autoloads its classes, so every
  # constant under it loads first. Spec doubles load in an order that
  # varies by run, so classes defined elsewhere are left out.
  # Typedef::Typeset is abstract.
  let(:implementations) do
    modules = [Solargraph]
    modules.each do |mod|
      mod.constants.map { |name| mod.const_get(name) }
         .select { |value| value.is_a?(Module) && value.name&.start_with?('Solargraph') }
         .each { |value| modules.push(value) unless modules.include?(value) }
    end
    lib = File.expand_path('../lib/', __dir__)
    found = described_class.subclasses
    found.each { |klass| found.concat(klass.subclasses - found) }
    found.select { |klass| klass.name && Object.const_source_location(klass.name)&.first&.start_with?(lib) } -
      [Solargraph::Typedef::Typeset]
  end

  # Where a method comes from when no implementation defines it
  let(:fallback_owners) { [described_class, Object, Kernel, BasicObject] }

  it 'declares methods' do
    expect(contract).to include(:generic?, :nullable?)
  end

  it 'is implemented by every type class' do
    expect(implementations).to include(Solargraph::Typedef::Concrete, Solargraph::Typedef::Union)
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
