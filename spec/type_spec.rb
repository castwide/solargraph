# frozen_string_literal: true

# A minimal test double for a hypothetical third Type kind. Not a real
# feature - just enough to prove a new kind can subclass Solargraph::Type
# and work at an existing call site (Union's own construction and
# predicates) without any change to Typeset, Union, or Concrete.
#
# Represents an intersection-equivalent: "every one of these conjuncts
# must hold at once".
class TypeSpecConjunction < Solargraph::Type
  attr_reader :conjuncts

  # @param conjuncts [Array<Solargraph::Type>]
  def initialize conjuncts
    super()
    @conjuncts = conjuncts
  end

  def expand named_values
    self.class.new(conjuncts.map { |c| c.expand(named_values) })
  end

  def resolve_rooted api_map, gates
    self.class.new(conjuncts.map { |c| c.resolve_rooted(api_map, gates) })
  end

  # @return [Hash]
  def extract_generics _other
    {}
  end

  def flat_types
    conjuncts.flat_map(&:flat_types)
  end

  def all
    conjuncts
  end

  def to_complex_type
    Solargraph::ComplexType.new(conjuncts.map(&:to_complex_type))
  end

  def to_s
    conjuncts.join(' & ')
  end

  def to_s_for_complex_type
    conjuncts.map(&:to_s_for_complex_type).join(', ')
  end

  def rooted?
    conjuncts.all?(&:rooted?)
  end

  def resolved?
    conjuncts.all?(&:resolved?)
  end

  def expanded?
    conjuncts.all?(&:expanded?)
  end

  def nullable?
    conjuncts.any?(&:nullable?)
  end

  def generic?
    conjuncts.any?(&:generic?)
  end

  def undefined?
    conjuncts.all?(&:undefined?)
  end

  def defined?
    !undefined?
  end
end

shared_examples 'a Type' do
  it 'is a Type' do
    expect(subject).to be_a(Solargraph::Type)
  end

  it 'answers to_s' do
    expect(subject.to_s).to be_a(String)
  end

  it 'answers to_s_for_complex_type' do
    expect(subject.to_s_for_complex_type).to be_a(String)
  end

  it 'answers to_complex_type' do
    expect(subject.to_complex_type).to be_a(Solargraph::ComplexType)
  end

  it 'answers flat_types' do
    expect(subject.flat_types).to be_an(Array)
  end

  it 'answers all' do
    expect(subject.all).to be_an(Array)
  end

  it 'answers expand' do
    expect(subject.expand({})).to be_a(Solargraph::Type)
  end

  it 'answers the boolean predicates' do
    expect(subject.rooted?).to be(true).or be(false)
    expect(subject.resolved?).to be(true).or be(false)
    expect(subject.expanded?).to be(true).or be(false)
    expect(subject.nullable?).to be(true).or be(false)
    expect(subject.generic?).to be(true).or be(false)
  end
end

describe Solargraph::Type do
  describe Solargraph::Typedef::Concrete do
    subject { described_class.new(Solargraph::Typedef.tokenize('String')) }

    it_behaves_like 'a Type'
  end

  describe Solargraph::Typedef::Union do
    subject { described_class.new([Solargraph::Typedef::Concrete.new(Solargraph::Typedef.tokenize('String'))]) }

    it_behaves_like 'a Type'
  end

  describe TypeSpecConjunction do
    subject do
      types = [Solargraph::Typedef::Concrete.new(Solargraph::Typedef.tokenize('String')),
               Solargraph::Typedef::Concrete.new(Solargraph::Typedef.tokenize('Comparable'))]
      described_class.new(types)
    end

    it_behaves_like 'a Type'
  end

  describe 'a future third kind subclassing Type directly' do
    let(:string_type) { Solargraph::Typedef::Concrete.new(Solargraph::Typedef.tokenize('String')) }
    let(:comparable_type) { Solargraph::Typedef::Concrete.new(Solargraph::Typedef.tokenize('Comparable')) }
    let(:conjunction) { TypeSpecConjunction.new([string_type, comparable_type]) }

    it 'passes through Union.new unmodified and participates in its predicates' do
      union = Solargraph::Typedef::Union.new([conjunction, Solargraph::Typedef::Concrete.new(Solargraph::Typedef.tokenize('Integer'))])

      expect(union.union_types).to include(conjunction)
      expect(union.to_s).to eq('String & Comparable | Integer')
      # Neither Path defaults to rooted, so the conjunction - and the
      # union it's mixed into - correctly report unrooted without
      # Typeset#rooted? ever being told this kind exists.
      expect(conjunction.rooted?).to be(false)
      expect(union.rooted?).to be(false)
    end
  end
end
