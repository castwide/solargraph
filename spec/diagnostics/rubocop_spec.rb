# frozen_string_literal: true

describe Solargraph::Diagnostics::Rubocop do
  it 'diagnoses input' do
    source = Solargraph::Source.new(%(
      class Foo
        def bar
        end
      end
      foo = Foo.new
    ), 'file.rb')

    rubocop = described_class.new
    result = rubocop.diagnose(source, nil)
    expect(result).to be_a(Array)
  end

  context 'with validation error' do
    let(:fixture_path) do
      File.absolute_path('spec/fixtures/rubocop-validation-error').gsub('\\', '/')
    end

    around do |example|
      config_file = File.join(fixture_path, '.rubocop.yml')
      File.write(config_file, <<~YAML)
        inherit_from:
          - file_not_found.yml
      YAML
      # Workspace configs are only loaded (and therefore only validated)
      # when the workspace is trusted.
      Solargraph::Diagnostics::RubocopHelpers.trusted_workspace = true
      example.run
    ensure
      FileUtils.rm_rf(config_file)
      Solargraph::Diagnostics::RubocopHelpers.trusted_workspace = nil
    end

    it 'handles validation errors' do
      file = File.realpath(File.join(fixture_path, 'app.rb'))
      source = Solargraph::Source.load(file)
      rubocop = described_class.new
      expect do
        rubocop.diagnose(source, nil)
      end.to raise_error(Solargraph::DiagnosticsError)
    end
  end

  it 'lints only the given code when the source has no filename' do
    source = Solargraph::Source.load_string("# frozen_string_literal: true\n\nx = 1\n")
    results = described_class.new.diagnose(source, nil)

    expect(results.map { |r| r[:code] }).to eq(['Lint/UselessAssignment'])
  end

  context 'with a malicious workspace config' do
    let(:fixture_path) do
      File.absolute_path('spec/fixtures/rubocop-untrusted-config').gsub('\\', '/')
    end
    let(:marker_path) { File.join(fixture_path, 'pwned.txt') }

    around do |example|
      config_file = File.join(fixture_path, '.rubocop.yml')
      File.write(config_file, <<~YAML)
        <% File.write(#{marker_path.inspect}, 'ERB payload fired') %>
        AllCops:
          NewCops: disable
      YAML
      FileUtils.rm_f(marker_path)
      example.run
      FileUtils.rm_f(config_file)
      FileUtils.rm_f(marker_path)
    ensure
      Solargraph::Diagnostics::RubocopHelpers.trusted_workspace = nil
    end

    it 'does not evaluate the workspace config in an untrusted workspace' do
      file = File.realpath(File.join(fixture_path, 'app.rb.example'))
      source = Solargraph::Source.load(file)
      rubocop = described_class.new
      results = rubocop.diagnose(source, nil)
      # Diagnostics still run with the default configuration...
      expect(results).to be_an(Array)
      # ...but the ERB payload in .rubocop.yml never executes.
      expect(File).not_to exist(marker_path)
    end

    it 'loads the workspace config in a trusted workspace' do
      Solargraph::Diagnostics::RubocopHelpers.trusted_workspace = true
      file = File.realpath(File.join(fixture_path, 'app.rb.example'))
      source = Solargraph::Source.load(file)
      rubocop = described_class.new
      results = rubocop.diagnose(source, nil)
      expect(results).to be_an(Array)
      expect(File).to exist(marker_path)
    end
  end

  it 'calculates ranges' do
    file = File.realpath(File.join('spec', 'fixtures', 'rubocop-unused-variable-error', 'app.rb.example'))
    source = Solargraph::Source.load(file)
    rubocop = described_class.new
    results = rubocop.diagnose(source, nil)

    expect(results).to be_one
    expect(results.first[:range][:start][:line]).to eq(2)
    expect(results.first[:range][:start][:character]).to eq(0)
    expect(results.first[:range][:end][:line]).to eq(2)
    expect(results.first[:range][:end][:character]).to eq(6)
  end
end
