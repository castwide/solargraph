# frozen_string_literal: true

require 'fileutils'
require 'tmpdir'

describe Solargraph::Workspace do
  let(:workspace) { described_class.new(dir_path) }
  let(:dir_path)  { File.realpath(Dir.mktmpdir) }
  let(:file_path) { File.join(dir_path, 'file.rb') }

  before   { File.write(file_path, 'exit') }
  after    { FileUtils.remove_entry(dir_path) }

  it 'loads sources from a directory' do
    expect(workspace.filenames).to include(file_path)
    expect(workspace.has_file?(file_path)).to be(true)
  end

  it 'ignores non-Ruby files by default' do
    not_ruby = File.join(dir_path, 'not_ruby.txt')
    File.write not_ruby, 'text'

    expect(workspace.filenames).to include(file_path)
    expect(workspace.filenames).not_to include(not_ruby)
  end

  it 'does not merge non-workspace sources' do
    source = Solargraph::Source.load_string('exit', 'not_ruby.txt')
    workspace.merge source

    expect(workspace.filenames).not_to include(source.filename)
  end

  it 'updates sources' do
    original = workspace.source(file_path)
    updated = Solargraph::Source.load_string('puts "updated"', file_path)
    workspace.merge updated

    expect(workspace.filenames).to include(file_path)
    expect(workspace.source(file_path)).not_to eq(original)
    expect(workspace.source(file_path)).to eq(updated)
  end

  it 'removes deleted sources' do
    expect(workspace.filenames).to include(file_path)

    original = workspace.source(file_path)
    File.unlink file_path
    workspace.remove original.filename

    expect(workspace.filenames).not_to include(file_path)
  end

  it 'skips files it does not have permission to read' do
    unreadable = File.join(dir_path, 'unreadable.rb')
    File.write unreadable, 'exit'
    allow(Solargraph::Source).to receive(:load).and_call_original
    allow(Solargraph::Source).to receive(:load).with(unreadable).and_raise(Errno::EACCES)

    expect(workspace.filenames).to eq([file_path])
  end

  it 'raises an exception for workspace size limits' do
    config = instance_double(Solargraph::Workspace::Config,
                             calculated: Array.new(Solargraph::Workspace::Config::MAX_FILES + 1), max_files: Solargraph::Workspace::Config::MAX_FILES)

    expect do
      described_class.new('.', config)
    end.to raise_error(Solargraph::WorkspaceTooLargeError)
  end

  it 'allows for unlimited files in config' do
    gemspec_file = File.join(dir_path, 'test.gemspec')
    File.write(gemspec_file, '')
    calculated = Array.new(Solargraph::Workspace::Config::MAX_FILES + 1) { gemspec_file }
    # @todo Mock reveals tight coupling
    config = instance_double(Solargraph::Workspace::Config, calculated: calculated, max_files: 0, allow?: true,
                                                            require_paths: [], plugins: [])
    expect do
      described_class.new('.', config)
    end.not_to raise_error
  end

  it 'detects gemspecs in workspaces' do
    gemspec_file = File.join(dir_path, 'test.gemspec')
    File.write(gemspec_file, '')
    expect(workspace.gemspec?).to be(true)
    expect(workspace.gemspec_files).to eq([gemspec_file])
  end

  it 'generates default require path' do
    expect(workspace.require_paths).to eq([File.join(dir_path, 'lib')])
  end

  it 'generates require paths from gemspecs' do
    gemspec_file = File.join(dir_path, 'test.gemspec')
    File.write(gemspec_file, %(
      Gem::Specification.new do |s|
        s.files = []
        s.name = 'Workspace test'
        s.summary = 'A test of workspace gemspec processing'
        s.version = '0.0.1'
        s.require_paths = ['other_lib']
      end
    ))
    expect(workspace.require_paths).to eq([File.join(dir_path, 'other_lib')])
  end

  it 'rescues errors in gemspecs' do
    gemspec_file = File.join(dir_path, 'test.gemspec')
    File.write(gemspec_file, %(
      raise 'Error'
    ))
    expect(workspace.require_paths).to eq([File.join(dir_path, 'lib')])
  end

  it 'rescues syntax errors in gemspecs' do
    gemspec_file = File.join(dir_path, 'test.gemspec')
    File.write(gemspec_file, %(
      123.
    ))
    expect(workspace.require_paths).to eq([File.join(dir_path, 'lib')])
  end

  it 'detects locally required paths' do
    required_file = File.join(dir_path, 'lib', 'test.rb')
    Dir.mkdir(File.join(dir_path, 'lib'))
    File.write(required_file, 'exit')
    expect(workspace.would_require?('test')).to be(true)
    expect(workspace.would_require?('not_there')).to be(false)
  end

  it 'would not require directory paths' do
    FileUtils.mkdir_p(File.join(dir_path, 'lib', 'emptydir'))
    expect(workspace.would_require?('emptydir')).to be(false)
  end

  it 'uses configured require paths' do
    workspace = described_class.new('spec/fixtures/workspace')
    expect(workspace.require_paths).to eq([File.absolute_path('spec/fixtures/workspace/lib'),
                                           File.absolute_path('spec/fixtures/workspace/ext')])
  end

  it 'ignores gemspecs in excluded directories' do
    # vendor/**/* is excluded by default
    workspace = described_class.new('spec/fixtures/vendored')
    expect(workspace.require_paths).to eq([File.absolute_path('spec/fixtures/vendored/lib')])
  end

  it 'rescues errors loading files into sources' do
    config = instance_double(Solargraph::Workspace::Config, directory: './path',
                                                            calculated: ['./path/does_not_exist.rb'], max_files: 5000, require_paths: [], plugins: [])
    expect do
      described_class.new('./path', config)
    end.not_to raise_error
  end

  describe 'with a metagem' do
    let(:metagem) do
      Solargraph::Metagem.new(name: 'foo', full_path: File.absolute_path('spec/fixtures/workspace'), spec_file: nil,
                              source: 'source at spec/fixtures/workspace', version: '1.0.0',
                              require_paths: ['lib'], dependencies: ['activesupport'])
    end

    it 'derives available gem names from the gem and its dependencies' do
      expect(described_class.new(metagem: metagem).available_gem_names).to eq(%w[foo activesupport])
    end

    it 'loads no sources from the gem directory' do
      expect(described_class.new(metagem: metagem).filenames).to be_empty
    end
  end

  it 'has no available gem names for a directory' do
    expect(described_class.new('spec/fixtures/workspace').available_gem_names).to be_empty
  end

  it 'refuses to load path plugins' do
    allow(Solargraph.logger).to receive(:warn)
    config = instance_double(Solargraph::Workspace::Config, directory: './path',
                                                            calculated: ['./path/does_not_exist.rb'], max_files: 5000, require_paths: [], plugins: ['./../fixtures/pwn'])
    workspace = described_class.new('./path', config)
    expect(workspace.loaded_plugins).not_to include('./../fixtures/pwn')
    expect(Solargraph.logger).to have_received(:warn).with(/Refusing to load workspace plugin/)
  end
end
