# frozen_string_literal: true

require 'tmpdir'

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

  context 'with a plugin from a path source' do
    # A global convention makes mapping backport load backport again
    let(:convention) do
      Class.new(Solargraph::Convention::Base) do
        def global _doc_map
          Solargraph::Environ.new(requires: ['backport'])
        end
      end
    end
    let(:workspace) { Dir.mktmpdir }

    before do
      File.write(File.join(workspace, '.solargraph.yml'), "plugins:\n  - path-plugin\n")
      # Workspace::Config.new('') reads the working directory's .solargraph.yml
      working_config = Solargraph::Workspace::Config.new(workspace)
      config = instance_double(Solargraph::Workspace::Config, plugins: ['path-plugin'])
      plugin_spec = instance_double(Gem::Specification, name: 'path-plugin', full_gem_path: '/path-plugin',
                                                        spec_file: nil, source: 'source at `../path-plugin`',
                                                        version: Gem::Version.new('0.1.0'), require_paths: ['lib'],
                                                        runtime_dependencies: [])
      allow(Solargraph::Workspace::Config).to receive(:new).and_call_original
      allow(Solargraph::Workspace::Config).to receive(:new).with('').and_return(working_config)
      allow(Solargraph::Workspace::Config).to receive(:new).with(directory).and_return(config)
      allow(Gem::Specification).to receive(:find_by_name).and_call_original
      allow(Gem::Specification).to receive(:find_by_name).with('path-plugin').and_return(plugin_spec)
      Solargraph::Convention.register convention
    end

    after do
      Solargraph::Convention.unregister convention
      FileUtils.rm_rf workspace
    end

    it 'loads gems it cannot cache' do
      expect(external.unloaded_gems.map(&:name)).to be_empty
      expect(external.pins.map(&:path)).to include('Backport::Server')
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
end
