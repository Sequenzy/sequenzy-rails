# frozen_string_literal: true

require_relative "rails/version"
require_relative "rails/delivery_method"

if defined?(::Rails::Railtie)
  module Sequenzy
    module Rails
      class Railtie < ::Rails::Railtie
        initializer "sequenzy.action_mailer", before: "action_mailer.set_configs" do
          ActiveSupport.on_load(:action_mailer) do
            add_delivery_method :sequenzy, Sequenzy::Rails::DeliveryMethod
          end
        end
      end
    end
  end
end
