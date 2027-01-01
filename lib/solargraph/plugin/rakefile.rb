# frozen_string_literal: true

module Solargraph
  module Plugin
    class Rakefile < Base
      def addon
        return EMPTY_ADDON unless panel.live_map&.filename && File.basename(panel.live_map.filename) == 'Rakefile'

        Addon.new(
          gem_names: ['rake'],
          pins: [Pin::Reference::Include.new(name: 'Rake::DSL', closure: Pin::ROOT_PIN)]
        )
      end
    end
  end
end
