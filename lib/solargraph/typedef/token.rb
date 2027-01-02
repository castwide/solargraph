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

      # @param named_values [Hash{String => Typeset, Type, Path, String}]
      # @return [Path, Token, Typeset, Type]
      def expand named_values
        bound = named_values[name]
        return self unless bound
        if name == 'self' && (bound.is_a?(Typedef::Typeset) || bound.is_a?(Typedef::Type))
          Typedef::Typeset.union(Typedef::Typeset.union([bound]).flat_types.map do |type|
            if type.is_a?(Typedef::Type) && %w[Class Module].include?(type.base.name)
              if type.params.empty?
                Type::UNDEFINED
              else
                Typedef::Typeset.union(type.params)
              end
            else
              Typedef.tokenize(type)
            end
          end)
        else
          Typedef.tokenize(bound)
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
