# frozen_string_literal: true

describe Solargraph::Collection::Gem do
  let(:metagem) { Solargraph::Metagem.from_specification(Gem::Specification.find_by_name('backport')) }

  let(:convention) do
    Class.new(Solargraph::Convention::Base) do
      def local _source_map
        Solargraph::Environ.new(pins: [Solargraph::Pin::Namespace.new(name: 'LocalConventionExample')])
      end

      def global _doc_map
        Solargraph::Environ.new(pins: [Solargraph::Pin::Namespace.new(name: 'GlobalConventionExample')])
      end
    end
  end

  before { Solargraph::Convention.register convention }

  after { Solargraph::Convention.unregister convention }

  it 'includes pins that local conventions add to the gem source' do
    pins = described_class.new(metagem).pins
    expect(pins.map(&:path)).to include('LocalConventionExample')
  end

  it 'excludes pins from global conventions' do
    pins = described_class.new(metagem).pins
    expect(pins.map(&:path).grep('GlobalConventionExample')).to be_empty
  end
end
