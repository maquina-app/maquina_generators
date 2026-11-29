require_relative "lib/maquina_generators/version"

Gem::Specification.new do |spec|
  spec.name = "maquina-generators"
  spec.version = MaquinaGenerators::VERSION
  spec.authors = ["Mario Alberto Chavez"]
  spec.email = ["mario.chavez@gmail.com"]

  spec.summary = "Rails generators from the Maquina umbrella"
  spec.description = "Rails generators that write standalone code into your app: passwordless (clave) and password (registration) authentication, passkeys, OAuth and an MCP server for AI clients, Rack::Attack rules with a Security dashboard, Content Security Policy reports, Solid Errors with request error context, Mission Control Jobs, Solid Queue, and a full app setup."
  spec.homepage = "https://maquina.app"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.2.0"

  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = spec.homepage

  spec.files = Dir.chdir(__dir__) do
    # test/tmp holds what the generator tests write; it is not part of the gem.
    Dir["{lib,test}/**/*", "{lib,test}/**/.*", "LICENSE.txt", "README.md", "Rakefile"]
      .reject { |path| path.start_with?("test/tmp/") || File.directory?(path) }
  end

  spec.require_paths = ["lib"]

  spec.add_development_dependency "minitest", "~> 5.0"
  spec.add_development_dependency "rails", ">= 7.2"
  spec.add_development_dependency "rake", "~> 13.0"
  # Used only to smoke-test the generated MCP tool templates against the real
  # gem API; the generated app installs its own copy via the --agent flag.
  spec.add_development_dependency "mcp", "~> 0.8"
end
