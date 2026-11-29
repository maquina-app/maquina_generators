require "rails/generators"

module Maquina
  module Generators
    # Adds a read-only tool to the assistant (maquina:assistant): a class in
    # app/models/assistant/tools/, which Assistant::Tool.all picks up, and its
    # test.
    class AssistantToolGenerator < Rails::Generators::Base
      source_root File.expand_path("templates", __dir__)

      TOOL_NAME = /\A[a-z][a-z0-9_]*\z/

      argument :tool_name, type: :string, banner: "NAME"

      class_option :description, type: :string, default: nil,
        desc: "What the tool tells the model it does"

      def require_assistant
        return if File.exist?(File.join(destination_root, "app/models/assistant/tool.rb"))

        raise Thor::Error, "maquina:assistant_tool adds a tool to the assistant. Run `rails g maquina:assistant` first."
      end

      def check_name
        return if tool_name.match?(TOOL_NAME)

        raise Thor::Error, "#{tool_name.inspect} is not a tool name: use lowercase letters, digits and underscores, starting with a letter."
      end

      def create_tool
        template "tool.rb.tt", "app/models/assistant/tools/#{tool_name}.rb"
        template "tool_test.rb.tt", "test/models/assistant/tools/#{tool_name}_test.rb"
      end

      def show_next_steps
        say ""
        say "Finish app/models/assistant/tools/#{tool_name}.rb:", :yellow
        say "  - Look records up from the user's account, never by a bare id."
        say "  - Return names as placeholders (placeholder), cite what you read (cite)."
        say "  - Name its progress chip under assistant.tools.#{tool_name} in config/locales."
        say ""
      end

      private

      def class_name = tool_name.camelize

      def tool_description = options[:description] || "TODO: what this tool reads, and when the model should call it."
    end
  end
end
