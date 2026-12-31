# frozen_string_literal: true

module Solargraph
  module Plugin
    class Gemfile < Base
      def addon
        return EMPTY_ADDON unless panel.live_map&.filename && File.basename(panel.live_map.filename) == 'Gemfile'

        Addon.new(
          gem_names: ['bundler'],
          pins: [Pin::Reference::Include.new(name: 'Bundler::Dsl', closure: Pin::ROOT_PIN)]
        )
      end
    end
  end
end
