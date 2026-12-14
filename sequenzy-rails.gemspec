# frozen_string_literal: true

require_relative "lib/sequenzy/rails/version"

Gem::Specification.new do |spec|
  spec.name = "sequenzy-rails"
  spec.version = Sequenzy::Rails::VERSION
  spec.authors = ["Sequenzy"]
  spec.email = ["support@sequenzy.com"]

  spec.summary = "Official Sequenzy ActionMailer delivery method for Ruby on Rails"
  spec.description = "Send transactional emails from Ruby on Rails ActionMailer through the Sequenzy API with zero extra HTTP dependencies."
  spec.homepage = "https://github.com/Sequenzy/sequenzy-rails"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.1.0"

  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = "https://github.com/Sequenzy/sequenzy-rails"
  spec.metadata["changelog_uri"] = "https://github.com/Sequenzy/sequenzy-rails/releases"

  spec.files = Dir["lib/**/*.rb", "README.md", "LICENSE"]
  spec.require_paths = ["lib"]

  spec.add_dependency "actionmailer", ">= 6.1"
end
