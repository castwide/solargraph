# frozen_string_literal: true

require 'tmpdir'
require 'open3'

describe Solargraph::Shell do
  let(:shell) { described_class.new }

  let(:temp_dir) { Dir.mktmpdir }

  before do
    File.open(File.join(temp_dir, 'Gemfile'), 'w') do |file|
      file.puts "source 'https://rubygems.org'"
      file.puts "gem 'solargraph', path: '#{File.expand_path('..', __dir__)}'"
    end
    output, status = Open3.capture2e('bundle install', chdir: temp_dir)
    raise "Failure installing bundle: #{output}" unless status.success?
  end

  # @type cmd [Array<String>]
  # @return [String]
  def bundle_exec(*cmd)
    # run the command in the temporary directory with bundle exec
    output, status = Open3.capture2e("bundle exec #{cmd.join(' ')}", chdir: temp_dir)
    expect(status.success?).to be(true), "Command failed: #{output}"
    output
  end

  after do
    # remove the temporary directory after the tests
    FileUtils.rm_rf(temp_dir)
  end

  describe '--version' do
    let(:output) { bundle_exec('solargraph', '--version') }

    it 'returns output' do
      expect(output).not_to be_empty
    end

    it 'returns a version when run' do
      expect(output).to eq("#{Solargraph::VERSION}\n")
    end
  end

  describe 'uncache' do
    it 'uncaches without erroring out' do
      skip 'WIP'
      output = capture_stdout do
        shell.uncache('backport')
      end

      expect(output).to include('Clearing pin cache in')
    end

    it 'uncaches stdlib without erroring out' do
      skip 'WIP'
      expect { shell.uncache('stdlib') }.not_to raise_error
    end

    it 'uncaches core without erroring out' do
      skip 'WIP'
      expect { shell.uncache('core') }.not_to raise_error
    end
  end

  describe 'scan' do
    context 'with mocked dependencies' do
      let(:api_map) { instance_double(Solargraph::ApiMap) }

      before do
        allow(Solargraph::ApiMap).to receive(:load_with_cache).and_return(api_map)
      end

      it 'scans without erroring out' do
        allow(api_map).to receive(:pins).and_return([])
        output = capture_stdout do
          shell.options = { directory: 'spec/fixtures/workspace' }
          shell.scan
        end

        expect(output).to include('Scanned ').and include(' seconds.')
      end
    end
  end

  describe 'typecheck' do
    context 'with mocked dependencies' do
      let(:type_checker) { instance_double(Solargraph::TypeChecker) }
      let(:api_map) { instance_double(Solargraph::ApiMap) }

      before do
        allow(Solargraph::ApiMap).to receive(:load_with_cache).and_return(api_map)
        allow(api_map).to receive(:catalog_live)
        allow(Solargraph::TypeChecker).to receive(:new).and_return(type_checker)
        allow(type_checker).to receive(:problems).and_return([])
      end

      it 'typechecks without erroring out' do
        output = capture_stdout do
          shell.options = { level: 'normal', directory: '.' }
          shell.typecheck('Gemfile')
        end

        expect(output).to include('Typecheck finished in')
      end
    end

    context 'with a Gemfile, Rakefile and rake task file' do
      let(:workspace_dir) { Dir.mktmpdir }

      let(:output) do
        capture_stdout do
          shell.options = { level: 'strong', directory: workspace_dir }
          shell.typecheck
        rescue SystemExit
          nil
        end
      end

      before do
        FileUtils.mkdir_p File.join(workspace_dir, 'lib')
        FileUtils.mkdir_p File.join(workspace_dir, 'rakelib')
        File.write File.join(workspace_dir, '.solargraph.yml'),
                   "include:\n  - Gemfile\n  - Rakefile\n  - rakelib/*.rake\n  - lib/*.rb\n"
        File.write File.join(workspace_dir, 'Gemfile'), "source 'https://rubygems.org'\ngem 'rake'\n"
        File.write File.join(workspace_dir, 'Rakefile'), "desc 'Say hi'\ntask :hi\n"
        File.write File.join(workspace_dir, 'rakelib', 'hi.rake'), "desc 'Say hi'\ntask :hi\n"
        File.write File.join(workspace_dir, 'lib', 'plain.rb'), "gem 'x'\ndesc 'y'\n"
      end

      after do
        FileUtils.rm_rf(workspace_dir)
      end

      it 'resolves the Bundler and Rake DSLs in their own files' do
        expect(output).not_to include('Gemfile:', 'Rakefile:', 'hi.rake:')
      end

      it 'keeps the Bundler and Rake DSLs out of other files' do
        expect(output).to include('plain.rb:1: Unresolved call to gem', 'plain.rb:2: Unresolved call to desc')
      end
    end

    context 'with a gem that extends the top-level object' do
      let(:workspace_dir) { Dir.mktmpdir }

      let(:gem_dir) { Dir.mktmpdir }

      let(:output) do
        capture_stdout do
          shell.options = { level: 'strong', directory: workspace_dir }
          shell.typecheck
        rescue SystemExit
          nil
        end
      end

      before do
        FileUtils.mkdir_p File.join(gem_dir, 'lib')
        File.write File.join(gem_dir, 'helpers.gemspec'), <<~GEMSPEC
          Gem::Specification.new do |s|
            s.name = 'helpers'
            s.version = '0.1.0'
            s.summary = 'Helpers'
            s.authors = ['Solargraph']
            s.files = ['lib/helpers.rb']
          end
        GEMSPEC
        File.write File.join(gem_dir, 'lib', 'helpers.rb'), <<~RUBY
          module Helpers
            # @param name [String]
            def group name; end

            # @param name [String]
            def task name; end
          end

          extend Helpers
        RUBY
        FileUtils.mkdir_p File.join(workspace_dir, 'lib')
        File.write File.join(workspace_dir, '.solargraph.yml'), "include:\n  - Gemfile\n  - Rakefile\n  - lib/*.rb\n"
        File.write File.join(workspace_dir, 'Gemfile'),
                   "gem 'rake'\ngem 'helpers', path: '#{gem_dir}'\ngroup :test do\nend\n"
        File.write File.join(workspace_dir, 'Rakefile'), "task :hi\n"
        File.write File.join(workspace_dir, 'lib', 'app.rb'), "require 'helpers'\n"
        install_output, status = Bundler.with_unbundled_env do
          Open3.capture2e('bundle install --local', chdir: workspace_dir)
        end
        raise "Failure installing bundle: #{install_output}" unless status.success?
      end

      after do
        FileUtils.rm_rf(workspace_dir)
        FileUtils.rm_rf(gem_dir)
      end

      it 'resolves the Bundler and Rake DSLs ahead of the extended methods' do
        expect(output).not_to include('Gemfile:', 'Rakefile:')
      end
    end
  end

  describe 'gems' do
    context 'without mocked ApiMap' do
      it 'complains when gem does not exist' do
        skip 'WIP'
        output = capture_both do
          shell.gems('nonexistentgem')
        end

        expect(output).to include("Gem 'nonexistentgem' not found")
      end

      it 'caches core without erroring out' do
        skip 'WIP'
        capture_both do
          shell.uncache('core')
        end

        expect { shell.cache('core') }.not_to raise_error
      end

      it 'gives sensible error for gem that does not exist' do
        skip 'WIP'
        output = capture_both do
          shell.gems('solargraph123')
        end

        expect(output).to include("Gem 'solargraph123' not found")
      end
    end
  end

  describe 'cache' do
    it 'caches a stdlib gem without erroring out' do
      skip 'WIP'
      expect { shell.cache('stringio') }.not_to raise_error
    end

    context 'when gem does not exist' do
      subject(:call) { shell.cache('nonexistentgem8675309') }

      it 'gives a good error message' do
        # capture stderr output
        expect { call }.to output(/not found/).to_stderr
      end
    end
  end

  # @type cmd [Array<String>]
  # @return [String]
  def bundle_exec(*cmd)
    # run the command in the temporary directory with bundle exec
    Bundler.with_unbundled_env do
      output, status = Open3.capture2e("bundle exec #{cmd.join(' ')}")
      expect(status.success?).to be(true), "Command failed: #{output}"
      output
    end
  end

  describe 'pin on a class' do
    let(:api_map) { instance_double(Solargraph::ApiMap) }
    let(:string_pin) { instance_double(Solargraph::Pin::Namespace, name: 'String') }

    before do
      allow(Solargraph::ApiMap).to receive(:load_with_cache).and_return(api_map)
      allow(Solargraph::Pin::Namespace).to receive(:===).with(string_pin).and_return(true)
      allow(string_pin).to receive(:return_type).and_return(Solargraph::ComplexType.parse('String'))
      allow(api_map).to receive(:get_path_pins).with('String').and_return([string_pin])
    end

    context 'with --references option' do
      let(:object_pin) { instance_double(Solargraph::Pin::Namespace, name: 'Object') }

      before do
        allow(Solargraph::Pin::Namespace).to receive(:===).with(object_pin).and_return(true)
        allow(api_map).to receive(:qualify_superclass).with('String').and_return('Object')
        allow(api_map).to receive(:get_path_pins).with('Object').and_return([object_pin])
      end

      it 'prints a pin with info' do
        out = capture_both do
          shell.options = { references: true }
          shell.pin('String')
        end
        expect(out).to include('# Superclass:')
      end
    end
  end

  describe 'pin on a method' do
    let(:api_map) { instance_double(Solargraph::ApiMap) }
    let(:to_s_pin) { instance_double(Solargraph::Pin::Method, return_type: Solargraph::ComplexType.parse('String')) }

    before do
      allow(Solargraph::Pin::Method).to receive(:===).with(to_s_pin).and_return(true)
      allow(Solargraph::ApiMap).to receive(:load_with_cache).and_return(api_map)
      allow(api_map).to receive(:get_path_pins).with('String#to_s').and_return([to_s_pin])
    end

    context 'with no options' do
      it 'prints a pin' do
        allow(to_s_pin).to receive(:inspect).and_return('pin inspect result')

        out = capture_both { shell.pin('String#to_s') }

        expect(out).to eq("pin inspect result\n")
      end
    end

    context 'with --rbs option' do
      it 'prints a pin with RBS type' do
        allow(to_s_pin).to receive(:to_rbs).and_return('pin RBS result')

        out = capture_both do
          shell.options = { rbs: true }
          shell.pin('String#to_s')
        end
        expect(out).to eq("pin RBS result\n")
      end
    end

    context 'with --stack option' do
      it 'prints a pin using stack results' do
        allow(to_s_pin).to receive(:to_rbs).and_return('pin RBS result')

        allow(api_map).to receive(:get_method_stack).and_return([to_s_pin])
        capture_both do
          shell.options = { stack: true }
          shell.pin('String#to_s')
        end
        expect(api_map).to have_received(:get_method_stack).with('String', 'to_s', scope: :instance)
      end

      it 'prints a static pin using stack results' do
        # allow(to_s_pin).to receive(:to_rbs).and_return('pin RBS result')
        string_new_pin = instance_double(Solargraph::Pin::Method, return_type: Solargraph::ComplexType.parse('String'))

        allow(api_map).to receive(:get_method_stack).with('String', 'new', scope: :class).and_return([string_new_pin])
        allow(Solargraph::Pin::Method).to receive(:===).with(string_new_pin).and_return(true)
        allow(api_map).to receive(:get_path_pins).with('String.new').and_return([string_new_pin])
        capture_both do
          shell.options = { stack: true }
          shell.pin('String.new')
        end
        expect(api_map).to have_received(:get_method_stack).with('String', 'new', scope: :class)
      end
    end

    context 'with --typify option' do
      it 'prints a pin with typify type' do
        allow(to_s_pin).to receive(:typify).and_return(Solargraph::ComplexType.parse('::String'))

        out = capture_both do
          shell.options = { typify: true }
          shell.pin('String#to_s')
        end
        expect(out).to eq("::String\n")
      end
    end

    context 'with --typify --rbs options' do
      it 'prints a pin with typify type' do
        allow(to_s_pin).to receive(:typify).and_return(Solargraph::ComplexType.parse('::String'))

        out = capture_both do
          shell.options = { typify: true, rbs: true }
          shell.pin('String#to_s')
        end
        expect(out).to eq("::String\n")
      end
    end

    context 'with no pin' do
      it 'prints error' do
        allow(api_map).to receive(:get_path_pins).with('Not#found').and_return([])
        allow(Solargraph::Pin::Method).to receive(:===).with(nil).and_return(false)

        out = capture_both do
          shell.options = {}
          shell.pin('Not#found')
        rescue SystemExit
          # Ignore the SystemExit raised by the shell when no pin is found
        end
        expect(out).to include("Pin not found for path 'Not#found'")
      end
    end
  end

  context 'with unbundled environments' do
    let!(:command_path) { File.realpath(File.join('spec', 'fixtures', 'shim.rb')) }
    let!(:unbundled_env) { Bundler.unbundled_env.merge({ 'BUNDLE_GEMFILE' => nil }) }

    describe '#cache' do
      it 'succeeds' do
        skip 'WIP'
        Dir.mktmpdir do |tmpdir|
          File.write(File.join(tmpdir, 'test.rb'), 'foo')
          _o, e, s = Open3.capture3(unbundled_env, 'ruby', command_path, 'cache', 'rspec', chdir: tmpdir)
          expect(s).to be_success, "expected success, got error with message #{e.inspect}"
        end
      end
    end

    describe '#gems' do
      it 'succeeds' do
        skip 'WIP'
        Dir.mktmpdir do |tmpdir|
          File.write(File.join(tmpdir, 'test.rb'), 'foo')
          _o, e, s = Open3.capture3(unbundled_env, 'ruby', command_path, 'gems', 'rspec', chdir: tmpdir)
          expect(s).to be_success, "expected success, got error with message #{e.inspect}"
        end
      end
    end

  describe 'rbs' do
    let(:api_map) { instance_double(Solargraph::ApiMap) }

    before do
      allow(shell).to receive(:`)
      allow(Solargraph::ApiMap).to receive(:load).and_return(api_map)
      allow(api_map).to receive(:source_maps).and_return(source_maps)
    end

    context 'without inference' do
      let(:source_maps) { [] }

      it 'invokes sord' do
        capture_both do
          shell.options = { filename: 'foo.rbs' }
          shell.rbs
        end
        expect(shell)
          .to have_received(:`)
          .with("sord #{Dir.pwd}/sig/foo.rbs --rbs --no-regenerate")
      end
    end

    context 'with inference' do
      let(:source_maps) { [source_map] }
      let(:source_map) { instance_double(Solargraph::SourceMap) }
      let(:pin) do
        instance_double(Solargraph::Pin::Method,
                        namespace: 'My::Namespace', path: 'My::Namespace#foo',
                        visibility: :public,
                        parameters: [],
                        scope: :instance,
                        location: nil,
                        name: 'foo',
                        class: Solargraph::Pin::Method,
                        return_type: Solargraph::ComplexType::UNDEFINED)
      end

      it 'infers unknown types on pins' do
        allow(source_map).to receive(:pins).and_return([pin])
        allow(pin).to receive_messages(typify: Solargraph::ComplexType.parse('String'),
                                       docstring: YARD::Docstring.new(''), macros: [])
        allow(pin).to receive(:code_object).and_return(nil)
        capture_both do
          shell.options = { filename: 'foo.rbs', inference: true }
          shell.rbs
        end
        expect(pin).to have_received(:typify)
      end
    end
  end
  end
end
