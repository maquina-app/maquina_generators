require "rails/generators"
require_relative "../mcp/mcp_sibling_tools"
require_relative "../solid_errors/error_context_files"

module Maquina
  module Generators
    # Request error context for an app that ran maquina:solid_errors before it
    # existed. Touches nothing maquina:solid_errors would overwrite (views,
    # layout, initializer): it adds config/initializers/error_context.rb,
    # upgrades the query and MCP tool files only where they are unedited, and
    # adds their test.
    class ErrorContextGenerator < Rails::Generators::Base
      include McpSiblingTools
      include ErrorContextFiles

      source_root File.expand_path("../solid_errors/templates", __dir__)

      class_option :quiet, type: :boolean, default: false,
        desc: "Suppress post-install instructions"

      # 1. Solid Errors is where the context goes.
      def require_solid_errors
        return if File.exist?(File.join(destination_root, "config/initializers/solid_errors.rb"))

        raise Thor::Error, "maquina:error_context tags the errors Solid Errors records. Run `rails g maquina:solid_errors --prefix /admin` first."
      end

      # 2. The error reporter middleware
      def create_initializer
        install_error_context_initializer
      end

      # 3. The user/account filters, where the files are as a release wrote them
      def upgrade_query_and_tools
        @error_context_files = upgrade_error_context_files
      end

      # 4. Their host-app test, once the tool file has the filters
      def create_filters_test
        install_mcp_feature_tests(:solid_errors)
      end

      def show_post_install
        return if options[:quiet]

        say ""
        say_error_context_installed(customized: @error_context_files[:customized])
      end
    end
  end
end
