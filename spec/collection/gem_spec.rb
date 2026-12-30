# frozen_string_literal: true

require 'tmpdir'

describe Solargraph::Collection::Gem do
  let(:gem_dir) { Dir.mktmpdir }
  let(:metagem) do
    Solargraph::Metagem.new(name: 'leaky', full_path: gem_dir, spec_file: nil, source: 'test',
                            version: '0.0.1', dependencies: [], require_paths: ['lib'])
  end

  after { FileUtils.rm_rf gem_dir }

  # @param code [String]
  # @return [Array<Solargraph::Pin::Base>]
  def gem_pins code
    FileUtils.mkdir_p File.join(gem_dir, 'lib')
    File.write File.join(gem_dir, 'lib', 'leaky.rb'), code
    described_class.new(metagem).pins
  end

  describe '#pins without YARD' do
    # A copy of an overridden pin from outside the gem lands in this gem's
    # cache; the next gem's cache then holds two, and so on.
    it 'leaves out a pin from outside the gem that a source override targets' do
      pins = gem_pins(<<~RUBY)
        # @!override String#upcase
        #   @return [Symbol]
        module Leaky
          def self.go; end
        end
      RUBY

      expect(pins.map(&:path)).to include('Leaky', 'Leaky.go')
      expect(pins.map(&:path)).not_to include('String#upcase')
    end

    it 'keeps the override pin for a pin from outside the gem' do
      pins = gem_pins(<<~RUBY)
        # @!override String#upcase
        #   @return [Symbol]
        module Leaky
        end
      RUBY

      expect(pins.grep(Solargraph::Pin::Reference::Override).map(&:name).count('String#upcase')).to eq(1)
    end

    it 'keeps one pin for a method of the gem that a source override targets' do
      pins = gem_pins(<<~RUBY)
        # @!override Leaky.go
        #   @return [Symbol]
        module Leaky
          # @return [String]
          def self.go; end
        end
      RUBY

      expect(pins.select { |pin| pin.is_a?(Solargraph::Pin::Method) && pin.path == 'Leaky.go' }.length).to eq(1)
    end
  end
end
