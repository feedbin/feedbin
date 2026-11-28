source "https://rubygems.org"
git_source(:github) { |name| "https://github.com/#{name}.git" }

# load first so environment is initialized
gem "dotenv-rails", "= 2.8.1"

gem "llhttp", github: "benubois/llhttp",
              branch: "memory_corruption",
              glob: "mri/*.gemspec"

gem "rails", "8.1.4.1"
gem "will_paginate"

gem "http",            github: "benubois/http",           branch: "feedbin"
gem "carrierwave",     github: "feedbin/carrierwave",     branch: "feedbin"
gem "sax-machine",     github: "feedbin/sax-machine",     branch: "feedbin"
gem "feedjira",        github: "feedbin/feedjira",        branch: "f2"
gem "feedkit",         github: "feedbin/feedkit",         branch: "main"
gem "refract",         github: "feedbin/refract",         branch: "main", require: false
gem "twitter",         github: "feedbin/twitter",         branch: "feedbin"
gem "html-pipeline",   github: "feedbin/html-pipeline",   branch: "feedbin"
gem "html_diff",       github: "feedbin/html_diff",       branch: "feedbin"
gem "twitter-text",    github: "feedbin/twitter-text",    branch: "feedbin", glob: "rb/*.gemspec"
gem "librato-metrics", github: "feedbin/librato-metrics", branch: "feedbin"
gem "librato-rails",   github: "feedbin/librato-rails",   branch: "feedbin"

gem "activerecord-import"
gem "addressable", require: ["addressable/uri", "addressable/template"]
gem "apnotic"
gem "autoprefixer-rails"
gem "bcrypt"
gem "bootsnap", require: false
gem "clockwork"
gem "coffee-rails"
gem "concurrent-ruby"
gem "connection_pool", "< 3"
gem "cgi"
gem "doorkeeper"
gem "evernote_oauth"
gem "fog-aws"
gem "honeybadger"
gem "htmlentities"
gem "image_processing"
gem "importmap-rails"
gem "jbuilder"
gem "jquery-rails"
gem "jwt"
gem "lograge"
gem "mail"
gem "oauth"
gem "oauth2"
gem "ostruct"
gem "pg"
gem "phlex-rails"
gem "postmark-rails"
gem "premailer-rails"
gem "pitchfork"
gem "redcarpet"
gem "redis", "< 5"
gem "requestjs-rails"
gem "reverse_markdown"
gem "ruby-vips"
gem "rubyzip", require: "zip"
gem "sanitize"
gem "sass-rails"
gem "sidekiq"
gem "stimulus-rails"
gem "stringio"
gem "stripe", "~> 5.55.0"
gem "stripe_event"
gem "strong_migrations", "< 2"
gem "tailwindcss-ruby", "< 4"
gem "tailwindcss-rails", "< 4"
gem "web-push"
gem "zstd-ruby"
gem "autotuner"

group :development do
  gem "benchmark-ips"
  gem "ruby-prof"
  gem "better_errors"
  gem "binding_of_caller"
  gem "foreman"
end

group :development, :test do
  gem "stripe-ruby-mock", github: "feedbin/stripe-ruby-mock", branch: "feedbin", require: "stripe_mock"
  gem "byebug", platforms: [:mri, :windows]
  gem "capybara"
  # Load only the prelude so binding.break works without starting a debugger
  # session during Rails boot. The full session installs fork/at_exit hooks
  # that can wait on test child processes such as the local redis-server.
  gem "debug", require: "debug/prelude"
  gem "faker"
  gem "minitest"
  gem "minitest-mock"
  gem "minitest-stub-const"
  gem "minitest-stub_any_instance"
  gem "rails-controller-testing"
  gem "cuprite"
  gem "standard"
  gem "webmock"
  gem "puma"
end
