# frozen_string_literal: true

# A minimal test double for a hypothetical second Typeset subclass - an
# intersection-equivalent, standing in for the not-yet-built
# Typedef::Intersection. Deliberately overrides none of the methods
# Typeset only documents as abstract stubs, to prove they are NOT
# inherited - only Typeset's real shared methods are.
class TypesetSpecConjunction < Solargraph::Typedef::Typeset
end

describe Solargraph::Typedef::Typeset do
  let(:string_type) { Solargraph::Typedef::Type.new(Solargraph::Typedef::Path.new('String', rooted: true)) }
  let(:array_type) { Solargraph::Typedef::Type.new(Solargraph::Typedef::Path.new('Array', rooted: true)) }
  let(:conjunction) { TypesetSpecConjunction.new([string_type, array_type]) }

  # Each method here works the same whichever way the members combine; a
  # method that holds only for a union belongs on Typedef::Union.
  it 'defines only methods valid for every kind' do
    expect(described_class.public_instance_methods(false))
      .to match_array(%i[expand resolve_rooted generic? generic_names selfy? rooted? resolved? expanded? flat_types])
  end

  describe '.new' do
    it 'raises on the abstract base itself' do
      expect { described_class.new([string_type]) }.to raise_error(NotImplementedError)
    end

    it 'builds a subclass' do
      expect(conjunction).to be_a(TypesetSpecConjunction)
    end
  end

  describe 'a subclass that overrides nothing' do
    it 'inherits the well-formedness predicates' do
      expect(conjunction).to be_rooted
      expect(conjunction).to be_resolved
      expect(conjunction).to be_expanded
    end

    it 'inherits flat_types' do
      expect(conjunction.flat_types).to eq([string_type, array_type])
    end

    it 'inherits resolve_rooted and builds the same subclass via self.class.new' do
      api_map = Solargraph::ApiMap.new
      resolved = conjunction.resolve_rooted(api_map, [''])
      expect(resolved).to be_a(TypesetSpecConjunction)
      expect(resolved).to be_rooted
    end

    it 'inherits expand and builds the same subclass via self.class.new' do
      expanded = conjunction.expand({})
      expect(expanded).to be_a(TypesetSpecConjunction)
      expect(expanded.flat_types.map(&:to_s)).to eq(%w[String Array])
    end

    # Typeset only documents the per-kind methods via @!method stubs. A
    # subclass that doesn't override one gets no implementation at all,
    # so calling it raises NoMethodError rather than silently falling
    # back to Union's OR logic.
    it 'does not inherit nullable?' do
      expect { conjunction.nullable? }.to raise_error(NoMethodError)
    end

    it 'does not inherit to_s_for_complex_type' do
      expect { conjunction.to_s_for_complex_type }.to raise_error(NoMethodError)
    end

    it 'does not inherit to_complex_type' do
      expect { conjunction.to_complex_type }.to raise_error(NoMethodError)
    end

    it 'does not inherit extract_generics' do
      expect { conjunction.extract_generics(conjunction) }.to raise_error(NoMethodError)
    end

    it 'does not inherit undefined?' do
      expect { conjunction.undefined? }.to raise_error(NoMethodError)
    end

    it 'does not inherit defined?' do
      expect { conjunction.defined? }.to raise_error(NoMethodError)
    end

    # to_s can't be tested the same way: Object#to_s is a real inherited
    # method with no override needed to avoid NoMethodError, so a subclass
    # that skips it still responds - just with Object's default
    # #<TypesetSpecConjunction:0x...> instead of the joined-branches
    # rendering Union and a future Intersection each provide.
    it 'does not inherit a joined-branches to_s' do
      expect(conjunction.to_s).not_to eq('String | Array')
    end
  end
end
