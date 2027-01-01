# frozen_string_literal: true

describe Solargraph::TypeChecker do
  context 'with level set to strong' do
    def type_checker code
      Solargraph::TypeChecker.load_string(code, 'test.rb', :strong)
    end

    it 'requires strict return tags for attributes when nil is involved' do
      checker = type_checker(%(
        class Foo
          # @param bar [String, nil]
          def initialize(bar = nil)
            @bar = bar
          end

          # The tag is [String] but @bar can be nil per the constructor
          #
          # @return [String]
          attr_reader :bar
        end
      ))
      expect(checker.problems).to be_one
      expect(checker.problems.first.message).to include('does not match inferred type')
    end

    it 'does not flag attributes whose declared type already allows nil' do
      checker = type_checker(%(
        class Foo
          # @param bar [String, nil]
          def initialize(bar = nil)
            @bar = bar
          end

          # @return [String, nil]
          attr_reader :bar
        end
      ))
      expect(checker.problems).to be_empty
    end

    it 'requires strict return tags when nil is involved and used second in a ternary' do
      checker = type_checker(%(
        class Foo
          # The tag is [String] but the inference is [String, nil]
          #
          # @return [String]
          def bar
            false ? 'bar' : nil
          end
        end
      ))
      expect(checker.problems).to be_one
      expect(checker.problems.first.message).to include('does not match inferred type')
    end

    it 'requires strict return tags when nil is involved and used first in a ternary' do
      checker = type_checker(%(
        class Foo
          # The tag is [String] but the inference is [String, nil]
          #
          # @return [String]
          def bar
            true ? nil : 'bar'
          end
        end
      ))
      expect(checker.problems).to be_one
      expect(checker.problems.first.message).to include('does not match inferred type')
    end

    it 'understands self type when passed as parameter' do
      checker = type_checker(%(
        class Location
          # @return [String]
          attr_reader :filename

          # @param other [self]
          # @return [-1, 0, 1, nil]
          def <=>(other)
            return nil unless other.is_a?(Location)

            filename <=> other.filename
          end
        end
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'does not misunderstand types during flow sensitive typing' do
      checker = type_checker(%(
        class A
          # @param b [Hash{String => String}]
          # @return [void]
          def a b
            c = b["123"]
            return if c.nil?
          end
        end
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'respects pin visibility in if/nil? pattern' do
      checker = type_checker(%(
        class Foo
          # Get the namespace's type (Class or Module).
          #
          # @param bar [Symbol, nil]
          # @return [Symbol, Integer]
          def foo bar
            return 123 if bar.nil?
            bar
          end
        end
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'respects || overriding nilable types' do
      checker = type_checker(%(
        # @return [String]
        def global_config_path
          ENV['SOLARGRAPH_GLOBAL_CONFIG'] ||
              File.join(Dir.home, '.config', 'solargraph', 'config.yml')
        end
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'does not leak nil from an earlier &. into an unrelated later call in the same chain' do
      checker = type_checker(%(
        class Repro
          # @param x [String, nil]
          # @return [Boolean]
          def process(x)
            x&.to_s == '1'
          end
        end
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'still flags a chain ending in a safe navigation call as nullable' do
      checker = type_checker(%(
        class Repro
          # @param x [String, nil]
          # @return [String]
          def process(x)
            x&.to_s
          end
        end
      ))
      expect(checker.problems.map(&:message)).not_to be_empty
    end

    it 'still flags nil leaking through a self-returning call after an earlier &.' do
      checker = type_checker(%(
        class Repro
          # @param x [String, nil]
          # @return [String]
          def process(x)
            x&.to_s.itself
          end
        end
      ))
      expect(checker.problems.map(&:message)).not_to be_empty
    end

    it 'does not flag a call after &. whose result on NilClass is a fixed non-nil type' do
      checker = type_checker(%(
        class Repro
          # @param x [String, nil]
          # @return [Integer]
          def process(x)
            x&.to_s.to_i
          end
        end
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'is able to probe type over an assignment' do
      checker = type_checker(%(
        # @return [String]
        def global_config_path
          out = 'foo'
          out
        end
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'respects pin visibility in if/foo pattern' do
      checker = type_checker(%(
        class Foo
          # Get the namespace's type (Class or Module).
          #
          # @param bar [Symbol, nil]
          # @return [Symbol, Integer]
          def foo bar
            baz = bar
            return baz if baz
            123
          end
        end
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'handles a flow sensitive typing if correctly' do
      checker = type_checker(%(
        # @param a [String, nil]
        # @return [void]
        def foo a = nil
          b = a
          if b
            b.upcase
          end
        end
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'handles another flow sensitive typing if correctly' do
      checker = type_checker(%(
        class A
          # @param e [String]
          # @param f [String]
          # @return [void]
          def d(e, f:); end

          # @return [void]
          def a
            c = rand ? nil : "foo"
            if c
              d(c, f: c)
            end
          end
        end
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'respects pin visibility' do
      checker = type_checker(%(
        class Foo
          # Get the namespace's type (Class or Module).
          #
          # @param baz [Integer, nil]
          # @return [Integer, nil]
          def foo baz = 123
            return nil if baz.nil?
            baz
          end
        end
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'provides nil checking on calls from parameters without assignments' do
      checker = type_checker(%(
        # @param baz [String, nil]
        #
        # @return [String]
        def quux(baz)
          baz.upcase # ERROR: Unresolved call to upcase on String, nil
        end
      ))
      expect(checker.problems.map(&:message)).to eq(['#quux return type could not be inferred',
                                                     'Unresolved call to upcase on String, nil'])
    end

    it 'applies a yieldparam type declared on a block-form @overload' do
      checker = type_checker(%(
        # @overload build
        #   @return [String]
        # @overload build
        #   @yieldparam widget [String]
        #   @return [void]
        def build
          return 'hi' unless block_given?

          yield 'hi'
        end

        build do |w|
          w.upcase
        end
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'does not complain on array dereference' do
      checker = type_checker(%(
        # @param idx [Integer] an index
        # @param arr [Array<Integer>] an array of integers
        #
        # @return [void]
        def foo(idx, arr)
          arr[idx]
        end
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'understands local evaluation with ||= removes nil from lhs type' do
      checker = type_checker(%(
        class Foo
          def initialize
            @bar = nil
          end

          # @return [Integer]
          def bar
            @bar ||= 123
          end
        end
      ))

      expect(checker.problems.map(&:message)).to eq([])
    end

    it 'complains on bad @type assignment' do
      checker = type_checker(%(
        # @type [Integer]
        c = Class.new
      ))
      expect(checker.problems.map(&:message))
        .to eq ['Declared type Integer does not match inferred type Class for variable c']
    end

    it 'does not complain on another variant of Class.new' do
      checker = type_checker(%(
        class Class
          # @return [self]
          def self.blah
            new
          end
        end
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'does not complain on indirect Class.new', skip: 'hangs in a loop currently' do
      checker = type_checker(%(
        class Foo < Class; end
        Foo.new
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'reports unneeded @sg-ignore tags' do
      checker = type_checker(%(
        class Foo
          # @sg-ignore
          # @return [void]
          def bar; end
        end
      ))
      expect(checker.problems.map(&:message)).to eq(['Unneeded @sg-ignore comment'])
    end

    it 'reports missing return tags' do
      checker = type_checker(%(
        class Foo
          def bar; end
        end
      ))
      expect(checker.problems).to be_one
      expect(checker.problems.first.message).to include('Missing @return tag')
    end

    it 'strips nil from an or-expression fallback in a conditional branch' do
      checker = type_checker(%(
        class Container
          # @param m [Module, nil]
          # @param expected [Module]
          # @return [Boolean]
          def check(m, expected)
            if m.nil?
              fallback
            else
              m <= expected || fallback
            end
          end

          # @return [Boolean]
          def fallback
            true
          end
        end
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'calls out keyword issues even when required arg count matches' do
      checker = type_checker(%(
        # @param a [String]
        # @param b [String]
        # @return [void]
        def foo(a = 'foo', b:); end

        # @return [void]
        def bar
         foo('baz')
        end
      ))
      expect(checker.problems.map(&:message)).to include('Call to #foo is missing keyword argument b')
    end

    it 'understands complex use of self' do
      checker = type_checker(%(
        class A
          # @param other [self]
          #
          # @return [void]
          def foo other; end

          # @param other [self]
          #
          # @return [void]
          def bar(other); end
        end

        class B < A
          def bar(other)
            foo(other)
          end
        end
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'calls out type issues even when keyword issues are there' do
      pending('fixes to arg vs param checking algorithm')

      checker = type_checker(%(
        # @param a [String]
        # @param b [String]
        # @return [void]
        def foo(a = 'foo', b:); end

        # @return [void]
        def bar
         foo(123)
        end
      ))
      expect(checker.problems.map(&:message))
        .to include('Wrong argument type for #foo: a expected String, received 123')
    end

    it 'calls out keyword issues even when arg type issues are there' do
      checker = type_checker(%(
        # @param a [String]
        # @param b [String]
        # @return [void]
        def foo(a = 'foo', b:); end

        # @return [void]
        def bar
         foo(123)
        end
      ))
      expect(checker.problems.map(&:message)).to include('Call to #foo is missing keyword argument b')
    end

    it 'calls out missing args after a defaulted param' do
      checker = type_checker(%(
        # @param a [String]
        # @param b [String]
        # @return [void]
        def foo(a = 'foo', b); end

        # @return [void]
        def bar
         foo(123)
        end
      ))
      expect(checker.problems.map(&:message)).to include('Not enough arguments to #foo')
    end

    it 'reports missing param tags' do
      checker = type_checker(%(
        class Foo
          # @return [void]
          def bar baz
          end
        end
      ))
      expect(checker.problems).to be_one
      expect(checker.problems.first.message).to include('Missing @param tag')
    end

    it 'reports missing param and return tags on writers when instance variable type not defined' do
      checker = type_checker(%(
        class Foo
          attr_writer :bar
        end
      ))
      expect(checker.problems.map(&:message)).to include('Missing @param tag for value on Foo#bar=')
      expect(checker.problems.map(&:message)).to include('Missing @return tag for Foo#bar=')
    end

    it 'reports missing return tags on readers when instance variable type not defined' do
      checker = type_checker(%(
        class Foo
          attr_reader :bar
        end
      ))
      expect(checker.problems).to be_one
      expect(checker.problems.first.message).to include('Missing @return tag')
    end

    it 'ignores missing return tags on readers when instance variable type not defined' do
      checker = type_checker(%(
        class Foo
          # @param bar [String]
          def initialize(bar)
            @bar = bar
          end

          attr_reader :bar
        end
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'ignores missing param and return tags on writers when instance variable type defined' do
      checker = type_checker(%(

        class Foo
          # @param bar [String]
          def initialize(bar)
            @bar = bar
          end

          attr_writer :bar
        end
        class Bar
          # @param baz [String]
          def initialize(baz)
            @baz = baz
          end
        end
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'reports missing kwoptarg param tags' do
      checker = type_checker(%(
        class Foo
          # @return [void]
          def bar(baz: 0); end
        end
      ))
      expect(checker.problems).to be_one
      expect(checker.problems.first.message).to include('Missing @param tag')
    end

    it 'ignores optional params' do
      checker = type_checker(%(
        class Foo
          # @return [void]
          def bar *args
          end
        end
      ))
      expect(checker.problems).to be_empty
    end

    it 'ignores optional keyword params' do
      checker = type_checker(%(
        class Foo
          # @return [void]
          def bar **opts
          end
        end
      ))
      expect(checker.problems).to be_empty
    end

    it 'ignores untagged block params' do
      checker = type_checker(%(
        class Foo
          # @return [void]
          def bar &block
          end
        end
      ))
      expect(checker.problems).to be_empty
    end

    it 'does not need fully specified container types' do
      checker = type_checker(%(
        class Foo
          # @param foo [Array<String>]
          # @return [void]
          def bar foo: []; end

          # @param bing [Array]
          # @return [void]
          def baz(bing)
            bar(foo: bing)
            generic_values = [1,2,3].map(&:to_s)
            bar(foo: generic_values)
          end
        end
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'treats a parameter type of undefined as not provided' do
      checker = type_checker(%(
        class Foo
          # @param foo [Array<String>]
          # @return [void]
          def bar foo: []; end

          # @param bing [Array<undefind>]
          # @return [void]
          def baz(bing)
            bar(foo: bing)
            generic_values = [1,2,3].map(&:to_s)
            bar(foo: generic_values)
          end
        end
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'ignores generic resolution failure with no generic tag' do
      checker = type_checker(%(
        class Foo
          # @param foo [Class<String>]
          # @return [void]
          def bar foo:; end

          # @param bing [Class<generic<T>>]
          # @return [void]
          def baz(bing)
            bar(foo: bing)
          end
        end
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'ignores undefined resolution failures' do
      checker = type_checker(%(
        class Foo
          # @generic T
          # @param klass [Class<undefined>>]
          # @return [Set<generic<T>>]
          def pins_by_class klass; [].to_set; end
        end
        class Bar
          # @return [Enumerable<Integer>]
          def block_pins
            foo = Foo.new
            foo.pins_by_class(Integer)
          end
        end
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'ignores generic resolution failures from current Solargraph limitation' do
      checker = type_checker(%(
        class Foo
          # @generic T
          # @param klass [Class<generic<T>>]
          # @return [Set<generic<T>>]
          def pins_by_class klass; [].to_set; end
        end
        class Bar
          # @return [Enumerable<Integer>]
          def block_pins
            foo = Foo.new
            foo.pins_by_class(Integer)
          end
        end
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'ignores unresolved method-scoped generics returned from a bare yield' do
      checker = type_checker(%(
        class Repro
          # @generic T
          # @yieldreturn [generic<T>]
          # @return [generic<T>]
          def call
            yield
          end
        end
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'derives a method-scoped generic return type from a block result' do
      checker = type_checker(%(
        class Repro
          # @generic T
          # @yieldreturn [generic<T>]
          # @return [generic<T>]
          def call
            yield
          end
        end
        # @type [String]
        x = Repro.new.call { 123 }
        x
      ))
      expect(checker.problems.map(&:message))
        .to eq(['Declared type String does not match inferred type Integer for variable x'])
    end

    it 'ignores generic resolution failures with only one arg' do
      checker = type_checker(%(
        # @generic T
        # @param path [String]
        # @param klass [Class<generic<T>>]
        # @return [void]
        def code_object_at path, klass = Integer
        end
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'does not complain on select { is_a? } pattern' do
      checker = type_checker(%(
        # @param arr [Enumerable<Object>}
        # @return [Enumerable<Integer>]
        def downcast_arr(arr)
          arr.select { |pin| pin.is_a?(Integer) }
        end
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'does not complain on adding nil to types via return value' do
      checker = type_checker(%(
        # @param bar [Integer]
        # @return [Integer, nil]
        def foo(bar)
          bar
        end
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'does not complain on adding nil to types via select' do
      checker = type_checker(%(
        # @return [Float, nil]}
        def bar; rand; end

        # @param arr [Enumerable<Object>}
        # @return [Integer, nil]
        def downcast_arr(arr)
          # @type [Object, nil]
          foo = arr.select { |pin| pin.is_a?(Integer) && bar }.last
          foo
        end
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'inherits param tags from superclass methods' do
      checker = type_checker(%(
        class Foo
          # @param arg [Integer]
          # @return [void]
          def meth arg
          end
        end

        class Bar < Foo
          def meth arg
          end
        end
      ))
      expect(checker.problems).to be_empty
    end

    it 'understands Open3 methods' do
      checker = type_checker(%(
        require 'open3'

        # @return [void]
        def run_command
          # @type [Hash{String => String}]
          foo = {'foo' => 'bar'}
          Open3.capture2e(foo, 'ls', chdir: '/tmp')
        end
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    context 'with class name available in more than one gate' do
      let(:checker) do
        type_checker(%(
          module Foo
            module Bar
              class Symbol
              end
            end
          end

          module Foo
            module Baz
              class Quux
                # @return [void]
                def foo
                  objects_by_class(Bar::Symbol)
                end

                # @generic T
                # @param klass [Class<generic<T>>]
                # @return [Set<generic<T>>]
                def objects_by_class klass
                  # @type [Set<generic<T>>]
                  s = Set.new
                  s
                end
              end
            end
          end
        ))
      end

      it 'resolves class name correctly in generic resolution' do
        expect(checker.problems.map(&:message)).to be_empty
      end
    end

    it 'resolves a generic type variable against a union @param type' do
      pending 'https://github.com/castwide/solargraph/issues/1276'
      checker = type_checker(%(
        # @generic A
        # @param arg [generic<A>, nil]
        # @return [generic<A>]
        def must_nilable(arg)
          raise ArgumentError, 'arg must not be nil' if arg.nil?

          arg
        end

        # @param arg [String, nil]
        # @return [Integer]
        def via_nilable(arg) = must_nilable(arg).length
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'resolves a generic type variable when both the @param and @return types are the same union' do
      checker = type_checker(%(
        # @generic A
        # @param arg [generic<A>, nil]
        # @return [generic<A>, nil]
        def maybe(arg)
          arg
        end

        # @param arg [String, nil]
        # @return [String, nil]
        def via(arg) = maybe(arg)
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'resolves a generic type variable against a union @param type with more than two members' do
      pending 'https://github.com/castwide/solargraph/issues/1276'
      checker = type_checker(%(
        # @generic A
        # @param arg [generic<A>, nil, Symbol]
        # @return [generic<A>]
        def must_not_nil_or_symbol(arg)
          raise ArgumentError, 'arg must not be nil or a Symbol' if arg.nil? || arg.is_a?(Symbol)

          arg
        end

        # @param arg [String, nil, Symbol]
        # @return [Integer]
        def via_triple(arg) = must_not_nil_or_symbol(arg).length
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'resolves a generic type variable against a union @param type through two layers of generic methods' do
      pending 'https://github.com/castwide/solargraph/issues/1276'
      checker = type_checker(%(
        # @generic A
        # @param arg [generic<A>, nil]
        # @return [generic<A>]
        def layer1(arg)
          raise ArgumentError, 'arg must not be nil' if arg.nil?

          arg
        end

        # @generic A
        # @param arg [generic<A>, nil]
        # @return [generic<A>]
        def layer2(arg) = layer1(arg)

        # @param arg [String, nil]
        # @return [Integer]
        def via_layers(arg) = layer2(arg).length
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'resolves constants inside modules inside classes' do
      checker = type_checker(%(
        class Bar
          module Foo
            CONSTANT = 'hi'
          end
        end

        class Bar
          include Foo

          # @return [String]
          def baz
            CONSTANT
          end
        end
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'handles "while foo" flow sensitive typing correctly' do
      checker = type_checker(%(
        # @param a [String, nil]
        # @return [void]
        def foo a = nil
          b = a
          while b
              b.upcase
              b = nil if rand > 0.5
          end
        end
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'does flow sensitive typing even inside a block' do
      checker = type_checker(%(
        class Quux
          # @param foo [String, nil]
          #
          # @return [void]
          def baz(foo)
            bar = foo
            [].each do
              bar.upcase unless bar.nil?
            end
          end
        end))

      expect(checker.problems.map(&:location).map(&:range).map(&:start)).to be_empty
    end

    it 'accepts ivar assignments and references with no intermediate calls as safe' do
      checker = type_checker(%(
        class Foo
          def initialize
            # @type [Integer, nil]
            @foo = nil
          end

          # @return [void]
          def twiddle
            @foo = nil if rand if rand > 0.5
          end

          # @return [Integer]
          def bar
            @foo = 123
            out = @foo.round
            twiddle
            out
          end
      ))

      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'resolves self correctly in chained method calls' do
      checker = type_checker(%(
        class Foo
          # @param other [self]
          #
          # @return [Symbol, nil]
          def bar(other)
            # @type [Symbol, nil]
            baz(other)
          end

          # @param other [self]
          #
          # @sg-ignore Missing @return tag
          # @return [undefined]
          def baz(other); end
        end
      ))

      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'assumes calls between an ivar assignment and its read do not reassign it' do
      checker = type_checker(%(
        class Foo
          def initialize
            # @type [Integer, nil]
            @foo = nil
          end

          # @return [void]
          def twiddle
            @foo = nil if rand if rand > 0.5
          end

          # @return [Integer]
          def bar
            @foo = 123
            twiddle
            @foo.round
          end
        end
      ))

      expect(checker.problems.map(&:message)).to eq([])
    end

    it 'performs simple flow-sensitive typing on lvars' do
      checker = type_checker(%(
        class Foo
          # @param bar [Integer, nil]
          # @return [::Boolean, ::Integer]
          def foo bar
            !bar || bar.abs
          end
        end
      ))

      expect(checker.problems.map(&:message)).to eq([])
    end

    it 'performs simple flow-sensitive typing on ivars' do
      checker = type_checker(%(
        class Foo
          # @param bar [::Integer, nil]
          def initialize bar: nil
            @bar = bar
          end

          # @return [::Boolean, ::Integer]
          def foo
            !@bar || @bar.abs
          end
        end
      ))

      expect(checker.problems.map(&:message)).to eq([])
    end

    it 'performs complex flow-sensitive typing on ivars' do
      checker = type_checker(%(
        class Foo
          # @param bar [::Array<Integer>, nil]
          def initialize bar: nil
            @bar = bar
          end

          def maybe_bar?
            return !@bar.empty? if defined?(@bar) && @bar
            false
          end
        end
      ))

      expect(checker.problems.map(&:message)).to eq([])
    end

    it 'updates a parameter type after reassignment to a different non-literal type' do
      checker = type_checker(%(
        class Position
          # @return [Integer]
          def line
            1
          end
        end

        module PositionNormalizer
          # @param position [Position, Array(Integer, Integer)]
          # @return [Position]
          def self.normalize(position)
            Position.new
          end
        end

        # @param position [Position, Array(Integer, Integer)]
        # @return [Integer]
        def describe(position)
          position = PositionNormalizer.normalize(position)
          position.line
        end
      ))
      expect(checker.problems.map(&:message)).to eq([])
    end

    it 'does not treat a parameter reassignment inside a block as guaranteed to have run' do
      checker = type_checker(%(
        class Position
          # @return [Integer]
          def line
            1
          end
        end

        module PositionNormalizer
          # @param position [Position, Array(Integer, Integer)]
          # @return [Position]
          def self.normalize(position)
            Position.new
          end
        end

        # @param position [Position, Array(Integer, Integer)]
        # @return [Integer]
        def describe(position)
          [1].each { position = PositionNormalizer.normalize(position) }
          position.line
        end
      ))
      expect(checker.problems.map(&:message)).to eq([
                                                      '#describe return type could not be inferred',
                                                      'Unresolved call to line on Position, Array(Integer, Integer)'
                                                    ])
    end

    it 'still treats a conditional reassignment as guaranteed to have run for a use site inside the same branch' do
      checker = type_checker(%(
        # @param str [String]
        # @param num [Integer]
        # @param flag [Boolean]
        # @return [void]
        def conditional_reassign(str, num, flag)
          local = num
          if flag
            local = str
            local.upcase
          end
        end
      ))
      expect(checker.problems.map(&:message)).to eq([])
    end

    it 'narrows a variable assigned in the if condition' do
      checker = type_checker(%(
        # @param name [String]
        # @return [Integer]
        def limit_of(name)
          if (md = name.match(/\\[(.*)\\]/))
            md[1].to_i
          else
            0
          end
        end
      ))
      expect(checker.problems.map(&:message)).to eq([])
    end

    it 'narrows a variable assigned in the right side of an && condition' do
      checker = type_checker(%(
        # @param name [String, nil]
        # @return [Integer]
        def limit_of(name)
          if !name.nil? && (md = name.match(/\\[(.*)\\]/))
            md[1].to_i
          else
            0
          end
        end
      ))
      expect(checker.problems.map(&:message)).to eq([])
    end

    it 'does not narrow a variable assigned in the left side of an || condition' do
      checker = type_checker(%(
        # @param name [String]
        # @param fallback [Boolean]
        # @return [Integer]
        def limit_of(name, fallback)
          if (md = name.match(/\\[(.*)\\]/)) || fallback
            md[1].to_i
          else
            0
          end
        end
      ))
      expect(checker.problems.map(&:message)).to eq(['Unresolved call to []'])
    end

    it 'treats a variable assigned in the if condition as falsy in the else clause' do
      checker = type_checker(%(
        # @param name [String]
        # @return [Integer]
        def limit_of(name)
          if (md = name.match(/\\[(.*)\\]/))
            0
          else
            md[1].to_i
          end
        end
      ))
      # the falsy-only receiver renders as either `nil, false` or
      # `nil, Boolean` depending on literal handling; both mean narrowed
      expect(checker.problems.map(&:message))
        .to contain_exactly(a_string_matching(/\AUnresolved call to \[\] on nil, (false|Boolean)\z/))
    end

    it 'uses a branch-local reassignment at a use site later in the same branch' do
      checker = type_checker(%(
        # @param items [Array<String>, nil]
        # @return [void]
        def clean(items)
          if items.nil?
            items = fetch_items
            items.reject! { |i| i.empty? }
          end
        end

        # @return [Array<String>]
        def fetch_items; ['x']; end
      ))
      expect(checker.problems.map(&:message)).to eq([])
    end

    it 'does not use a reassignment made in a nested branch that may not run' do
      checker = type_checker(%(
        # @param items [Array<String>, nil]
        # @param flag [Boolean]
        # @return [void]
        def clean(items, flag)
          if items.nil?
            if flag
              items = fetch_items
            end
            items.reject! { |i| i.empty? }
          end
        end

        # @return [Array<String>]
        def fetch_items; ['x']; end
      ))
      expect(checker.problems.map(&:message)).to eq(['Unresolved call to reject! on nil'])
    end

    it 'does not use a branch-local reassignment at a use site before it' do
      checker = type_checker(%(
        # @param items [Array<String>, nil]
        # @return [void]
        def clean(items)
          if items.nil?
            items.reject! { |i| i.empty? }
            items = fetch_items
          end
        end

        # @return [Array<String>]
        def fetch_items; ['x']; end
      ))
      expect(checker.problems.map(&:message)).to eq(['Unresolved call to reject! on nil'])
    end

    it 'accumulates every fact an or-guard asserts about the same value' do
      checker = type_checker(%(
        # @param name [String, Integer, nil]
        # @return [String]
        def f(name)
          a = lookup(name)
          a = 'd' if a.nil? || a.is_a?(Integer)
          a
        end

        # @param name [String, Integer, nil]
        # @return [String, Integer, nil]
        def lookup(name); end
      ))
      expect(checker.problems.map(&:message)).to eq([])
    end

    it 'narrows a nil-guarded default behind an or-guard with three operands' do
      checker = type_checker(%(
        # @param name [String, nil]
        # @return [String]
        def f(name)
          a = lookup(name)
          a = 'd' if a.nil? || a.empty? || a == 'x'
          a
        end

        # @param name [String, nil]
        # @return [String, nil]
        def lookup(name); end
      ))
      expect(checker.problems.map(&:message)).to eq([])
    end

    it 'narrows a nil-guarded default behind an or-guard with four operands' do
      checker = type_checker(%(
        # @param name [String, nil]
        # @return [String]
        def f(name)
          a = lookup(name)
          a = 'd' if a.nil? || a.empty? || a == 'x' || a == 'y'
          a
        end

        # @param name [String, nil]
        # @return [String, nil]
        def lookup(name); end
      ))
      expect(checker.problems.map(&:message)).to eq([])
    end

    # Soundness controls for the or-guard narrowing above. `¬(x || y)` implies
    # every operand is false, so the guard's false path may narrow any variable
    # it tests - but the guard's TRUE path only reassigns `a`, so nothing may be
    # concluded about a second variable the guard happens to mention.
    it 'does not narrow a second variable an or-guard tests but never reassigns' do
      checker = type_checker(%(
        # @param name [String, nil]
        # @return [String]
        def f(name)
          a = lookup(name)
          b = lookup(name)
          a = 'd' if a.nil? || b.nil?
          b
        end

        # @param name [String, nil]
        # @return [String, nil]
        def lookup(name); end
      ))
      expect(checker.problems.map(&:message))
        .to include(a_string_matching(/Declared return type ::String does not match/))
    end

    it 'does not narrow when the or-guard never tests the variable at all' do
      checker = type_checker(%(
        # @param name [String, nil]
        # @param flag [Boolean]
        # @return [String]
        def f(name, flag)
          a = lookup(name)
          a = 'd' if flag || name.nil?
          a
        end

        # @param name [String, nil]
        # @return [String, nil]
        def lookup(name); end
      ))
      expect(checker.problems.map(&:message))
        .to include(a_string_matching(/Declared return type ::String does not match/))
    end

    it 'applies a modifier-if guard after the variable was reassigned' do
      checker = type_checker(%(
        # @param name [String]
        # @return [Integer, nil]
        def find(name)
          got = lookup(name)
          return got.length if got

          got = lookup(name)
          got.length if got
        end

        # @param name [String]
        # @return [String, nil]
        def lookup(name); name; end
      ))
      expect(checker.problems.map(&:message)).to eq([])
    end

    it 'applies a modifier-if guard after a reassignment whose block shadows the name' do
      checker = type_checker(%(
        # @param name [String]
        # @return [Integer, nil]
        def find(name)
          got = candidates.find { |got| got == name }
          return got.length if got

          got = candidates.find { |got| got != name }
          got.length if got
        end

        # @return [Array<String>]
        def candidates; []; end
      ))
      expect(checker.problems.map(&:message)).to eq([])
    end

    it 'keeps a guard fact in force until the variable is reassigned' do
      checker = type_checker(%(
        # @param name [String]
        # @return [Integer, nil]
        def find(name)
          got = lookup(name)
          return got.length if got

          got.length
        end

        # @param name [String]
        # @return [String, nil]
        def lookup(name); name; end
      ))
      expect(checker.problems.map(&:message))
        .to contain_exactly(a_string_matching(/\AUnresolved call to length on nil, (false|Boolean)\z/))
    end

    it 'does not apply a guard fact past a reassignment that only runs in a branch' do
      checker = type_checker(%(
        # @param name [String]
        # @param flag [Boolean]
        # @return [Integer, nil]
        def find(name, flag)
          got = lookup(name)
          return got.length if got

          if flag
            got = lookup(name)
          end
          got.length
        end

        # @param name [String]
        # @return [String, nil]
        def lookup(name); name; end
      ))
      expect(checker.problems.map(&:message))
        .to contain_exactly(a_string_matching(/\AUnresolved call to length on nil, (false|Boolean)\z/))
    end

    it 'narrows a nil-guarded default after the modifier if' do
      checker = type_checker(%(
        # @param tasks [Array<String>, nil]
        # @return [void]
        def guarded_default(tasks)
          tasks = ['a'] if tasks.nil?
          tasks.each { |t| puts t }
        end
      ))
      expect(checker.problems.map(&:message)).to eq([])
    end

    it 'narrows a nil-guarded default after a non-modifier if' do
      checker = type_checker(%(
        # @param tasks [Array<String>, nil]
        # @return [void]
        def guarded_default(tasks)
          if tasks.nil?
            tasks = ['a']
          end
          tasks.each { |t| puts t }
        end
      ))
      expect(checker.problems.map(&:message)).to eq([])
    end

    it 'narrows a guarded default assigned in an unless modifier' do
      checker = type_checker(%(
        # @param tasks [Array<String>, nil]
        # @return [void]
        def guarded_default(tasks)
          tasks = ['a'] unless tasks
          tasks.each { |t| puts t }
        end
      ))
      expect(checker.problems.map(&:message)).to eq([])
    end

    it 'narrows a guarded default assigned in an else clause' do
      checker = type_checker(%(
        # @param tasks [Array<String>, nil]
        # @return [void]
        def guarded_default(tasks)
          if !tasks.nil?
            puts 'have tasks'
          else
            tasks = ['a']
          end
          tasks.each { |t| puts t }
        end
      ))
      expect(checker.problems.map(&:message)).to eq([])
    end

    it 'narrows only the reassigned variable when an or-condition guards it' do
      checker = type_checker(%(
        # @param xs [Array<String>, nil]
        # @param ys [Array<String>, nil]
        # @return [void]
        def or_guard(xs, ys)
          xs = ['a'] if xs.nil? || ys.nil?
          xs.each { |t| puts t }
          ys.each { |t| puts t }
        end
      ))
      expect(checker.problems.map(&:message)).to eq(['Unresolved call to each on Array<String>, nil'])
    end

    it 'keeps nil in the type when the guard tests something other than the variable' do
      checker = type_checker(%(
        # @param tasks [Array<String>, nil]
        # @param flag [Boolean]
        # @return [void]
        def unrelated_guard(tasks, flag)
          tasks = ['a'] if flag
          tasks.each { |t| puts t }
        end
      ))
      expect(checker.problems.map(&:message)).to eq(['Unresolved call to each on Array<String>, nil'])
    end

    it 'keeps nil in the type when the nil guard does not reassign the variable' do
      checker = type_checker(%(
        # @param tasks [Array<String>, nil]
        # @return [void]
        def no_reassignment(tasks)
          puts 'hi' if tasks.nil?
          tasks.each { |t| puts t }
        end
      ))
      expect(checker.problems.map(&:message)).to eq(['Unresolved call to each on Array<String>, nil'])
    end

    it 'keeps nil in the type when the guarded assignment is itself conditional' do
      checker = type_checker(%(
        # @param tasks [Array<String>, nil]
        # @param flag [Boolean]
        # @return [void]
        def nested_conditional_assign(tasks, flag)
          if tasks.nil?
            tasks = ['a'] if flag
          end
          tasks.each { |t| puts t }
        end
      ))
      expect(checker.problems.map(&:message)).to eq(['Unresolved call to each on Array<String>, nil'])
    end

    it 'does not let a loop-body reassignment override a reference textually before it' do
      checker = type_checker(%(
        # @param str [String]
        # @param num [Integer]
        # @param flag [Boolean]
        # @return [void]
        def loop_reassign(str, num, flag)
          local = num
          while flag
            local.abs
            local = str
          end
        end
      ))
      expect(checker.problems.map(&:message)).to eq([])
    end

    it 'updates a local variable type after reassignment to a different literal type' do
      checker = type_checker(%(
        # @return [void]
        def run
          local = 5
          local = 'hello'
          local.upcase
          nil
        end
      ))
      expect(checker.problems.map(&:message)).to eq([])
    end

    it 'updates an instance variable type after reassignment in the same method' do
      checker = type_checker(%(
        class Foo
          # @return [void]
          def run
            @ivar = 5
            @ivar = 'hello'
            @ivar.upcase
            nil
          end
        end
      ))
      expect(checker.problems.map(&:message)).to eq([])
    end

    it 'narrows an ivar assigned in an unless guard on the ivar' do
      checker = type_checker(%(
        class Foo
          def initialize
            @x = nil
          end

          # @return [void]
          def run
            unless @x
              @x = 'a'
              @x.upcase
            end
          end
        end
      ))
      expect(checker.problems.map(&:message)).to eq([])
    end

    it 'applies a guard after an ivar assignment to that assignment' do
      checker = type_checker(%(
        class Early
          def initialize
            @x = :early
          end
        end

        class Foo
          def initialize
            @x = 1.5
          end

          # @return [String, nil]
          def maybe; end

          # @return [void]
          def run
            @x = maybe
            return unless @x
            @x.upcase
          end
        end
      ))
      expect(checker.problems.map(&:message)).to eq([])
    end

    it 'resolves a self-referential reassignment against the pre-assignment type' do
      checker = type_checker(%(
        class Repro
          # @param x [String]
          # @return [Integer]
          def foo(x)
            x = x.length
          end
        end
      ))
      expect(checker.problems.map(&:message)).to eq([])
    end

    it 'resolves an ivar type when it is assigned only in an ancestor class method' do
      checker = type_checker(%(
        class WidgetBase
          # @return [void]
          def run
            @name = 'set-in-run'
          end
        end

        class Widget < WidgetBase
          # @return [void]
          def test_no_block
            run
            puts @name.upcase
          end
        end
      ))

      expect(checker.problems.map(&:message)).to eq([])
    end

    it 'resolves an ivar type when it is assigned and read within the same class' do
      checker = type_checker(%(
        class Widget
          # @return [void]
          def run
            @name = 'set-in-run'
          end

          # @return [void]
          def test_no_block
            run
            puts @name.upcase
          end
        end
      ))

      expect(checker.problems.map(&:message)).to eq([])
    end

    it 'resolves an ivar type across files when it is assigned only in an ancestor class method' do
      base = Solargraph::Source.load_string(%(
        class WidgetBase
          # @return [void]
          def run
            @name = 'set-in-run'
          end
        end
      ), 'widget_base.rb')
      sub = Solargraph::Source.load_string(%(
        class Widget < WidgetBase
          # @return [void]
          def test_no_block
            run
            puts @name.upcase
          end
        end
      ), 'widget.rb')
      api_map = Solargraph::ApiMap.new
      api_map.catalog(Solargraph::Bench.new(source_maps: [
                                              Solargraph::SourceMap.map(base),
                                              Solargraph::SourceMap.map(sub)
                                            ]))
      checker = described_class.new('widget.rb', api_map: api_map, level: :strong)

      expect(checker.problems.map(&:message)).to eq([])
    end

    it 'supports !@x.nil && @x.y' do
      checker = type_checker(%(
        class Bar
          # @param foo [String, nil]
          def initialize(foo)
            @foo = foo
          end

          def foo?
            !@foo.nil? && @foo.upcase == 'FOO'
          end
        end
      ))
      expect(checker.problems.map(&:message)).to eq([])
    end

    it 'infers a Boolean return from !!(x.nil? || x < n) on a nilable param' do
      checker = type_checker(%(
        # @param val [Integer, nil]
        # @return [Boolean]
        def check?(val)
          !!(val.nil? || val < 5)
        end
      ))
      expect(checker.problems.map(&:message)).to eq([])
    end

    it 'uses cast type instead of defined type' do
      checker = type_checker(%(
        # frozen_string_literal: true

        class Base; end

        class Subclass < Base
          # @return [String]
          attr_reader :bar
        end

        class Foo
          # @param bases [::Array<Base>]
          # @return [void]
          def baz(bases)
            # @param sub [Subclass]
            bases.each do |sub|
              puts sub.bar
            end
          end
        end
      ))

      # expect 'sub' to be treated as 'Subclass' inside the block, and
      # an error when trying to declare sub as Subclass
      expect(checker.problems.map(&:message)).not_to include('Unresolved call to bar on Base')
    end

    it 'resolves the operators TrueClass and FalseClass share on Boolean' do
      checker = type_checker(%(
        class Foo
          # @return [Boolean]
          def flag; true; end

          # @return [Boolean]
          def combined
            flag & flag
          end
        end
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'accepts anonymous splat forwarding to super' do
      checker = type_checker(%(
        class Foo
          # @param arg [String]
          # @param kwarg [String]
          def initialize(arg, kwarg:); end
        end

        class FooProxy < Foo
          def initialize(*, **)
            super
          end
        end

        FooProxy.new('my arg', kwarg: 'my kwarg')
      ))
      expect(checker.problems.map(&:message)).to eq([])
    end

    it 'accepts ... forwarding' do
      checker = type_checker(%(
        class Foo
          # @param arg [String]
          # @param kwarg [String]
          def initialize(arg, kwarg:); end
        end

        class FooProxy < Foo
          def initialize(...)
            super(...)
          end
        end

        FooProxy.new('my arg', kwarg: 'my kwarg')
      ))
      expect(checker.problems.map(&:message)).to eq([])
    end

    it 'accepts ... forwarding from a class method to new' do
      checker = type_checker(%(
        class Base
          # @return [Array<String>]
          def self.load(...)
            new(...).load
          end

          # @return [Array<String>]
          def load
            []
          end
        end

        class Sub < Base
          # @param name [String]
          def initialize(name)
            super()
            @name = name
          end
        end

        Sub.load('foo')
      ))
      expect(checker.problems.map(&:message)).to eq([])
    end

    it 'accepts anonymous *, ** and & forwarding to a call' do
      checker = type_checker(%(
        class Foo
          # @param arg [String]
          # @param kwarg [String]
          # @return [void]
          def bar(arg, kwarg:); end

          # @return [void]
          def baz(*, **, &)
            bar(*, **, &)
          end
        end

        Foo.new.baz('my arg', kwarg: 'my kwarg')
      ))
      expect(checker.problems.map(&:message)).to eq([])
    end

    # TypeChecker.load_string builds a bare ApiMap, so a gem's own pins -
    # Forwardable's def_delegators among them - are not available. Cataloging a
    # Bench with external_requires loads just the gems named in `requires`.
    #
    # @param code [String]
    # @param requires [::Array<String>]
    # @return [Solargraph::TypeChecker]
    def type_checker_with_gems code, requires
      rules = Solargraph::TypeChecker::Rules.new(:strong, {})
      api_map = Solargraph::ApiMap.new(loose_unions: !rules.require_all_unique_types_support_call?)
      source = Solargraph::Source.load_string(code, 'test.rb')
      bench = Solargraph::Bench.new(source_maps: [Solargraph::SourceMap.map(source)],
                                    external_requires: requires)
      api_map.catalog bench
      Solargraph::TypeChecker.new('test.rb', api_map: api_map, level: :strong, rules: rules)
    end

    it 'resolves methods delegated from an instance variable' do
      checker = type_checker_with_gems(%(
        require 'forwardable'

        class Records
          # @return [Integer]
          def size; 3; end
        end

        class Holder
          extend Forwardable

          def_delegators :@records, :size

          # @return [void]
          def initialize
            # @type [Records]
            @records = Records.new
          end

          # @return [Integer]
          def total
            size
          end
        end
      ), ['forwardable'])
      expect(checker.problems).to be_empty
    end

    it 'resolves methods delegated from a class variable' do
      checker = type_checker_with_gems(%(
        require 'forwardable'

        class Records
          # @return [Integer]
          def size; 3; end
        end

        class Holder
          extend Forwardable

          def_delegators :@@records, :size

          # @type [Records]
          @@records = Records.new

          # @return [Integer]
          def total
            size
          end
        end
      ), ['forwardable'])
      expect(checker.problems).to be_empty
    end

    it 'resolves methods delegated through another method' do
      checker = type_checker_with_gems(%(
        require 'forwardable'

        class Records
          # @return [String]
          def label; 'x'; end
        end

        class Holder
          extend Forwardable

          def_delegators :records, :label

          # @return [Records]
          def records
            Records.new
          end

          # @return [String]
          def name
            label
          end
        end
      ), ['forwardable'])
      expect(checker.problems).to be_empty
    end

    it 'takes the @!method tag for a delegation whose receiver does not resolve' do
      checker = type_checker_with_gems(%(
        require 'forwardable'

        class Context
        end

        class Holder
          extend Forwardable

          # @return [Context]
          def context
            Context.new
          end

          # @!method label
          #   @return [String]
          def_delegators :context, :label
        end
      ), ['forwardable'])
      expect(checker.problems).to be_empty
    end

    it 'reports the receiver, not the delegation, when neither declares a type' do
      checker = type_checker_with_gems(%(
        require 'forwardable'

        class Records
          # @return [String]
          def label; 'x'; end
        end

        class Holder
          extend Forwardable

          def records
            @records
          end

          def_delegators :records, :label
        end
      ), ['forwardable'])
      expect(checker.problems.map(&:message)).to contain_exactly('Missing @return tag for Holder#records')
    end

    it 'resolves a delegated method given an alias' do
      checker = type_checker_with_gems(%(
        require 'forwardable'

        class Records
          # @return [Integer]
          def size; 3; end
        end

        class Holder
          extend Forwardable

          def_delegator :@records, :size, :count

          # @return [void]
          def initialize
            # @type [Records]
            @records = Records.new
          end

          # @return [Integer]
          def total
            count
          end
        end
      ), ['forwardable'])
      expect(checker.problems).to be_empty
    end

    it 'passes arguments and blocks through a delegated method' do
      checker = type_checker_with_gems(%(
        require 'forwardable'

        class Records
          # @param n [Integer]
          # @return [String]
          def at(n); 'x'; end

          # @yieldparam item [String]
          # @return [Array<String>]
          def each_item(&blk); ['a'].each(&blk); end
        end

        class Holder
          extend Forwardable

          def_delegators :@records, :at, :each_item

          # @return [void]
          def initialize
            # @type [Records]
            @records = Records.new
          end

          # @return [String]
          def first_at
            at(0)
          end

          # @return [Array<String>]
          def items
            each_item { |item| item.upcase }
          end
        end
      ), ['forwardable'])
      expect(checker.problems).to be_empty
    end

    it 'does not delegate without extending Forwardable' do
      checker = type_checker_with_gems(%(
        require 'forwardable'

        class Records
          # @return [Integer]
          def size; 3; end
        end

        class Holder
          def_delegators :@records, :size

          # @return [void]
          def initialize
            # @type [Records]
            @records = Records.new
          end

          # @return [Integer]
          def total
            size
          end
        end
      ), ['forwardable'])
      expect(checker.problems.map(&:message)).to include('Unresolved call to size')
    end

    it 'does not report the statement that declares a delegation or an alias' do
      checker = type_checker_with_gems(%(
        require 'forwardable'

        class Widget
          extend Forwardable

          # @return [String]
          def name; 'x'; end

          alias_method :title, :name

          def_delegators :@parts, :size

          # @return [void]
          def initialize
            # @type [Array<String>]
            @parts = []
          end

          # @return [String]
          def label
            title
          end

          # @return [Integer]
          def count
            size
          end
        end
      ), ['forwardable'])
      expect(checker.problems).to be_empty
    end

    context 'with a @type tag on a local narrowed by later branches' do
      # @param tag [String]
      # @return [String]
      def narrowed_local_code tag
        %(
          module Ns
            class Chain
              # @return [Integer]
              def node
                1
              end
            end
          end

          class Checker
            # @param chain [Ns::Chain]
            # @param flag [Boolean]
            # @return [void]
            def foo chain, flag
              # @type [#{tag}]
              argchain = chain
              if flag
                1
              elsif argchain
                argchain.node
              elsif flag.nil?
                2
              end
            end
          end
        )
      end

      # @param code [String]
      # @return [Integer]
      def declaration_line code
        code.lines.index { |line| line.include?('argchain = chain') }
      end

      it 'reports nothing on the declaration line when the tag resolves' do
        code = narrowed_local_code('Ns::Chain')
        problems = type_checker(code).problems.select do |problem|
          problem.location.range.start.line == declaration_line(code)
        end
        expect(problems.map(&:message)).to be_empty
      end

      it 'reports an unresolvable tag once, on the declaration line' do
        code = narrowed_local_code('Ns::Nope')
        problems = type_checker(code).problems.select do |problem|
          problem.message.start_with?('Unresolved type')
        end
        expect(problems.map(&:message)).to eq(['Unresolved type Ns::Nope for variable argchain'])
        expect(problems.first.location.range.start.line).to eq(declaration_line(code))
      end
    end

    it 'resolves calls on variables typed by inline rbs assertions' do
      checker = type_checker(%(
        class Foo
          # @return [String, nil]
          def bar
            names = [] #: Array[String]
            names.first&.upcase
          end
        end
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'accepts tuple and hash variables typed by inline rbs assertions' do
      checker = type_checker(%(
        class Foo
          # @return [String, Integer, nil]
          def first
            pair = ['a', 1] #: [String, Integer]
            pair.first
          end

          # @return [Integer, nil]
          def count
            opts = { 'a' => 1 } #: Hash[String, Integer]
            opts['a']
          end
        end
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end

    it 'complains on an inline rbs assertion that does not match' do
      checker = type_checker(%(
        x = 'x'.size #: String
      ))
      expect(checker.problems.map(&:message))
        .to eq ['Declared type String does not match inferred type Integer for variable x']
    end

    it 'complains on an inline rbs assertion that removes nil' do
      checker = type_checker(%(
        x = ENV['A'] #: String
      ))
      expect(checker.problems.map(&:message))
        .to eq ['Declared type String does not match inferred type String, nil for variable x']
    end

    it 'resolves calls on class variables in a namespace body' do
      checker = type_checker(%(
        module Foo
          @@bar = 'bar'
          @@bar.upcase
        end
      ))
      expect(checker.problems.map(&:message)).to be_empty
    end
  end
end
