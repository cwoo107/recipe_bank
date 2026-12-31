require_relative "boot"

require "rails/all"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

module RecipeBank
  class Application < Rails::Application
    # Calendar feed links were stored in plain text before being encrypted
    # (see CalendarSource); keep reading any that haven't been re-saved.
    config.active_record.encryption.support_unencrypted_data = true

    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 8.1

    # Nothing uploads to Active Storage (step attachments are off, and
    # recipe/receipt uploads go straight to the worker), so its direct-upload
    # and file-serving endpoints — open to anyone, signed in or not — aren't
    # mounted at all.
    config.active_storage.draw_routes = false

    # Please, add to the `ignore` list any other `lib` subdirectories that do
    # not contain `.rb` files, or that should not be reloaded or eager loaded.
    # Common ones are `templates`, `generators`, or `middleware`, for example.
    config.autoload_lib(ignore: %w[assets delivery_methods omniauth tasks])

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    # config.time_zone = "Central Time (US & Canada)"
    # config.eager_load_paths << Rails.root.join("extras")
  end
end
