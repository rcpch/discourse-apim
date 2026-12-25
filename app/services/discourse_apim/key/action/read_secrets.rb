# frozen_string_literal: true

module DiscourseApim
  # Azure's answer has both of a key's values. We never keep them, only what's needed to
  # recognise them again.
  class Key::Action::ReadSecrets < Service::ActionBase
    option :key

    def call
      AzureApim.instance.show_api_keys(sid: key.azure_id).tap { |secrets| key.remember(secrets) }
    end
  end
end
