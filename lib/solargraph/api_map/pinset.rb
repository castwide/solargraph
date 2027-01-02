# frozen_string_literal: true

module Solargraph
  class ApiMap
    class Pinset
      # @!attribute [r] source
      #   @return [Array<Pin::Base>, External]
      # @!attribute [r] key
      #   @return [Integer, Array(Integer, Integer)]
      # @!attribute [r] pins
      #   @return [Array<Pin::Base>]
      attr_reader :source, :key, :pins

      # @param source [Array<Pin::Base>, External]
      def initialize source
        @source = source
        set_attributes
      end

      # @param other [Object]
      # @return [Boolean]
      def == other
        # @sg-ignore https://github.com/castwide/solargraph/pull/1367
        return false unless instance_of?(other.class) && source.instance_of?(other.source.class)
        # @sg-ignore https://github.com/castwide/solargraph/pull/1367
        key == other.key
      end

      # @param object [Pinset, Array<Pin::Base>, External]
      # @return [Pinset]
      def self.normalize object
        return object if object.is_a?(Pinset)
        new(object)
      end

      private

      # @return [void]
      def set_attributes
        case source
        when Array
          @key = source.hash
          # @sg-ignore https://github.com/castwide/solargraph/issues/1241
          # @type [Array<Pin::Base>]
          @pins = source
        when External
          @key = [source.object_id, source.generation]
          @pins = source.pins
        else
          raise ArgumentError, "#{source} cannot be used as a pinset source"
        end
      end
    end
  end
end
