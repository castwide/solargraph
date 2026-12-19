# frozen_string_literal: true

require 'tmpdir'
require 'open3'

describe Solargraph::Plugin::ActiveSupport do
  # @param namespace [String]
  # @param code [String]
  # @return [Array<Solargraph::Pin::Method>]
  def method_pins_for namespace, code
    Solargraph::SourceMap.load_string(code).pins.select do |pin|
      pin.is_a?(Solargraph::Pin::Method) && pin.namespace == namespace
    end
  end

  # @return [Array<Array(String, Symbol)>]
  def accessors pins
    pins.map { |pin| [pin.name, pin.context.scope] }.sort
  end

  describe 'ClassMethods' do
    let(:source) do
      Solargraph::Source.load_string(%(
        module Support
          module Callbacks
            extend ActiveSupport::Concern
            module ClassMethods
              def set_callback; end
            end
          end
        end

        module Job
          module Callbacks
            extend ActiveSupport::Concern
            include Support::Callbacks
            module ClassMethods
              def before_perform; end
            end
          end

          class Base
            include Callbacks
          end
        end

        # Workspace: Unresolved call to before_perform
        Job::Base.before_perform
        # Unresolved call to set_callback (in workspace source too)
        Job::Base.set_callback
      ), 'test.rb')
    end
    let(:api_map) { Solargraph::ApiMap.new.map(source) }

    context 'with the activesupport gem' do
      before do
        # rubocop:disable-next RSpec/AnyInstance
        allow_any_instance_of(Solargraph::External).to receive(:configured_gem_names).and_return(['activesupport'])
      end

      it 'adds extend references' do
        pins = api_map.get_methods('Job::Base', scope: :class)
        expect(pins.map(&:path)).to include('Support::Callbacks::ClassMethods#set_callback')
        expect(pins.map(&:path)).to include('Job::Callbacks::ClassMethods#before_perform')
      end

      it 'extends each ClassMethods module of a deep include chain once' do
        chain = Solargraph::Source.load_string(%(
          module A
            module ClassMethods
              def from_a; end
            end
          end

          module B
            include A
            module ClassMethods
              def from_b; end
            end
          end

          module C
            include B
            module ClassMethods
              def from_c; end
            end
          end

          module D
            include C
            module ClassMethods
              def from_d; end
            end
          end

          class Foo
            include D
          end
        ), 'chain.rb')
        chain_map = Solargraph::ApiMap.new.map(chain)
        extends = chain_map.pins.grep(Solargraph::Pin::Reference::Extend).select { |ref| ref.namespace == 'Foo' }
        expect(extends.map(&:name))
          .to contain_exactly('A::ClassMethods', 'B::ClassMethods', 'C::ClassMethods', 'D::ClassMethods')
        expect(chain_map.get_methods('Foo', scope: :class).map(&:path))
          .to include('A::ClassMethods#from_a', 'D::ClassMethods#from_d')
      end
    end

    context 'without the activesupport gem' do
      it 'skips without activesupport gem' do
        pins = api_map.get_methods('Job::Base', scope: :class)
        expect(pins.map(&:path)).not_to include('Support::Callbacks::ClassMethods#set_callback')
        expect(pins.map(&:path)).not_to include('Job::Callbacks::ClassMethods#before_perform')
      end
    end
  end

  describe 'attribute methods' do
    # @param namespace [String]
    # @param code [String]
    # @return [Array<Solargraph::Pin::Method>]
    def method_pins_for namespace, code
      source = Solargraph::Source.load_string(code)
      Solargraph::ApiMap.new
                        .map(source)
                        .pins
                        .select { |pin| pin.is_a?(Solargraph::Pin::Method) && pin.path&.start_with?(namespace) }
    end

    # @return [Array<Array(String, Symbol)>]
    def accessors pins
      pins.map { |pin| [pin.name, pin.context.scope] }.sort
    end

    context 'with the activesupport gem' do
      before do
        # rubocop:disable-next RSpec/AnyInstance
        allow_any_instance_of(Solargraph::External).to receive(:configured_gem_names).and_return(['activesupport'])
      end

      it 'generates accessors for class_attribute' do
        pins = method_pins_for 'Foo', %(
          class Foo
            class_attribute :bar
          end
        )
        expect(accessors(pins)).to eq([
                                        ['bar', :class],
                                        ['bar', :instance],
                                        ['bar=', :class],
                                        ['bar=', :instance],
                                        ['bar?', :class],
                                        ['bar?', :instance]
                                      ])
      end

      it 'generates no accessors for class_attribute without arguments' do
        pins = method_pins_for 'Foo', %(
          class Foo
            class_attribute
            class_attribute :bar
          end
        )
        expect(accessors(pins)).to include(['bar', :class])
      end

      it 'generates accessors for multiple attributes' do
        pins = method_pins_for 'Foo', %(
          class Foo
            class_attribute :bar, :baz
          end
        )
        expect(pins.count { |pin| pin.name.start_with?('bar') }).to eq(6)
        expect(pins.count { |pin| pin.name.start_with?('baz') }).to eq(6)
      end

      it 'omits instance accessors when instance_accessor is false' do
        pins = method_pins_for 'Foo', %(
          class Foo
            class_attribute :bar, instance_accessor: false
          end
        )
        expect(accessors(pins)).to eq([
                                        ['bar', :class],
                                        ['bar=', :class],
                                        ['bar?', :class]
                                      ])
      end

      it 'omits instance writers when instance_writer is false' do
        pins = method_pins_for 'Foo', %(
          class Foo
            class_attribute :bar, instance_writer: false
          end
        )
        expect(accessors(pins)).to eq([
                                        ['bar', :class],
                                        ['bar', :instance],
                                        ['bar=', :class],
                                        ['bar?', :class],
                                        ['bar?', :instance]
                                      ])
      end

      it 'omits predicates when instance_predicate is false' do
        pins = method_pins_for 'Foo', %(
          class Foo
            class_attribute :bar, instance_predicate: false
          end
        )
        expect(accessors(pins)).to eq([
                                        ['bar', :class],
                                        ['bar', :instance],
                                        ['bar=', :class],
                                        ['bar=', :instance]
                                      ])
      end

      it 'keeps instance accessors when instance_accessor is not a literal boolean' do
        pins = method_pins_for 'Foo', %(
          class Foo
            class_attribute :bar, instance_accessor: Rails.env.test?
          end
        )
        expect(accessors(pins)).to eq([
                                        ['bar', :class],
                                        ['bar', :instance],
                                        ['bar=', :class],
                                        ['bar=', :instance],
                                        ['bar?', :class],
                                        ['bar?', :instance]
                                      ])
      end

      it 'marks generated accessors as attributes' do
        pins = method_pins_for 'Foo', %(
          class Foo
            class_attribute :bar
          end
        )
        expect(pins.all?(&:attribute?)).to be(true)
      end

      it 'gives class attribute writers a single parameter' do
        pins = method_pins_for 'Foo', %(
          class Foo
            class_attribute :bar
          end
        )
        writers = pins.select { |pin| pin.name == 'bar=' }
        expect(writers.size).to eq(2)
        expect(writers.all? { |pin| pin.parameters.map(&:name) == ['value'] }).to be(true)
      end

      it 'generates module and instance accessors for mattr_accessor' do
        pins = method_pins_for 'Foo', %(
          module Foo
            mattr_accessor :bar
          end
        )
        expect(accessors(pins)).to eq([
                                        ['bar', :class],
                                        ['bar', :instance],
                                        ['bar=', :class],
                                        ['bar=', :instance]
                                      ])
      end

      it 'treats cattr_accessor as mattr_accessor' do
        pins = method_pins_for 'Foo', %(
          class Foo
            cattr_accessor :bar, :baz
          end
        )
        expect(accessors(pins)).to eq([
                                        ['bar', :class],
                                        ['bar', :instance],
                                        ['bar=', :class],
                                        ['bar=', :instance],
                                        ['baz', :class],
                                        ['baz', :instance],
                                        ['baz=', :class],
                                        ['baz=', :instance]
                                      ])
      end

      it 'generates only readers for mattr_reader and cattr_reader' do
        %w[mattr_reader cattr_reader].each do |macro|
          pins = method_pins_for 'Foo', %(
            class Foo
              #{macro} :bar
            end
          )
          expect(accessors(pins)).to eq([['bar', :class], ['bar', :instance]])
        end
      end

      it 'generates only writers for mattr_writer and cattr_writer' do
        %w[mattr_writer cattr_writer].each do |macro|
          pins = method_pins_for 'Foo', %(
            class Foo
              #{macro} :bar
            end
          )
          expect(accessors(pins)).to eq([['bar=', :class], ['bar=', :instance]])
        end
      end

      it 'omits module attribute instance accessors when instance_accessor is false' do
        %w[mattr_accessor config_accessor].each do |macro|
          pins = method_pins_for 'Foo', %(
            class Foo
              #{macro} :bar, instance_accessor: false
            end
          )
          expect(accessors(pins)).to eq([['bar', :class], ['bar=', :class]])
        end
      end

      it 'omits module attribute instance readers when instance_reader is false' do
        %w[mattr_accessor config_accessor].each do |macro|
          pins = method_pins_for 'Foo', %(
            class Foo
              #{macro} :bar, instance_reader: false
            end
          )
          expect(accessors(pins)).to eq([['bar', :class], ['bar=', :class], ['bar=', :instance]])
        end
      end

      it 'omits module attribute instance writers when instance_writer is false' do
        %w[mattr_accessor config_accessor].each do |macro|
          pins = method_pins_for 'Foo', %(
            class Foo
              #{macro} :bar, instance_writer: false
            end
          )
          expect(accessors(pins)).to eq([['bar', :class], ['bar', :instance], ['bar=', :class]])
        end
      end

      it 'omits the instance reader of mattr_reader when instance_accessor is false' do
        pins = method_pins_for 'Foo', %(
          class Foo
            mattr_reader :bar, instance_accessor: false, default: 1
          end
        )
        expect(accessors(pins)).to eq([['bar', :class]])
      end

      it 'generates class and instance accessors for config_accessor' do
        pins = method_pins_for 'Foo', %(
          class Foo
            include ActiveSupport::Configurable
            config_accessor :bar
          end
        )
        expect(accessors(pins)).to eq([
                                        ['bar', :class],
                                        ['bar', :instance],
                                        ['bar=', :class],
                                        ['bar=', :instance]
                                      ])
      end

      it 'maps module attributes declared with a default block' do
        %w[mattr_accessor config_accessor].each do |macro|
          pins = method_pins_for 'Foo', %(
            class Foo
              #{macro}(:bar) { [] }
            end
          )
          expect(accessors(pins).map(&:first)).to eq(%w[bar bar bar= bar=])
        end
      end

      it 'makes module attribute accessors public after private' do
        pins = method_pins_for 'Foo', %(
          class Foo
            private
            mattr_accessor :bar
            config_accessor :baz
          end
        )
        expect(pins.map(&:visibility).uniq).to eq([:public])
      end

      it 'does not map module attributes declared on a singleton class' do
        pins = method_pins_for 'Foo', %(
          class Foo
            class << self
              mattr_accessor :bar
              config_accessor :baz
            end
          end
        )
        expect(pins).to be_empty
      end

      it 'skips module attribute names Rails rejects' do
        pins = method_pins_for 'Foo', %(
          class Foo
            mattr_accessor :"bad-name", :ok
          end
        )
        expect(pins.map(&:name).uniq).to eq(%w[ok ok=])
      end

      it 'maps module attributes declared in a concern included block onto the concern' do
        pins = method_pins_for 'Foo', %(
          module Foo
            extend ActiveSupport::Concern
            included do
              cattr_accessor :logger
            end
          end
        )
        expect(accessors(pins)).to eq([
                                        ['logger', :class],
                                        ['logger', :instance],
                                        ['logger=', :class],
                                        ['logger=', :instance]
                                      ])
      end

      it 'gives module attribute writers a single parameter' do
        pins = method_pins_for 'Foo', %(
          class Foo
            mattr_writer :bar
          end
        )
        expect(pins.all? { |pin| pin.parameters.map(&:name) == ['value'] }).to be(true)
      end

      it 'types accessors from a literal default' do
        pending 'Maybe not'
        %w[class_attribute mattr_accessor cattr_accessor mattr_reader mattr_writer config_accessor].each do |macro|
          pins = method_pins_for 'Foo', %(
            class Foo
              #{macro} :bar, default: false
            end
          )
          accessor_pins = pins.reject { |pin| pin.name.end_with?('?') }
          expect(accessor_pins.map { |pin| pin.return_type.to_s }.uniq).to eq(['Boolean']), macro
        end
      end

      it 'infers the type of each kind of literal default' do
        pending 'Maybe not'
        {
          '1' => 'Integer', '1.5' => 'Float', "'baz'" => 'String', ':baz' => 'Symbol',
          '[]' => 'Array', '{}' => 'Hash'
        }.each do |literal, type|
          pins = method_pins_for 'Foo', %(
            class Foo
              mattr_accessor :bar, default: #{literal}
            end
          )
          expect(pins.map { |pin| pin.return_type.to_s }.uniq).to eq([type]), literal
        end
      end

      it 'leaves accessors with a nil default untyped' do
        pins = method_pins_for 'Foo', %(
          class Foo
            mattr_accessor :bar, default: nil
          end
        )
        expect(pins.map(&:return_type).all?(&:undefined?)).to be(true)
        expect(pins.flat_map(&:parameters).map(&:return_type).all?(&:undefined?)).to be(true)
      end

      it 'types the writer parameter from a literal default' do
        pending 'Maybe not'
        %w[class_attribute mattr_accessor mattr_writer config_accessor].each do |macro|
          pins = method_pins_for 'Foo', %(
            class Foo
              #{macro} :bar, default: 1
            end
          )
          writers = pins.select { |pin| pin.name.end_with?('=') }
          expect(writers.flat_map(&:parameters).map { |param| param.return_type.to_s }.uniq).to eq(['Integer']), macro
        end
      end

      it 'leaves accessors with a non-literal default untyped' do
        pins = method_pins_for 'Foo', %(
          class Foo
            mattr_accessor :bar, default: Baz.new
          end
        )
        expect(pins.map(&:return_type).all?(&:undefined?)).to be(true)
      end

      it 'prefers an explicit @return tag to the default literal type' do
        pins = method_pins_for 'Foo', %(
          class Foo
            # @return [String, nil]
            mattr_accessor :bar, default: 1
          end
        )
        expect(pins.map { |pin| pin.return_type.to_s }.uniq).to eq(['String, nil'])
        writer_params = pins.select { |pin| pin.name.end_with?('=') }.flat_map(&:parameters)
        expect(writer_params.map { |param| param.return_type.to_s }).not_to include('Integer')
      end

      it 'resolves a literal default type through the ApiMap' do
        pending 'Maybe not'
        source = Solargraph::Source.load_string(%(
          class Foo
            cattr_accessor :bar, instance_accessor: false, default: false
          end
        ), 'test.rb')
        api_map = Solargraph::ApiMap.new
        api_map.map source
        %w[bar bar=].each do |name|
          pin = api_map.get_method_stack('Foo', name, scope: :class).first
          expect(pin.typify(api_map).to_s).to eq('Boolean'), name
        end
      end
    end

    context 'with activesupport among the workspace gem dependencies' do
      # @param dependencies [Array<String>]
      # @return [Solargraph::ApiMap]
      def catalog_with dependencies
        source_map = Solargraph::SourceMap.load_string(%(
          class Foo
            cattr_accessor :bar
          end
        ), 'test.rb')
        metagem = Solargraph::Metagem.new(name: 'foo', full_path: Dir.pwd, spec_file: nil, source: 'source at .',
                                          version: '1.0.0', require_paths: ['lib'], dependencies: dependencies)
        workspace = Solargraph::Workspace.new(metagem: metagem)
        Solargraph::ApiMap.new.catalog(Solargraph::Bench.new(source_maps: [source_map], workspace: workspace))
      end

      it 'generates accessors' do
        api_map = catalog_with(['activesupport'])
        expect(api_map.get_method_stack('Foo', 'bar', scope: :class).map(&:path)).to eq(['Foo.bar'])
      end

      it 'skips accessors without activesupport' do
        api_map = catalog_with([])
        expect(api_map.get_method_stack('Foo', 'bar', scope: :class)).to be_empty
      end
    end

    context 'with activesupport in the workspace bundle' do
      around do |example|
        Dir.mktmpdir do |dir|
          @root = dir
          example.run
        end
      end

      # A workspace whose bundle has a stand-in activesupport path gem,
      # kept outside the workspace so its files are not workspace sources
      #
      # @return [String] the workspace directory
      def write_workspace
        gem_dir = File.join(@root, 'activesupport')
        workspace_dir = File.join(@root, 'app')
        FileUtils.mkdir_p [File.join(gem_dir, 'lib'), workspace_dir]
        File.write File.join(gem_dir, 'lib', 'active_support.rb'), "module ActiveSupport; end\n"
        File.write File.join(gem_dir, 'activesupport.gemspec'), %(
          Gem::Specification.new do |s|
            s.name = 'activesupport'
            s.version = '0.0.1'
            s.summary = 'stand-in'
            s.authors = ['stand-in']
            s.files = ['lib/active_support.rb']
          end
        )
        File.write File.join(workspace_dir, 'Gemfile'), %(
          source 'https://rubygems.org'
          gem 'activesupport', path: '../activesupport'
        )
        File.write File.join(workspace_dir, 'foo.rb'), %(
          require 'active_support'

          class Foo
            cattr_accessor :bar
          end
        )
        Solargraph.with_clean_env do
          _out, err, status = Open3.capture3('bundle', 'lock', '--local', chdir: workspace_dir)
          raise "bundle lock failed: #{err}" unless status.success?
        end
        workspace_dir
      end

      it 'generates accessors on the first catalog of a new ApiMap' do
        api_map = Solargraph::ApiMap.load(write_workspace)
        expect(api_map.get_method_stack('Foo', 'bar', scope: :class).map(&:path)).to eq(['Foo.bar'])
      end

      # A workspace whose bundle has a gem that reaches activesupport only
      # through another gem, as responders does through actionpack
      #
      # @return [String] the workspace directory
      def write_transitive_workspace
        workspace_dir = write_workspace
        { 'middle' => 'activesupport', 'outer' => 'middle' }.each do |name, dependency|
          gem_dir = File.join(@root, name)
          FileUtils.mkdir_p File.join(gem_dir, 'lib')
          File.write File.join(gem_dir, "#{name}.gemspec"), %(
            Gem::Specification.new do |s|
              s.name = '#{name}'
              s.version = '0.0.1'
              s.summary = 'stand-in'
              s.authors = ['stand-in']
              s.files = ['lib/#{name}.rb']
              s.add_dependency '#{dependency}'
            end
          )
          File.write File.join(gem_dir, 'lib', "#{name}.rb"), "module #{name.capitalize}; end\n"
        end
        File.write File.join(@root, 'outer', 'lib', 'outer.rb'), %(
          module Outer
            class Base
              # The label of the base
              # @return [String]
              class_attribute :label
            end
          end
        )
        File.write File.join(workspace_dir, 'Gemfile'), %(
          source 'https://rubygems.org'
          gem 'activesupport', path: '../activesupport'
          gem 'middle', path: '../middle'
          gem 'outer', path: '../outer'
        )
        File.write File.join(workspace_dir, 'app.rb'), "require 'outer'\nOuter::Base.label\n"
        Solargraph.with_clean_env do
          _out, err, status = Open3.capture3('bundle', 'lock', '--local', chdir: workspace_dir)
          raise "bundle lock failed: #{err}" unless status.success?
        end
        workspace_dir
      end

      # @param workspace_dir [String]
      # @return [Solargraph::SourceMap::Clip] the clip at app.rb's Outer::Base.label
      def label_clip workspace_dir
        Solargraph::ApiMap.load(workspace_dir).clip_at(File.join(workspace_dir, 'app.rb'), [1, 14])
      end

      it 'types accessors from a gem that reaches activesupport through another gem' do
        clip = label_clip(write_transitive_workspace)
        expect(clip.infer.to_s).to eq('String')
        expect(clip.define.map(&:documentation).join).to include('The label of the base')
      end

      it 'types accessors from such a gem after the cache command maps it' do
        workspace_dir = write_transitive_workspace
        expect { Solargraph::Shell.new([], { directory: workspace_dir }).cache('outer') }.to output(/Caching outer/).to_stdout
        expect(label_clip(workspace_dir).infer.to_s).to eq('String')
      end

      # Install the transitive workspace's gems into its bundle path, so
      # they are cacheable as installed gems rather than path gems
      #
      # @param workspace_dir [String]
      # @return [void]
      def install_transitive_gems workspace_dir
        cache_dir = File.join(workspace_dir, 'vendor', 'cache')
        FileUtils.mkdir_p cache_dir
        Solargraph.with_clean_env do
          %w[activesupport middle outer].each do |name|
            _out, err, status = Open3.capture3('gem', 'build', "#{name}.gemspec", chdir: File.join(@root, name))
            raise "gem build failed: #{err}" unless status.success?
            FileUtils.mv Dir[File.join(@root, name, '*.gem')], cache_dir
          end
          File.write File.join(workspace_dir, 'Gemfile'), "source 'https://rubygems.org'\ngem 'outer'\n"
          [%w[bundle config set --local path vendor/bundle], %w[bundle install --local]].each do |cmd|
            _out, err, status = Open3.capture3(*cmd, chdir: workspace_dir)
            raise "#{cmd.join(' ')} failed: #{err}" unless status.success?
          end
        end
      end

      it 'types accessors from such a gem after the bundle command caches it' do
        workspace_dir = write_transitive_workspace
        install_transitive_gems workspace_dir
        metagems = Solargraph::Repo.new(workspace_dir).bundled
        metagems.each { |metagem| Solargraph::Collection::Gem.uncache(metagem) }
        expect { Solargraph::Shell.new([], { directory: workspace_dir }).bundle }.to output(/Caching outer/).to_stdout
        expect(label_clip(workspace_dir).infer.to_s).to eq('String')
      ensure
        metagems&.each { |metagem| Solargraph::Collection::Gem.uncache(metagem) }
      end
    end
  end
end
