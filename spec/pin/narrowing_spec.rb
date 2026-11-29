# frozen_string_literal: true

describe Solargraph::Pin::Narrowing do
  it 'is a variable narrowing whose narrowing_subject is the variable name' do
    map = Solargraph::SourceMap.load_string(%(
      x = 'string'
      x
    ), 'test.rb')
    variable = map.narrowings.find { |pin| pin.name == 'x' }
    expect(variable).to be_a(described_class)
    expect(variable.narrowing_subject).to eq('x')
    expect(variable.presence).to be_a(Solargraph::Range)
  end

  describe '.variables' do
    it 'keeps variables and drops expression narrowings' do
      map = Solargraph::SourceMap.load_string(%(
        x = {}
        x
      ), 'test.rb')
      variable = map.narrowings.find { |pin| pin.name == 'x' }
      steps = [%i[lvar x], [:call, :[], [%i[literal sym k]]]]
      narrowing = Solargraph::Pin::ExpressionNarrowing.new(steps: steps, presence: variable.presence, name: 'x[:k]')
      expect(described_class.variables([variable, narrowing])).to eq([variable])
    end
  end
end
