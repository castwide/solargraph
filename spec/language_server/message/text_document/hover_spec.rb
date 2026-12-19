# frozen_string_literal: true

require 'timeout'

describe Solargraph::LanguageServer::Message::TextDocument::Hover do
  it 'returns nil for empty documentation' do
    host = Solargraph::LanguageServer::Host.new
    host.prepare('spec/fixtures/workspace')
    Timeout.timeout 60 do
      sleep 0.1 until host.libraries.all?(&:mapped?)
    end
    host.catalog
    message = described_class.new(host, {
                                    'params' => {
                                      'textDocument' => {
                                        'uri' => 'file://spec/fixtures/workspace/lib/other.rb'
                                      },
                                      'position' => {
                                        'line' => 5,
                                        'character' => 0
                                      }
                                    }
                                  })
    message.process
    expect(message.result).to be_nil
  end

  it 'returns inferred types for variables' do
    code = %(
      def foo
        'bar'
      end
      x = foo.upcase
    )
    host = Solargraph::LanguageServer::Host.new
    host.open('file:///test.rb', code, 1)
    host.catalog
    message = described_class.new(host, {
                                    'params' => {
                                      'textDocument' => {
                                        'uri' => 'file:///test.rb'
                                      },
                                      'position' => {
                                        'line' => 4,
                                        'character' => 6
                                      }
                                    }
                                  })
    message.process
    expect(message.result[:contents][:value]).to eq("x\n\n`=~ String`")
  end

  it 'infers the return type of the overload matching the argument type when two pins for one method are combined' do
    namespace = Solargraph::Pin::Namespace.new(name: 'Widget', type: :class)
    integer_pin = Solargraph::Pin::Method.new(closure: namespace, name: 'scan', scope: :instance, comments: %(
@overload scan(count)
  @param count [Integer]
  @return [Symbol]
    ))
    float_pin = Solargraph::Pin::Method.new(closure: namespace, name: 'scan', scope: :instance, comments: %(
@overload scan(count)
  @param count [Float]
  @return [String]
    ))
    combined = integer_pin.combine_with(float_pin)
    # Stubbed rather than registered: started hosts left by other specs iterate
    # the shared convention registry from their own threads.
    allow(Solargraph::Convention).to receive(:for_local).and_wrap_original do |original, source_map|
      original.call(source_map).merge(Solargraph::Environ.new(pins: [namespace, combined]))
    end
    host = Solargraph::LanguageServer::Host.new
    host.open('file:///test.rb', 'x = Widget.new.scan(1.5)', 1)
    host.catalog
    message = described_class.new(host, {
                                    'params' => {
                                      'textDocument' => {
                                        'uri' => 'file:///test.rb'
                                      },
                                      'position' => {
                                        'line' => 0,
                                        'character' => 0
                                      }
                                    }
                                  })
    message.process
    expect(message.result[:contents][:value]).to eq("x\n\n`=~ String`")
  end

  it 'shows one merged type for a variable assigned in several places' do
    code = %(
      def foo
        if rand
          x = 1
        else
          x = 'one'
        end
        x
      end
    )
    host = Solargraph::LanguageServer::Host.new
    host.open('file:///test.rb', code, 1)
    host.catalog
    message = described_class.new(host, {
                                    'params' => {
                                      'textDocument' => { 'uri' => 'file:///test.rb' },
                                      'position' => { 'line' => 7, 'character' => 8 }
                                    }
                                  })
    message.process
    expect(message.result[:contents][:value]).to eq("x\n\n`=~ Integer, String`")
  end
end
