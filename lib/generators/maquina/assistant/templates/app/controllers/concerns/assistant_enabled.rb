# The assistant's controllers answer only where it is on for the user's account
# (Assistant.enabled_for?); anywhere else they don't exist.
module AssistantEnabled
  extend ActiveSupport::Concern

  included do
    before_action { head :not_found unless Assistant.enabled_for?(Current.user) }
  end
end
