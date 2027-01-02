# frozen_string_literal: true

module Solargraph
  module Typedef
    class Type
      attr_reader :base, :params

      # @param base [String, Path, Token]
      # @param params [Array<Path, Token, Type, Typeset>]
      def initialize base, *params
        @base = Typedef.tokenize(base)
        @params = params.map { |par| Typedef.tokenize(par) }
                        .map { |type| Typeset.normalize(type) }
      end

      # Replace each token in the base or parameters that +named_values+
      # names. Returns self when nothing was replaced, so callers can use
      # #equal? to tell whether anything changed.
      #
      # @param named_values [Hash{String => String, Typedef::Type, Typedef::Union, Typedef::Path, Typedef::Token}]
      # @return [Type]
      def expand named_values
        new_base = base.expand(named_values)
        new_params = params.map { |par| par.expand(named_values) }
        # @sg-ignore https://github.com/apiology/solargraph/pull/591
        return self if new_base.equal?(base) && new_params.zip(params).all? { |new, old| new.equal?(old) }

        Type.new(new_base, *new_params)
      end

      def extract_generics type
        return {} unless generic? && type.is_a?(Type)

        extracted = base.extract_generics(type.base) || {}
        params.map.with_index { |par, idx| extracted.merge!(par.extract_generics(type.params[idx])) }
        extracted
      end

      # @param api_map [ApiMap]
      # @param gates [Array<String>]
      # @return [Type]
      def resolve_rooted api_map, gates
        new_base = base.resolve_rooted(api_map, gates)
        new_params = params.map { |par| par.resolve_rooted(api_map, gates) }
        Type.new(new_base, *new_params)
      end

      def resolved?
        base.resolved? && params.all?(&:resolved?)
      end

      def scope
        %w[Class Module].include?(base.to_s) ? :class : :instance
      end

      def class?
        scope == :class
      end

      def instance?
        scope == :instance
      end

      def expanded?
        base.expanded? && params.all?(&:expanded?)
      end

      def generic?
        all.any?(&:generic?)
      end

      # The names, e.g., +generic<X>+, of the generic tokens in the base or
      # parameters.
      #
      # @return [Array<String>]
      def generic_names
        base.generic_names + params.flat_map(&:generic_names)
      end

      def nullable?
        base.to_s == 'nil'
      end

      def rooted?
        all.all?(&:rooted?)
      end

      def undefined?
        to_s == 'undefined'
      end

      def defined?
        !undefined?
      end

      def flat_types
        [self]
      end

      def to_s
        "#{base}#{params_to_s}"
      end

      def to_complex_type
        if params.empty?
          ComplexType.try_parse(base.to_s_for_complex_type)
        elsif base.to_s == 'Hash'
          ComplexType.try_parse("#{base.to_s_for_complex_type}{#{params.first.to_s_for_complex_type} => #{params.last.to_s_for_complex_type}}")
        else
          ComplexType.try_parse("#{base.to_s_for_complex_type}<#{params.map(&:to_s_for_complex_type).join(', ')}>")
        end
      end

      def to_s_for_complex_type
        "#{base.to_s_for_complex_type}#{params_to_s_for_complex_type}"
      end

      def all
        [base] + params
      end

      # @return [Array<String>]
      def brackets
        ['[', ']']
      end

      ROOT = Type.new(Path::ROOT)
      UNDEFINED = Type.new(Typedef.tokenize('undefined'))

      private

      def params_to_s
        return '' if params.empty?
        "#{brackets.first}#{params.join(', ')}#{brackets.last}"
      end

      def params_to_s_for_complex_type
        return '' if @params.empty?
        "<#{params.map(&:to_s_for_complex_type).join(', ')}>"
      end
    end
  end
end
