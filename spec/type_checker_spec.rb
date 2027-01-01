# frozen_string_literal: true

require 'timeout'
require 'tmpdir'

describe Solargraph::TypeChecker do
  it 'does not raise errors checking unparsed sources' do
    expect do
      checker = described_class.load_string(%(
        foo{
      ))
      checker.problems
    end.not_to raise_error
  end

  it 'ignores tagged problems' do
    checker = described_class.load_string(%(
      NotAClass

      # @sg-ignore
      NotAClass
    ), nil, :strict)
    expect(checker.problems).to be_one
  end

  it 'uses caching in Solargraph::Chain to handle a degenerate case' do
    checker = described_class.load_string(%(
      def documentation
        @documentation = "a"
        @documentation += "b"
        @documentation += "c"
        @documentation += "d"
        @documentation += "e"
        @documentation += "f"
        @documentation += "g"
        @documentation += "h"
        @documentation += "i"
        @documentation += "j"
        @documentation += "k"
        @documentation.to_s
      end
    ), nil, :strict)
    timed_out = true
    Timeout.timeout(5) do # seconds
      checker.problems
      timed_out = false
    end
    expect(timed_out).to be false
  end

  context 'with a plugin installed from a path' do
    let(:workspace) { File.realpath(Dir.mktmpdir) }
    let(:app) { File.join(workspace, 'app.rb') }

    # Stands in for the plugin's convention, which requires a gem
    let(:convention) do
      Class.new(Solargraph::Convention::Base) do
        def global _doc_map
          Solargraph::Environ.new(requires: ['backport'])
        end
      end
    end

    let(:plugin_spec) do
      instance_double(Gem::Specification, name: 'path-plugin', full_gem_path: File.join(workspace, 'path-plugin'),
                                          spec_file: nil, source: 'source at `./path-plugin`',
                                          version: Gem::Version.new('0.1.0'), require_paths: ['lib'],
                                          runtime_dependencies: [])
    end

    before do
      File.write(File.join(workspace, '.solargraph.yml'), "plugins:\n  - path-plugin\n")
      File.write(app, "Backport::Machine.new\n")
      allow(Gem::Specification).to receive(:find_by_name).and_call_original
      allow(Gem::Specification).to receive(:find_by_name).with('path-plugin').and_return(plugin_spec)
      Solargraph::Convention.register convention
    end

    after do
      Solargraph::Convention.unregister convention
      FileUtils.rm_rf workspace
    end

    it 'resolves constants from gems' do
      problems = Dir.chdir(workspace) do
        api_map = Solargraph::ApiMap.load_with_cache(workspace, nil)
        described_class.new(app, api_map: api_map, level: :strong).problems
      end
      expect(problems.map(&:message)).to be_empty
    end
  end
end
