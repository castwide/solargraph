describe Solargraph::Typedef::Dictionary do
  def dictionary_for code, position
    source = Solargraph::Source.load_string(code, 'test.rb')
    api_map = Solargraph::ApiMap.new.map(source)
    described_class.at(api_map, 'test.rb', position)
  end

  def context_at code, line, char
    dictionary_for(code, [line, char]).context.to_s
  end

  describe '#context' do
    it 'detects class context' do
      code = %(
        class Example

        end
      )
      expect(context_at(code, 2, 0)).to eq('Class[Example]')
    end

    it 'detects instance context' do
      code = %(
        class Example
          def foo
            
          end
        end
      )
      expect(context_at(code, 3, 0)).to eq('Example')
    end

    it 'detects local variable context' do
      code = %(
        foo = 'foo'
        foo.upcase
      )
      expect(context_at(code, 2, 12)).to eq('String')
    end

    it 'detects attribute context' do
      code = %(
        class Example
          # @return [String]
          attr_reader :foo

          def bar
            foo.upcase
          end
        end
      )
      expect(context_at(code, 6, 17)).to eq('String')
    end

    it 'detects inferred attribute context' do
      code = %(
        class Example
          attr_reader :foo

          # @param foo [String]
          def initialize foo
            @foo = foo
          end

          def bar
            foo.upcase
          end
        end
      )
      expect(context_at(code, 10, 16)).to eq('String')
    end
  end
end
