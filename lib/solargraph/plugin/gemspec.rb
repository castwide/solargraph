# frozen_string_literal: true

module Solargraph
  module Plugin
    class Gemspec < Base
      def addon
        return EMPTY_ADDON unless panel.live_map&.filename && File.basename(panel.live_map.filename).end_with?('.gemspec')

        Addon.new(
          gem_names: ['rubygems'],
          pins: [
            Solargraph::Pin::Reference::Override.from_comment(
              'Gem::Specification.new',
              %(
@yieldparam [self]
              ),
              source: :gemspec
            )
          ]
        )
      end
    end
  end
end
