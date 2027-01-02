# frozen_string_literal: true

# @todo describe Linker::Call
describe Solargraph::Typedef::Dictionary do
  it 'handles super calls to same method' do
    Solargraph::ApiMap.new
    source = Solargraph::Source.load_string(%(
      class Foo
        def my_method
          123
        end
      end
      class Bar < Foo
        def my_method
          456 + super
        end
      end
      Bar.new.my_method), 'test.rb')

    api_map = Solargraph::ApiMap.new.map(source)
    dictionary = described_class.at(api_map, 'test.rb', [11, 14])
    typeset = dictionary.infer
    expect(typeset.to_s).to eq('Integer')
  end

  it 'infers return types based on yield call and @yieldreturn' do
    Solargraph::ApiMap.new
    source = Solargraph::Source.load_string(%(
      class Foo
        # @yieldreturn [Integer]
        def my_method(&block)
          yield
        end
      end
      Foo.new.my_method), 'test.rb')

    api_map = Solargraph::ApiMap.new.map(source)
    dictionary = described_class.at(api_map, 'test.rb', [7, 14])
    typeset = dictionary.infer
    expect(typeset.to_s).to eq('Integer')
  end

  it 'infers return types based only on yield call and @yieldreturn' do
    Solargraph::ApiMap.new
    source = Solargraph::Source.load_string(%(
      class Foo
        # @yieldreturn [Integer]
        def my_method(&block)
          yield
        end
      end
      Foo.new.my_method { "foo" }), 'test.rb')

    api_map = Solargraph::ApiMap.new.map(source)
    dictionary = described_class.at(api_map, 'test.rb', [7, 32])
    typeset = dictionary.infer
    expect(typeset.to_s).to eq('Integer')
  end

  it 'adds virtual constructors for <Class>.new calls with conflicting return types' do
    api_map = Solargraph::ApiMap.new
    source = Solargraph::Source.load_string(%(
      class Foo
        # @return [String]
        def self.new; end
      end
      Foo.new
    ), 'test.rb')
    api_map.map source

    api_map = Solargraph::ApiMap.new.map(source)
    dictionary = described_class.at(api_map, 'test.rb', [4, 11])
    typeset = dictionary.infer
    expect(typeset.to_s).to eq('String')
  end

  it 'infers types from macros' do
    source = Solargraph::Source.load_string(%(
      class Foo
        # @!macro
        #   @return [$1]
        def self.bar(klass); end
      end
      Foo.bar(String)
    ), 'test.rb')

    api_map = Solargraph::ApiMap.new.map(source)
    dictionary = described_class.at(api_map, 'test.rb', [6, 10])
    typeset = dictionary.infer
    expect(typeset.to_s).to eq('String')
  end

  it 'infers constant return types via returns, ignoring blocks' do
    source = Solargraph::Source.load_string(%(
      def yielder(&blk)
        "foo"
      end

      yielder do
        123
      end
    ), 'test.rb')

    api_map = Solargraph::ApiMap.new.map(source)
    dictionary = described_class.at(api_map, 'test.rb', [7, 8])
    typeset = dictionary.infer
    expect(typeset.to_s).to eq('String')
  end

  it 'infers method return types' do
    source = Solargraph::Source.load_string(%(
      def bar
        123
      end

      def baz
        bar
      end

      baz
    ), 'test.rb')

    api_map = Solargraph::ApiMap.new.map(source)
    dictionary = described_class.at(api_map, 'test.rb', [9, 9])
    typeset = dictionary.infer
    expect(typeset.to_s).to eq('Integer')
  end

  it 'infers method return types with unused blocks' do
    source = Solargraph::Source.load_string(%(
      def bar
        123
      end

      def baz(&block)
        bar
      end

      baz { "foo" }
    ), 'test.rb')

    api_map = Solargraph::ApiMap.new.map(source)
    dictionary = described_class.at(api_map, 'test.rb', [9, 9])
    typeset = dictionary.infer
    expect(typeset.to_s).to eq('Integer')
  end

  it 'infers generic return types from block from yield being a return node' do
    source = Solargraph::Source.load_string(%(
      def yielder(&blk)
        yield
      end

      yielder do
        123
      end
    ), 'test.rb')

    api_map = Solargraph::ApiMap.new.map(source)
    dictionary = described_class.at(api_map, 'test.rb', [7, 9])
    typeset = dictionary.infer
    expect(typeset.to_s).to eq('Integer')
  end

  it 'infers types from union type' do
    source = Solargraph::Source.load_string(%(
      # @type [String, Float]
      list = string_or_float
      list.upcase
      list.ceil
    ), 'test.rb')

    api_map = Solargraph::ApiMap.new.map(source)

    dictionary = described_class.at(api_map, 'test.rb', [3, 11])
    typeset = dictionary.infer
    expect(typeset.to_s).to eq('String')

    dictionary = described_class.at(api_map, 'test.rb', [4, 11])
    typeset = dictionary.infer
    expect(typeset.to_s).to eq('Integer')
  end

  it 'infers generic types from union type' do
    source = Solargraph::Source.load_string(%(
      # @type [String, Array<Integer>]
      list = string_or_integer
      list.upcase
      list.each
    ), 'test.rb')
    api_map = Solargraph::ApiMap.new
    api_map.map source

    api_map = Solargraph::ApiMap.new.map(source)

    dictionary = described_class.at(api_map, 'test.rb', [3, 11])
    typeset = dictionary.infer
    expect(typeset.to_s).to eq('String')

    dictionary = described_class.at(api_map, 'test.rb', [4, 11])
    typeset = dictionary.infer
    expect(typeset.to_s).to eq('Enumerator[Integer, Array[Integer]]')
  end

  it 'allows calls off of nilable objects by default' do
    source = Solargraph::Source.load_string(%(
      # @type [String, nil]
      f = foo
      a = f.upcase
      a
    ), 'test.rb')

    api_map = Solargraph::ApiMap.new.map(source)
    dictionary = described_class.at(api_map, 'test.rb', [4, 6])
    typeset = dictionary.infer
    expect(typeset.to_s).to eq('String')
  end

  it 'denies calls off of nilable objects when loose union mode is off' do
    source = Solargraph::Source.load_string(%(
      # @type [String, nil]
      f = foo
      a = f.upcase
      a
    ), 'test.rb')

    api_map = Solargraph::ApiMap.new(loose_unions: false).map(source)
    dictionary = described_class.at(api_map, 'test.rb', [4, 6])
    typeset = dictionary.infer
    expect(typeset.to_s).to eq('undefined')
  end

  it 'preserves unions in value position in Hash' do
    source = Solargraph::Source.load_string(%(
      # @param params [Hash{String => Array<undefined>, Hash{String => undefined}, String, Integer}]
      def foo(params)
        position = params['position']
        position
        col = position['character']
        col
      end
    ), 'test.rb')

    api_map = Solargraph::ApiMap.new(loose_unions: false).map(source)
    dictionary = described_class.at(api_map, 'test.rb', [4, 8])
    typeset = dictionary.infer
    expect(typeset.to_s).to eq('Array[undefined] | Hash[String, undefined] | String | Integer | nil')
  end

  it 'preserves undefined and underdefined types in resolution' do
    skip 'Unsure about supporting `undefined` as an explicit tag'
    source = Solargraph::Source.load_string(%(
      # @param params [Hash{String => Array<undefined>, Hash{String => undefined}, String, Integer}]
      def foo(params)
        position = params['position']
        position
        col = position['character']
        col
      end
    ), 'test.rb')

    api_map = Solargraph::ApiMap.new(loose_unions: false).map(source)
    dictionary = described_class.at(api_map, 'test.rb', [6, 8])
    typeset = dictionary.infer
    expect(typeset.to_s).to eq('undefined')
  end

  it 'correctly looks up civars' do
    source = Solargraph::Source.load_string(%(
      class Foo
        BAZ = /aaa/

        # @param comment [String]
        def bar(comment)
          b = ("foo" =~ BAZ)
          b
        end
      end
    ), 'test.rb')

    api_map = Solargraph::ApiMap.new(loose_unions: false).map(source)
    dictionary = described_class.at(api_map, 'test.rb', [7, 10])
    typeset = dictionary.infer
    expect(typeset.to_s).to eq('Integer | nil')
  end

  it 'does not mis-parse generic methods with type constraints' do
    source = Solargraph::Source.load_string(%(
      def bl
        out = (Encoding.default_external = 'UTF-8')
        out
      end
    ), 'test.rb')

    api_map = Solargraph::ApiMap.new(loose_unions: false).map(source)
    dictionary = described_class.at(api_map, 'test.rb', [3, 8])
    typeset = dictionary.infer
    expect(typeset.to_s).to eq('String')
  end

  it 'extracts generic values from parameters' do
    source = Solargraph::Source.load_string(%(
      # @generic T
      # @param klass [Class<generic<T>>]
      # @return [Set<generic<T>>]
      def foo klass; end

      foo(String)
    ), 'test.rb')

    api_map = Solargraph::ApiMap.new.map(source)
    dictionary = described_class.at(api_map, 'test.rb', [6, 6])
    typeset = dictionary.infer
    expect(typeset.to_s).to eq('Set[String]')
  end

  it 'infers instances from Class#new' do
    source = Solargraph::Source.load_string(%(
      class Example
      end
      Example.new
    ), 'test.rb')

    api_map = Solargraph::ApiMap.new.map(source)
    dictionary = described_class.at(api_map, 'test.rb', [3, 15])
    typeset = dictionary.infer
    expect(typeset.to_s).to eq('Example')
  end

  it 'infers Class from Class#new' do
    source = Solargraph::Source.load_string(%(
      Class.new
    ), 'test.rb')

    api_map = Solargraph::ApiMap.new.map(source)
    dictionary = described_class.at(api_map, 'test.rb', [1, 12])
    typeset = dictionary.infer
    expect(typeset.to_s).to eq('Class')
  end

  it 'detects flow-sensitive locations' do
    source = Solargraph::Source.load_string(%(
      # @type [String, Integer]
      a = string_or_integer
      if a.is_a?(String)
        a.upcase
      else
        a.to_s
      end
    ), 'test.rb')

    api_map = Solargraph::ApiMap.new.map(source)
    dictionary = described_class.at(api_map, 'test.rb', [4, 8])
    call = Solargraph::Typedef::Linker::Call.new(dictionary, dictionary.chain.links.first, dictionary.closure)
    expect(call.resolve.first.typedef_typeset.to_s).to eq('String')
  end

  it 'infers a generic from the block when the return type also names nil' do
    source = Solargraph::Source.load_string(%(
      class Foo
        # @generic T
        # @yieldreturn [generic<T>]
        # @return [generic<T>, nil]
        def bar(&blk); end
      end
      Foo.new.bar { 'x' }
    ), 'test.rb')

    api_map = Solargraph::ApiMap.new.map(source)
    dictionary = described_class.at(api_map, 'test.rb', [7, 15])
    expect(dictionary.infer.to_s).to eq('String | nil')
  end

  it 'expands self within a union return type from super' do
    source = Solargraph::Source.load_string(%(
      class Foo
        # @return [self, Integer]
        def me; end
      end
      class Bar < Foo
        def me
          super
        end
      end
    ), 'test.rb')

    api_map = Solargraph::ApiMap.new.map(source)
    dictionary = described_class.at(api_map, 'test.rb', [7, 11])
    expect(dictionary.infer.to_s).to eq('Bar | Integer')
  end

  it 'expands self within a type parameter from super' do
    source = Solargraph::Source.load_string(%(
      class Foo
        # @return [Array<self>]
        def all; end
      end
      class Bar < Foo
        def all
          super
        end
      end
    ), 'test.rb')

    api_map = Solargraph::ApiMap.new.map(source)
    dictionary = described_class.at(api_map, 'test.rb', [7, 11])
    expect(dictionary.infer.to_s).to eq('Array[Bar]')
  end
end
