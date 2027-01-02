# frozen_string_literal: true

describe Solargraph::Plugin do
  context 'with a registered plugin that raises' do
    let(:failing_plugin) do
      Class.new(Solargraph::Plugin::Base) do
        def addon
          raise 'failing plugin'
        end
      end
    end

    before do
      described_class.register failing_plugin
    end

    after do
      described_class.unregister failing_plugin
    end

    it 'applies the other plugins' do
      source = Solargraph::Source.load_string(%(
        class Example
          # @!macro [attach] example_method
          #   @!method $1_one
          def self.example_method(name); end

          example_method :foo
        end
      ), 'test.rb')
      api_map = Solargraph::ApiMap.new.map(source)
      expect(api_map.get_path_pins('Example#foo_one')).to be_one
    end
  end
end
