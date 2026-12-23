# frozen_string_literal: true

module ::DiscourseApim
  class Engine < ::Rails::Engine
    engine_name PLUGIN_NAME
    isolate_namespace DiscourseApim
  end
end
