# frozen_string_literal: true

module Solargraph
  module Typedef
    module Linker
      class InstanceVariable < Base
        # @return [Array<Pin::Base>]
        def resolve
          ivars = api_map.get_instance_variable_pins(receiver.context.namespace, receiver.context.scope).select do |p|
            p.name == link.word
          end
        end
      end
    end
  end
end
