# frozen_string_literal: true

module Solargraph
  module Typedef
    class Token
      RESERVED_NAMES = %w[nil undefined Tuple].freeze

      attr_reader :name

      # @param name [String]
      def initialize name
        @name = name
      end

      # Replace this token with its value in +named_values+, unwrapping
      # +Class<T>+ to +T+ when +self+ is bound to a union. Returns self when
      # +named_values+ does not name it, so callers can use #equal? to tell
      # whether anything changed.
      #
      # @param named_values [Hash{String => String, Typedef::Type, Typedef::Union, Typedef::Path, Typedef::Token}]
      # @return [Token, Path, Type, Typeset]
      def expand named_values
        return self unless named_values[name]
        if name == 'self' && named_values[name].is_a?(Typedef::Union)
          # @sg-ignore https://github.com/castwide/solargraph/pull/1258
          #   Need Hash#[] narrowing keyed by an attr_reader
          Typedef::Union.new(named_values[name].union_types.map do |type|
            if %w[Class Module].include?(type.base.name)
              if type.params.empty?
                Union::UNDEFINED
              else
                Typedef::Union.new(type.params)
              end
            else
              Typedef.tokenize(type)
            end
          end)
        else
          # @sg-ignore https://github.com/castwide/solargraph/pull/1258
          #   Need Hash#[] narrowing keyed by an attr_reader
          Typedef.tokenize(named_values[name])
        end
      end

      def resolve_rooted api_map, gates
        self
      end

      def resolved?
        RESERVED_NAMES.include?(name)
      end

      def expanded?
        RESERVED_NAMES.include?(name)
      end

      def generic?
        name.start_with?('generic<')
      end

      # @return [Array<String>]
      def generic_names
        generic? ? [name] : []
      end

      def extract_generics token
        return unless generic?
        { name => token }
      end

      def to_s
        name
      end

      def to_s_for_complex_type
        to_s
      end
    end
  end
end
