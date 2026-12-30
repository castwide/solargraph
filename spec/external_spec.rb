# frozen_string_literal: true

describe Solargraph::External do
  let(:directory) { File.join('spec', 'fixtures', 'external_bundled_gem') }
  let(:requires) { ['backport', 'gem/with/yard/macros', 'reverse_markdown', 'addressable'] }
  let(:external) { described_class.new(directory, requires) }

  context 'with uncached sources' do
    let(:metagem) { Solargraph::Metagem.from_specification(Gem::Specification.find_by_name('backport')) }

    it 'tracks and updates unloaded gems' do
      Solargraph::Collection::Gem.uncache(metagem)
      expect(external.unloaded_gems.map(&:name)).to include('backport')
      Solargraph::Collection::Gem.load(metagem)
      expect(external.update(requires)).to be(true)
      expect(external.unloaded_gems.map(&:name)).not_to include('backport')
      expect(external.loaded_gems.map(&:name)).to include('backport')
    end
  end

  context 'with cached sources' do
    before(:all) do # rubocop:disable RSpec/BeforeAfterAll
      %w[backport reverse_markdown nokogiri].each do |name|
        metagem = Solargraph::Metagem.from_specification(Gem::Specification.find_by_name(name))
        Solargraph::Collection::Gem.load(metagem) unless Solargraph::Collection::Gem.cached?(metagem)
      end
    end

    it 'loads bundled gems' do
      gem_names = external.loaded_gems.map(&:name)
      expect(gem_names).to include('backport')
      expect(gem_names).to include('gem-with-yard-macros')
      expect(gem_names).to include('reverse_markdown')
    end

    it 'loads pins from system sources' do
      paths = external.pins.map(&:path)
      expect(paths).to include('Backport')
      expect(paths).to include('Backport::Server')
      expect(paths).to include('Backport.prepare_stdio_server')
    end

    it 'loads pins from path sources' do
      pins = external.pins.select { |pin| pin.path&.start_with?('Gem::With::Yard::Macros') }
      expect(pins.length).to be_positive
    end

    it 'loads gems from transitive dependencies' do
      # nokogiri is a transitive dependency of reverse_markdown
      expect(external.loaded_gems.map(&:name)).to include('nokogiri')
    end
  end

  context 'with RBS collection' do
    let(:directory) { File.join('spec', 'fixtures', 'rbs_collection') }
    let(:requires) { ['addressable'] }

    it 'combines gem_rbs_collection pins' do
      external.unloaded_gems.each { |metagem| Solargraph::Collection::Gem.load(metagem) }
      external.update(requires)
      pin = external.pins.find { |pin| pin.path == 'Addressable::URI.parse' }
      expect(pin).to be_a(Solargraph::Pin::Method)
    end
  end

  it 'loads extra gem names and tracks unfound ones' do
    metagem = Solargraph::Metagem.from_specification(Gem::Specification.find_by_name('backport'))
    Solargraph::Collection::Gem.load(metagem)

    external = described_class.new(directory, [], %w[backport not_a_valid_gem])
    expect(external.loaded_gems.map(&:name)).to include('backport')
    expect(external.unfound_gem_names).to eq(['not_a_valid_gem'])
  end

  it 'tracks unresolved requires' do
    external = described_class.new(directory, ['not_a_valid_path'])
    expect(external.unresolved_requires).to eq(['not_a_valid_path'])
  end

  it 'imports all gems when bundler/require is required' do
    %w[backport reverse_markdown].each do |gem|
      metagem = Solargraph::Metagem.from_specification(Gem::Specification.find_by_name(gem))
      Solargraph::Collection::Gem.load(metagem)
    end

    external = described_class.new(directory, ['bundler/require'])
    gem_names = external.loaded_gems.map(&:name)
    expect(gem_names).to include('backport')
    expect(gem_names).to include('gem-with-yard-macros')
    expect(gem_names).to include('reverse_markdown')
  end

  it 'ignores duplicate gems' do
    external = described_class.new(directory, ['backport', 'backport/version'])
    backport_method_pins = external.pins.select { |pin| pin.path == 'Backport.prepare_stdio_server' }
    expect(backport_method_pins).to be_one
  end

  it 'loads stdlib paths' do
    external = described_class.new(directory, ['net/http'])
    pin_paths = external.pins.map(&:path)
    expect(pin_paths).to include('Net::HTTP')
  end

  context 'with a default gem whose signatures are in stdlib RBS' do
    let(:directory) { Dir.pwd }

    it 'types the gem methods from the stdlib signatures' do
      metagem = Solargraph::Metagem.from_specification(Gem::Specification.find_by_name('benchmark'))
      Solargraph::Collection::Gem.load(metagem)
      external = described_class.new(directory, ['benchmark'], ['benchmark'])
      pins = external.pins.select { |pin| pin.path == 'Benchmark::Tms#real' }
      expect(pins.map { |pin| pin.return_type.to_s }.uniq).to eq(['Float'])
    end
  end
end
