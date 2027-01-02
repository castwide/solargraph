# frozen_string_literal: true

require 'tmpdir'

describe Solargraph::Diagnostics::RubocopHelpers do
  context 'with custom version' do
    around do |example|
      old_gem_path = Gem.paths.path
      custom_gem_path = File.absolute_path('spec/fixtures/rubocop-custom-version').gsub('\\', '/')
      # Remove a post_reset hook set by bundler to restore cached specs
      # Source: https://github.com/ruby/ruby/blob/master/lib/bundler/rubygems_integration.rb#L487-L489
      old_post_reset_hooks = Gem.post_reset_hooks.dup
      Gem.post_reset_hooks.clear
      Gem.paths = { 'GEM_PATH' => [custom_gem_path, *old_gem_path].join(Gem.path_separator) }
      example.run
      old_post_reset_hooks.each(&Gem.post_reset_hooks.method(:<<))
      Gem.paths = { 'GEM_PATH' => old_gem_path.join(Gem.path_separator) }
      # Cleanup loaded classes from custom gem path
      $LOAD_PATH.delete_if { |path| path[custom_gem_path] }
      Object.send(:remove_const, 'RuboCop')
    end

    let(:custom_version) { '0.0.0' }

    it 'requires the specified version of rubocop' do
      input = custom_version
      described_class.require_rubocop(input)
      output = RuboCop::Version::STRING
      expect(output).to eq(custom_version)
    end
  end

  context 'with real version' do
    let(:default_version) { Gem::Specification.find_by_name('rubocop').full_gem_path[/[^-]+$/] }

    it 'requires the default version of rubocop' do
      input = nil
      described_class.require_rubocop(input)
      output = RuboCop::Version::STRING
      expect(output).to eq(default_version)
    end
  end

  context 'with an uninstalled version' do
    it 'names the versions that are installed' do
      expect { described_class.require_rubocop('99.99.99') }
        .to raise_error(Solargraph::InvalidRubocopVersionError,
                        /could not find 'rubocop' \(= 99\.99\.99\) - did find: \[\d+\.\d+\.\d+\]/)
    end
  end

  it 'converts lower-case drive letters to upper-case' do
    input = 'c:/one/two'
    output = described_class.fix_drive_letter(input)
    expect(output).to eq('C:/one/two')
  end

  it 'ignores paths without drive letters' do
    input = 'one/two'
    output = described_class.fix_drive_letter(input)
    expect(output).to eq('one/two')
  end

  describe '.trusted_workspace?' do
    around do |example|
      old_trust = described_class.trusted_workspace
      old_env = ENV.fetch('SOLARGRAPH_TRUSTED_WORKSPACE', nil)
      old_global = ENV.fetch('SOLARGRAPH_GLOBAL_CONFIG', nil)
      example.run
      described_class.trusted_workspace = old_trust
      old_env.nil? ? ENV.delete('SOLARGRAPH_TRUSTED_WORKSPACE') : ENV['SOLARGRAPH_TRUSTED_WORKSPACE'] = old_env
      old_global.nil? ? ENV.delete('SOLARGRAPH_GLOBAL_CONFIG') : ENV['SOLARGRAPH_GLOBAL_CONFIG'] = old_global
    end

    it 'is false by default' do
      ENV.delete('SOLARGRAPH_TRUSTED_WORKSPACE')
      ENV.delete('SOLARGRAPH_GLOBAL_CONFIG')
      expect(described_class.trusted_workspace?).to be(false)
    end

    it 'is true when explicitly set' do
      described_class.trusted_workspace = true
      expect(described_class.trusted_workspace?).to be(true)
    end

    it 'is true when the environment variable is set' do
      ENV['SOLARGRAPH_TRUSTED_WORKSPACE'] = 'true'
      expect(described_class.trusted_workspace?).to be(true)
    end

    it 'is true when the global config trusts RuboCop' do
      Dir.mktmpdir do |dir|
        config = File.join(dir, 'config.yml')
        File.write config, "rubocop:\n  trusted: true\n"
        ENV['SOLARGRAPH_GLOBAL_CONFIG'] = config
        expect(described_class.trusted_workspace?).to be(true)
      end
    end

    it 'is false when the global config does not trust RuboCop' do
      Dir.mktmpdir do |dir|
        config = File.join(dir, 'config.yml')
        File.write config, "reporters:\n  - require_not_found\n"
        ENV['SOLARGRAPH_GLOBAL_CONFIG'] = config
        expect(described_class.trusted_workspace?).to be(false)
      end
    end

    it 'is false when the global config is invalid' do
      Dir.mktmpdir do |dir|
        config = File.join(dir, 'config.yml')
        File.write config, '-' * 50
        ENV['SOLARGRAPH_GLOBAL_CONFIG'] = config
        expect(described_class.trusted_workspace?).to be(false)
      end
    end
  end
end
