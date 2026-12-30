# frozen_string_literal: true

describe Solargraph::Typedef::Dictionary do
  def dictionary_for code, position
    source = Solargraph::Source.load_string(code, 'test.rb')
    api_map = Solargraph::ApiMap.new.map(source)
    described_class.at(api_map, 'test.rb', position)
  end

  describe '#infer' do
    it 'infers local variables' do
      code = %(
        x = 0
        x

        y = 'foo'
        z = []
      )

      typeset = dictionary_for(code, [2, 8]).infer
      expect(typeset.to_s).to eq('Integer')
    end

    it 'infers from variable assignments with if conditions' do
      code = %(
        x = if foo
          1
        else
          '2'
        end
        x
      )

      typeset = dictionary_for(code, [5, 8]).infer
      expect(typeset.to_s).to eq('Integer | String')
    end

    it 'infers from variable assignments with case conditions' do
      code = %(
        x = case foo
        when bar
          1
        else
          '2'
        end
        x
      )

      typeset = dictionary_for(code, [7, 8]).infer
      expect(typeset.to_s).to eq('Integer | String')
    end

    it 'infers from method definitions' do
      code = %(
        def foo
          case x
          when y
            1
          else
            '2'
          end
        end
      )

      typeset = dictionary_for(code, [1, 8]).infer
      expect(typeset.to_s).to eq('Integer | String')
    end

    it 'pulls types from multiple lines of code' do
      code = %(
        123
        'abc'
      )

      typeset = dictionary_for(code, [2, 13]).infer
      expect(typeset.to_s).to eq('String')
    end

    it 'uses last line of a begin expression as return type' do
      code = %(
        begin
          123
          'abc'
        end
      )

      typeset = dictionary_for(code, [4, 11]).infer
      expect(typeset.to_s).to eq('String')
    end

    it 'infers booleans from or-nodes passed to !' do
      code = %(
        !([].include?('.') || [].include?('#'))
      )

      typeset = dictionary_for(code, [1, 9]).infer
      expect(typeset.to_s).to eq('Boolean')
    end

    it 'infers last type from and-nodes' do
      code = %(
        [] && ''
      )

      typeset = dictionary_for(code, [1, 16]).infer
      expect(typeset.to_s).to eq('String')
    end

    it 'infers multiple types from or-nodes' do
      code = %(
        [] || ''
      )

      typeset = dictionary_for(code, [1, 12]).infer
      expect(typeset.to_s).to eq('Array | String')
    end

    it 'infers Procs from block-pass nodes' do
      code = %(
        x = []
        x.map(&:foo)
      )

      typeset = dictionary_for(code, [2, 14]).infer
      expect(typeset.to_s).to eq('Proc')
    end

    it 'infers Boolean from true' do
      code = %(
        @x = true
      )

      typeset = dictionary_for(code, [1, 10]).infer
      expect(typeset.to_s).to eq('Boolean')
    end

    it 'infers the nearest constants first' do
      code = %(
        module Outer
          class String; end
        end
        module Outer
          module Inner
            def self.outer_string
              String
            end
          end
        end
      )

      typeset = dictionary_for(code, [6, 21]).infer
      expect(typeset.to_s).to eq('Class[Outer::String]')
    end

    it 'infers rooted constants' do
      code = %(
        module Outer
          class String; end
        end
        module Outer
          module Inner
            def self.core_string
              ::String
            end
          end
        end
      )

      typeset = dictionary_for(code, [6, 21]).infer
      expect(typeset.to_s).to eq('Class[String]')
    end

    it 'infers String from interpolated strings' do
      code = %("#{Object}")

      typeset = dictionary_for(code, [0, 0]).infer
      expect(typeset.to_s).to eq('String')
    end

    it 'infers Symbol from symbols' do
      code = ':foo'

      typeset = dictionary_for(code, [0, 0]).infer
      expect(typeset.to_s).to eq('Symbol')
    end

    it 'infers Symbol from quoted symbols' do
      code = ':"foo"'

      typeset = dictionary_for(code, [0, 0]).infer
      expect(typeset.to_s).to eq('Symbol')
    end

    it 'infers Symbol from interpolated symbols' do
      code = %(:"#{Object}")

      typeset = dictionary_for(code, [0, 0]).infer
      expect(typeset.to_s).to eq('Symbol')
    end

    it 'infers namespaces from constant aliases' do
      code = %(
        class Foo
          class Bar; end
        end
        Alias = Foo
        Alias::Bar.new
      )

      typeset = dictionary_for(code, [5, 19]).infer
      expect(typeset.to_s).to eq('Foo::Bar')
    end

    it 'infers instance variables from sequential assignments' do
      pending 'Pending filtration of nearby assignments'
      code = %(
        def foo
          @foo = nil
          @foo = 'foo'
        end
      )

      typeset = dictionary_for(code, [2, 10]).infer
      expect(typeset.to_s).to eq('nil')

      typeset = dictionary_for(code, [3, 10]).infer
      expect(typeset.to_s).to eq('String')
    end

    it 'recognizes nil safe navigation without upstream nil' do
      code = %(
        String.new&.strip
      )

      typeset = dictionary_for(code, [1, 20]).infer
      expect(typeset.to_s).to eq('String')
    end

    it 'recognizes nil safe navigation with upstream nil' do
      code = %(
        # @return [String, nil]
        def foo; end
        foo&.upcase
      )

      typeset = dictionary_for(code, [2, 13]).infer
      expect(typeset.to_s).to eq('String | nil')
    end

    it 'infers Class<self> from Object#class' do
      code = %(
        String.new.class
      )

      typeset = dictionary_for(code, [1, 19]).infer
      expect(typeset.to_s).to eq('Class[String]')
    end

    it 'resolves variable and method name collisions' do
      code = %(
        class Example
          # @return [String]
          def stringify; end

          class << self
            # @return [Example]
            def obj(foo); end
          end
        end

        obj = Example.obj
        str = obj.stringify
      )

      typeset = dictionary_for(code, [12, 9]).infer
      expect(typeset.to_s).to eq('String')
    end

    it 'infers class variables' do
      code = %(
        class Example
          @@foo = 'string'

          def bar
            @@foo
          end
        end
      )

      typeset = dictionary_for(code, [4, 14]).infer
      expect(typeset.to_s).to eq('String')
    end

    it 'understands &. in chains' do
      code = %(
        # @param a [String, nil]
        # @return [String, nil]
        def foo a
          b = a&.upcase
          b
        end

        c = foo 123
        c
      )

      typeset = dictionary_for(code, [4, 17]).infer
      expect(typeset.to_s).to eq('String | nil')

      typeset = dictionary_for(code, [5, 10]).infer
      expect(typeset.to_s).to eq('String | nil')

      typeset = dictionary_for(code, [9, 8]).infer
      expect(typeset.to_s).to eq('String | nil')
    end

    it 'detects block parameter return types from @yieldparam tags' do
      code = %(
        # @yieldparam [Array]
        def yielder; end
        yielder do |things|
          things
        end
      )

      typeset = dictionary_for(code, [4, 11]).infer
      expect(typeset.to_s).to eq('Array')
    end

    it 'infers from superclass return tags' do
      code = %(
        class Superclass
          # @return [Integer]
          def example
          end
        end

        class Subclass < Superclass
        end

        Subclass.new.example
      )

      typeset = dictionary_for(code, [10, 21]).infer
      expect(typeset.to_s).to eq('Integer')
    end

    it 'infers from super calls' do
      code = %(
        class Foo
          # @return [Integer]
          def foo
          end
        end

        class Bar < Foo
          def foo
            bar = super
            bar
            [1,2,3].each do |i|
              baz = super
              baz
            end
          end
        end
      )

      typeset = dictionary_for(code, [10, 12]).infer
      expect(typeset.to_s).to eq('Integer')

      typeset = dictionary_for(code, [13, 14]).infer
      expect(typeset.to_s).to eq('Integer')
    end

    it 'handles resolving String#each_line overloads' do
      code = %(
        def foo
          'abcdef'.each_line do |line|
            line
          end
        end
      )

      typeset = dictionary_for(code, [3, 13]).infer
      expect(typeset.to_s).to eq('String')
    end

    it 'handles block method yield scenarios' do
      code = %(
        # @yieldreturn [Integer]
        def foo
          bar = yield
          bar
          [1,2,3].each do |i|
            baz = yield
            baz
          end
        end
      )

      typeset = dictionary_for(code, [4, 10]).infer
      expect(typeset.to_s).to eq('Integer')

      typeset = dictionary_for(code, [7, 12]).infer
      expect(typeset.to_s).to eq('Integer')
    end

    it 'expands local variable types with multiple assignment pins' do
      code = %(
        bar = 'a'
        if baz
          bar = :foo
        elsif qux
          bar = 123
        end
        bar
      )

      typeset = dictionary_for(code, [7, 8]).infer
      expect(typeset.to_s).to eq('Integer | Symbol | String')
    end

    it 'infers that type of argument has been overridden' do
      code = %(
        def foo a
          a = 'foo'
          a
        end
      )

      typeset = dictionary_for(code, [3, 10]).infer
      expect(typeset.to_s).to eq('String')
    end

    it 'infers types from named macros' do
      code = %(
        # @!macro firstarg
        #   @return [$1]
        class Foo
          # @macro firstarg
          def bar klass
          end
        end
        Foo.new.bar(String)
      )

      typeset = dictionary_for(code, [8, 16]).infer
      expect(typeset.to_s).to eq('String')
    end

    it 'roots type parameters' do
      code = %(
        module A
          class B
            class C
              # @param x [Array<B>]
              def d(x)
                x
              end
            end
          end
        end
      )

      typeset = dictionary_for(code, [6, 16]).infer
      expect(typeset.to_s).to eq('Array[A::B]')
    end

    it 'types global variables' do
      code = %(
        $foo = [] #: Array[Integer]
        $foo
      )

      typeset = dictionary_for(code, [2, 8]).infer
      expect(typeset.to_s).to eq('Array[Integer]')
    end

    it 'interprets self type in superclass method return type' do
      code = %(
        class Foo
          # @return [self]
          def foo
            dup
          end
        end

        class Bar < Foo
          def foo
            a = super()
            a
          end
        end
      )

      typeset = dictionary_for(code, [11, 12]).infer
      expect(typeset.to_s).to eq('Bar')
    end

    it 'resolves Enumerable generics from Array receivers' do
      code = %(
        module A
          class Foo
            # @param pins [::Enumerable<String>]
            def inferred_pins pins
              pins
              result = pins.map do |p|
                p
              end
              result
            end
          end
        end
      )

      typeset = dictionary_for(code, [9, 14]).infer
      expect(typeset.to_s).to eq('Array[String]')
    end

    it 'resolves relative return type names declared in another namespace' do
      code = %(
        module A
          class Producer
            # @return [Thing]
            def make_thing
              Thing.new
            end
          end
          class Thing
            # @return [String]
            def name
              'x'
            end
          end
        end
        module B
          class Consumer
            def use
              p = A::Producer.new.make_thing
              p.name
            end
          end
        end
      )

      typeset = dictionary_for(code, [18, 10]).infer
      expect(typeset.to_s).to eq('String')
    end

    it 'infers nil for empty methods' do
      code = %(
        def foo; end
        foo
      )
      typeset = dictionary_for(code, [2, 8]).infer
      expect(typeset.to_s).to eq('nil')
    end

    it 'infers instance variables from superclasses' do
      code = %(
        class Superclass
          def initialize
            @foo = 'foo'
          end
        end
        class Subclass < Superclass
          def foo
            @foo
          end
        end
      )
      typeset = dictionary_for(code, [8, 16]).infer
      expect(typeset.to_s).to eq('String')
    end

    it 'infers instance variables from mixins' do
      pending 'WIP'
      code = %(
        module Mixin
          def foo
            @foo = 'foo'
          end
        end
        class User
          include Mixin
          def bar
            @foo
          end
        end
      )
      typeset = dictionary_for(code, [9, 12]).infer
      expect(typeset.to_s).to eq('String')
    end

    it 'preserves hash value when it is a union without brackets' do
      code = %(
        # @type [Hash{String => Array, Hash, Integer, nil}]
        raw_data = {}
        a = raw_data['domains']
        a
      )
      typeset = dictionary_for(code, [4, 8]).infer
      expect(typeset.to_s).to eq('Array | Hash | Integer | nil')
    end

    it 'infers generic yield parameters from mixins' do
      code = %(
        # @type [Enumerable<String>]
        a = ['a', 'b', 'c']
        # Generic parameter comes from `_Each#each`
        a.each do |s|
          s
        end
      )
      typeset = dictionary_for(code, [5, 10]).infer
      expect(typeset.to_s).to eq('String')
    end

    it 'infers nil with conditional reassignments' do
      code = %(
        bar = nil
        if baz
          bar = :foo
        elsif qux
          bar = 123
        end
        bar
      )
      typeset = dictionary_for(code, [7, 8]).infer
      expect(typeset.to_s).to eq('Integer | Symbol | nil')
    end

    it 'infers from block return values' do
      code = %(
        x = Mutex.new.synchronize { 1 }
        x
      )
      typeset = dictionary_for(code, [2, 8]).infer
      expect(typeset.to_s).to eq('Integer')
    end

    it 'infers Boolean fron #nil?' do
      code = %(
        # @type [Integer, nil]
        b = foo
        b.nil?
      )

      typeset = dictionary_for(code, [3, 10]).infer
      expect(typeset.to_s).to eq('Boolean')
    end

    it 'infers type parameters from Array#map' do
      code = "['foo'].map { 1 }"
      typeset = dictionary_for(code, [0, 8]).infer
      expect(typeset.to_s).to eq('Array[Integer]')
    end

    it 'infers variable type parameters from Array#map' do
      code = "['foo'].map { foo ? 'one' : 1 }"
      typeset = dictionary_for(code, [0, 8]).infer
      expect(typeset.to_s).to eq('Array[String | Integer]')
    end

    it "infers variables with method blocks from the pin's assignment" do
      code = %(
        def foo
          blah = ['foo'].map { 1 } # Ensure inference is from the method instead of the block
                                   # (i.e., `Array[Integer]` instead of `Integer`)
        end
        a = foo
        a
      )
      typeset = dictionary_for(code, [6, 8]).infer
      expect(typeset.to_s).to eq('Array[Integer]')
    end

    it 'does not infer parameters from literal arrays' do
      code = 'ary = [1, 2]'
      typeset = dictionary_for(code, [0, 0]).infer
      expect(typeset.to_s).to eq('Array')
    end

    it 'infers Class from Class#new' do
      code = %(
        cls = Class.new
        cls.new
      )
      typeset = dictionary_for(code, [2, 12]).infer
      expect(typeset.to_s).to eq('Class')
    end

    it 'does not apply an RBS assertion to the next statement' do
      code = %(
        x = 1 #: String
        y = 'y'.size
        y
      )
      typeset = dictionary_for(code, [3, 8]).infer
      expect(typeset.to_s).to eq('Integer')
    end

    it 'prioritizes YARD declarations over inference' do
      code = %(
        # @return [Integer]
        def foo
          'string'
        end
        foo
      )
      typeset = dictionary_for(code, [5, 8]).infer
      expect(typeset.to_s).to eq('Integer')
    end

    it 'prioritizes RBS declarations over inference' do
      code = %(
        #: () -> Integer
        def foo
          'string'
        end
        foo
      )
      typeset = dictionary_for(code, [5, 8]).infer
      expect(typeset.to_s).to eq('Integer')
    end

    it 'differentiates between local variables and methods' do
      code = %(
        a = 1 # => Integer
        a.a   # => undefined (Integer#a does not exist)
      )
      typeset = dictionary_for(code, [2, 11]).infer
      expect(typeset).to be_undefined
    end

    it 'infers Array#[] with (Integer) from overloads' do
      code = %(
       # @type [Array<String>]
       arr = []
       arr[1000]
      )
      typeset = dictionary_for(code, [2, 18]).infer
      expect(typeset.to_s).to eq('String | nil')
    end

    it 'infers Array#[] with (Range) from overloads' do
      pending 'Failing in some versions of RBS' unless RBS::VERSION.start_with?('3.') || RBS::VERSION.start_with?('4.0.')
      code = %(
       # @type [Array<String>]
       arr = []
       arr[0..2]
      )
      typeset = dictionary_for(code, [2, 18]).infer
      expect(typeset.to_s).to eq('Array[String] | nil')
    end

    it 'infers Array#[] with (Integer, Integer) from overloads' do
      code = %(
       # @type [Array<String>]
       arr = []
       arr[0, 2]
      )
      typeset = dictionary_for(code, [2, 18]).infer
      expect(typeset.to_s).to eq('Array[String] | nil')
    end

    it 'resolves String#split overloads' do
      code = %(
        a = 'abc\ndef'.split('\n')
        a
      )
      typeset = dictionary_for(code, [2, 8]).infer
      expect(typeset.to_s).to eq('Array[String]')
    end

    it 'resolves overloads based on kwarg existence' do
      pending 'Confirm syntax'
      code = %(
        class Blah
          # @param *strings [Array<String>] The type definitions to parse
          # @return [Blah]
          # @overload parse(*strings, partial:)
          #   @param *strings [Array<String>] The type definitions to parse
          #   @param partial [Boolean] True if the string is part of another type
          #   @return [Array<Blah>]
          def self.parse *strings, partial: false; end

          def foo
            x = Blah.parse('blah')
            x
          end
        end
      )
      typeset = dictionary_for(code, [12, 12]).infer
      expect(typeset.to_s).to eq('Blah')
    end

    it 'picks correct overload in Hash#each_with_object and resolves return type' do
      pending 'WIP'
      code = %(
        # @param klass [Class]
        # @param pin_class_hash [Hash{String => Class}]
        def pins_by_class klass, pin_class_hash
          # @type [Set<Integer>]
          s = Set.new
          pin_class_hash.each_with_object(s) { |(key, o), n| n.merge(o) if key <= klass }
        end

        out = pins_by_class Symbol, {}
        out
      )
      typeset = dictionary_for(code, [10, 8]).infer
      expect(typeset.to_s).to eq('Set[Integer]')
    end

    it 'detects block parameter return self from core methods' do
      code = %(
        String.new.tap do |str|
          str
        end
      )
      typeset = dictionary_for(code, [2, 10]).infer
      expect(typeset.to_s).to eq('String')
    end

    it 'resolves relative namespaces in parameters' do
      code = %(
        module Container
          class External
            # @return [String]
            def baz; end
          end
          class Internal
            # @param bar [External]
            def foo bar
              bar.baz
            end
          end
        end
      )
      typeset = dictionary_for(code, [9, 18]).infer
      expect(typeset.to_s).to eq('String')
    end

    it 'infers the return type of a later extended module' do
      code = %(
        module Typed
          # @return [String]
          def build; end
        end
        module Untyped
          def build
            100
          end
        end
        class Widget
          extend Typed
          extend Untyped

          # @return [Integer]
          def self.make; end
        end
        Widget.build
      )
      dictionary = dictionary_for(code, [17, 15])
      typeset = dictionary.infer
      expect(typeset.to_s).to eq('String')
    end

    it 'infers attributes from instance variable assignments' do
      code = %(
        class Example
          attr_reader :foo
          # @param foo [String]
          def initialize foo
            @foo = foo
          end
        end
        Example.new.foo
      )
      dictionary = dictionary_for(code, [8, 20])
      typeset = dictionary.infer
      expect(typeset.to_s).to eq('String')
    end
  end
end
