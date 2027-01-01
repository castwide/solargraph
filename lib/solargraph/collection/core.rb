# frozen_string_literal: true

module Solargraph
  module Collection
    # Cacheable core pins.
    #
    class Core < Base
      def cache_file
        File.join CacheDir.work_dir, 'core.ser'
      end

      def pins
        @pins ||= RbsMap::Core.pins
      end

      # A static pinset for the Ruby core
      #
      # @return [ApiMap::Pinset]
      def self.pinset
        @pinset ||= ApiMap::Pinset.new(Core.load)
      end
    end
  end
end
