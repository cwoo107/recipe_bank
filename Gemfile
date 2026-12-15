source "https://rubygems.org"

# Bundle edge Rails instead: gem "rails", github: "rails/rails", branch: "main"
gem "rails", "~> 8.1.1"
# The modern asset pipeline for Rails [https://github.com/rails/propshaft]
gem "propshaft"
# Use sqlite3 as the database for Active Record
gem "sqlite3", ">= 2.1", groups: [:development, :test]
gem "pg", "~> 1.1", group: :production
# Use the Puma web server [https://github.com/puma/puma]
gem "puma", ">= 5.0"
# Use JavaScript with ESM import maps [https://github.com/rails/importmap-rails]
gem "importmap-rails"
# Hotwire's SPA-like page accelerator [https://turbo.hotwired.dev]
gem "turbo-rails"
# Hotwire's modest JavaScript framework [https://stimulus.hotwired.dev]
gem "stimulus-rails"
# Use Tailwind CSS [https://github.com/rails/tailwindcss-rails]
gem "tailwindcss-rails"
# Build JSON APIs with ease [https://github.com/rails/jbuilder]
gem "jbuilder"

# Use Active Model has_secure_password [https://guides.rubyonrails.org/active_model_basics.html#securepassword]
# gem "bcrypt", "~> 3.1.7"

# Windows does not include zoneinfo files, so bundle the tzinfo-data gem
gem "tzinfo-data", platforms: %i[ windows jruby ]

# Redis backs Action Cable (config/cable.yml) as well as Sidekiq
gem "redis", "~> 5.4"

# Use Sidekiq (backed by Redis) for Active Job
gem "sidekiq"
gem "sidekiq-cron"

# Reduces boot times through caching; required in config/boot.rb
gem "bootsnap", require: false

# Deploy this application anywhere as a Docker container [https://kamal-deploy.org]
gem "kamal", require: false

# Add HTTP asset caching/compression and X-Sendfile acceleration to Puma [https://github.com/basecamp/thruster/]
gem "thruster", require: false

# Use Active Storage variants [https://guides.rubyonrails.org/active_storage_overview.html#transforming-images]
gem "image_processing", "~> 1.2"

# Printable week plans, built in memory and streamed (never stored) [https://github.com/prawnpdf/prawn]
gem "prawn", "~> 2.5"

group :development, :test do
  # See https://guides.rubyonrails.org/debugging_rails_applications.html#debugging-with-the-debug-gem
  gem "debug", platforms: %i[ mri windows ], require: "debug/prelude"

  # Audits gems for known security defects (use config/bundler-audit.yml to ignore issues)
  gem "bundler-audit", require: false

  # Static analysis for security vulnerabilities [https://brakemanscanner.org/]
  gem "brakeman", require: false

  # Omakase Ruby styling [https://github.com/rails/rubocop-rails-omakase/]
  gem "rubocop-rails-omakase", require: false

  # Loads .env (git-ignored) into ENV locally; production uses Railway's variables
  gem "dotenv-rails"
end

group :development do
  # Use console on exceptions pages [https://github.com/rails/web-console]
  gem "web-console"

  # Preview sent emails in the browser instead of actually delivering them [https://github.com/ryanb/letter_opener]
  gem "letter_opener"
end

group :test do
  # Use system testing [https://guides.rubyonrails.org/testing.html#system-testing]
  gem "capybara"
  # selenium-webdriver is listed at the top level (the Trader Joe's scraper
  # rake task needs it outside tests), which covers system tests too.

  # minitest 6.x changed Runnable#run's signature in a way that's incompatible
  # with Rails 8.1's Rails::LineFiltering, breaking `bin/rails test` entirely.
  gem "minitest", "~> 5.25"
end

gem 'acts_as_list'

gem 'nokogiri'
gem 'httparty'
gem 'fuzzy_match'
gem 'selenium-webdriver'
gem 'devise'
gem 'icalendar'
# gem 'microsoft_graph'

gem "ruby_native", "~> 0.21.4"

gem "icalendar-recurrence", "~> 1.2"

gem "stripe", "~> 19.6"

gem "anthropic", "~> 2.1"

gem "pagy", "~> 43.8"

gem "omniauth-google-oauth2", "~> 1.2"
gem "omniauth-apple", "~> 1.4"
gem "omniauth-rails_csrf_protection", "~> 2.0"

# Chore Chart import/export (ChoreSheet, ChoreImport): csv is no longer a
# default gem; roo reads .xlsx uploads and caxlsx writes the .xlsx export.
gem "csv"
gem "roo", "~> 3.0"
gem "caxlsx", "~> 4.2"

gem "herb", "~> 0.11.3", group: :development
