# frozen_string_literal: true

module Solargraph
  module Plugin
    class Rakefile < Base
      def addon
        filename = panel.live_map&.filename
        return EMPTY_ADDON unless filename && (File.basename(filename) == 'Rakefile' || filename.end_with?('.rake'))

        Addon.new(
          gem_names: ['rake'],
          pins: [Pin::Reference::Include.new(name: 'Rake::DSL', closure: Pin::ROOT_PIN)]
        )
      end
    end
  end
end
