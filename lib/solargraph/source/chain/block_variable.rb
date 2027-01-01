# frozen_string_literal: true

module Solargraph
  class Source
    class Chain
      class BlockVariable < Link
        def resolve api_map, name_pin, narrowings
          [Pin::ProxyType.anonymous(ComplexType.try_parse('::Proc'), source: :chain)]
        end
      end
    end
  end
end
