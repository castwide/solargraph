# frozen_string_literal: true

module Solargraph
  class ApiMap
    class Pinset
      attr_reader :source, :key, :pins

      def initialize source
        @source = source
        set_attributes
      end

      def == other
        return false unless instance_of?(other.class) && source.instance_of?(other.source.class)
        key == other.key
      end

      def self.normalize object
        return object if object.is_a?(Pinset)
        new(object)
      end

      private

      def set_attributes
        case source
        when Array
          @key = source.hash
          @pins = source
        when Environ, External, Plugin::Addon
          @key = [source.object_id, source.generation]
          @pins = source.pins
        else
          raise ArgumentError, "#{source} cannot be used as a pinset source"
        end
      end
    end
  end
end
