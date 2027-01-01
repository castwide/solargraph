# frozen_string_literal: true

describe Solargraph::ApiMap::Store do
  it 'indexes multiple pinsets' do
    foo_pin = Solargraph::Pin::Namespace.new(name: 'Foo')
    bar_pin = Solargraph::Pin::Namespace.new(name: 'Bar')
    store = described_class.new([foo_pin], [bar_pin])

    expect(store.get_path_pins('Foo')).to eq([foo_pin])
    expect(store.get_path_pins('Bar')).to eq([bar_pin])
  end

  it 'indexes empty pinsets' do
    foo_pin = Solargraph::Pin::Namespace.new(name: 'Foo')

    store = described_class.new([], [foo_pin])
    expect(store.get_path_pins('Foo')).to eq([foo_pin])
  end

  it 'updates existing pinsets' do
    foo_pin = Solargraph::Pin::Namespace.new(name: 'Foo')
    bar_pin = Solargraph::Pin::Namespace.new(name: 'Bar')
    baz_pin = Solargraph::Pin::Namespace.new(name: 'Baz')
    store = described_class.new([foo_pin], [bar_pin])
    store.update([foo_pin], [baz_pin])

    expect(store.get_path_pins('Foo')).to eq([foo_pin])
    expect(store.get_path_pins('Baz')).to eq([baz_pin])
    expect(store.get_path_pins('Bar')).to be_empty
  end

  it 'updates new pinsets' do
    foo_pin = Solargraph::Pin::Namespace.new(name: 'Foo')
    bar_pin = Solargraph::Pin::Namespace.new(name: 'Bar')
    store = described_class.new([foo_pin])
    store.update([foo_pin], [bar_pin])

    expect(store.get_path_pins('Foo')).to eq([foo_pin])
    expect(store.get_path_pins('Bar')).to eq([bar_pin])
  end

  it 'updates empty stores' do
    foo_pin = Solargraph::Pin::Namespace.new(name: 'Foo')
    bar_pin = Solargraph::Pin::Namespace.new(name: 'Bar')
    store = described_class.new
    store.update([foo_pin, bar_pin])

    expect(store.get_path_pins('Foo')).to eq([foo_pin])
    expect(store.get_path_pins('Bar')).to eq([bar_pin])
  end

  describe '#get_methods' do
    it 'combines pins for the same method path from different sources' do
      plain_impl = Solargraph::SourceMap.load_string(%(
        class Foo
          def bar; end
        end
      ), 'plain.rb')
      override = Solargraph::SourceMap.load_string(%(
        class Foo
          # @return [String]
          def bar; end
        end
      ), 'override.rb')
      store = described_class.new(plain_impl.pins + override.pins)
      pins = store.get_methods('Foo', scope: :instance).select { |p| p.name == 'bar' }
      expect(pins.length).to eq(1)
      expect(pins.first.return_type.tag).to eq('String')
    end

    it 'does not combine a method alias with a regular method sharing its path' do
      # A combined alias pin can't be traced back to its original
      # target, which #resolve_method_alias needs to work.
      regular = Solargraph::SourceMap.load_string(%(
        class Foo
          def bar; end
        end
      ), 'regular.rb')
      aliased = Solargraph::SourceMap.load_string(%(
        class Foo
          def baz; end
          alias bar baz
        end
      ), 'aliased.rb')
      store = described_class.new(regular.pins + aliased.pins)
      pins = []
      expect { pins = store.get_methods('Foo', scope: :instance) }.not_to raise_error
      bar_pins = pins.select { |p| p.name == 'bar' }
      expect(bar_pins.length).to eq(2)
      expect(bar_pins).to include(an_instance_of(Solargraph::Pin::MethodAlias))
    end

    it 'does not combine two delegated methods sharing a path' do
      # DelegatedMethod#initialize requires exactly one of :method /
      # :receiver, so a merged pin can't hold both delegation targets.
      closure = Solargraph::Pin::Namespace.new(name: 'Foo', closure: Solargraph::Pin::ROOT_PIN, type: :class)
      delegated = lambda do |receiver_name|
        chain = Solargraph::Source::Chain.new([Solargraph::Source::Chain::Call.new(receiver_name, nil)])
        Solargraph::Pin::DelegatedMethod.new(closure: closure, scope: :instance, name: 'bar', receiver: chain)
      end
      store = described_class.new([closure, delegated.call('one'), delegated.call('two')])
      pins = []
      expect { pins = store.get_methods('Foo', scope: :instance) }.not_to raise_error
      bar_pins = pins.select { |p| p.name == 'bar' }
      expect(bar_pins.length).to eq(2)
      expect(bar_pins).to all(be_an_instance_of(Solargraph::Pin::DelegatedMethod))
    end

    it 'returns a pin indexed in two pinsets as is, not combined with itself' do
      source = Solargraph::SourceMap.load_string(%(
        class Foo
          # @overload bar(index)
          #   @param index [Integer]
          #   @return [String]
          # @overload bar(start, length)
          #   @param start [Integer]
          #   @param length [Integer]
          #   @return [Array<String>]
          # @overload bar(range)
          #   @param range [Range<Integer>]
          #   @return [Array<String>]
          def bar(*args); end
        end
      ), 'foo.rb')
      store = described_class.new(source.pins, source.pins)

      bar_pins = store.get_methods('Foo', scope: :instance).select { |p| p.name == 'bar' }
      expect(bar_pins).to all(equal(source.pins.find { |p| p.name == 'bar' }))
    end

    it 'combines many same-path pins into a single pin' do
      maps = (1..30).map do |i|
        Solargraph::SourceMap.load_string(%(
          class Foo
            # @param other [Type#{i}]
            # @return [Type#{i}]
            def bar(other); end
          end
        ), "source#{i}.rb")
      end
      store = described_class.new(maps.flat_map(&:pins))

      bar_pins = store.get_methods('Foo', scope: :instance).select { |p| p.name == 'bar' }
      expect(bar_pins.length).to eq(1)
      # The regression is combinatorial blowup, not a specific merge
      # outcome, so bound the size rather than assert exact merges.
      expect(bar_pins.first.signatures.length).to be <= maps.length
    end

    it 'keeps same-arity overloads with different parameter types separate when combining' do
      # Mirrors Integer#- from core RBS combined with bigdecimal's RBS.
      core = Solargraph::SourceMap.load_string(%(
        class Foo
          # @param other [Integer]
          # @return [Integer]
          def minus(other); end
        end
      ), 'core.rb')
      bigdecimal = Solargraph::SourceMap.load_string(%(
        class Foo
          # @param other [BigDecimal]
          # @return [BigDecimal]
          def minus(other); end
        end
      ), 'bigdecimal.rb')
      store = described_class.new(core.pins + bigdecimal.pins)

      minus_pins = store.get_methods('Foo', scope: :instance).select { |p| p.name == 'minus' }
      expect(minus_pins.length).to eq(1)
      signatures = minus_pins.first.signatures.map do |sig|
        [sig.parameters.map { |param| param.return_type.tag }, sig.return_type.tag]
      end
      expect(signatures).to contain_exactly([['Integer'], 'Integer'], [['BigDecimal'], 'BigDecimal'])
    end
  end

  it 'updates a pinset that follows empty pinsets' do
    foo_pin = Solargraph::Pin::Namespace.new(name: 'Foo')
    store = described_class.new([], [])
    store.update([], [foo_pin])

    expect(store.get_path_pins('Foo')).to eq([foo_pin])
  end

  it 'reuses the previous index for an empty pinset on update' do
    foo_pin = Solargraph::Pin::Namespace.new(name: 'Foo')
    bar_pin = Solargraph::Pin::Namespace.new(name: 'Bar')
    store = described_class.new([foo_pin], [], [])
    store.update([foo_pin], [bar_pin], [])

    expect(store.indexes[2]).to equal(store.indexes[1])
  end

  # @todo This will become #get_superclass
  describe '#get_superclass' do
    it 'returns simple superclasses' do
      map = Solargraph::SourceMap.load_string(%(
        class Foo; end
        class Bar < Foo; end
      ), 'test.rb')
      store = described_class.new(map.pins)
      ref = store.get_superclass('Bar')
      expect(ref.name).to eq('Foo')
    end

    it 'returns Boolean superclass' do
      store = described_class.new
      ref = store.get_superclass('TrueClass')
      expect(ref.name).to eq('Boolean')
    end
  end
end
