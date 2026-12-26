require "rails/generators"
require_relative "../backstage_signin/backstage_signin"
require_relative "../mcp/mcp_sibling_tools"
require_relative "error_context_files"

module Maquina
  module Generators
    class SolidErrorsGenerator < Rails::Generators::Base
      include McpSiblingTools
      include BackstageSignin
      include ErrorContextFiles

      source_root File.expand_path("templates", __dir__)

      # The copied views page the errors list, which needs 0.12.
      GEM_LINE = %(gem "solid_errors", "~> 0.12")

      class_option :prefix, type: :string, required: true,
        desc: "Base path prefix (e.g. /admin)"
      class_option :user_env_var, type: :string, default: "SOLID_ERRORS_USER",
        desc: "Environment variable for HTTP auth username"
      class_option :password_env_var, type: :string, default: "SOLID_ERRORS_PASSWORD",
        desc: "Environment variable for HTTP auth password"
      class_option :copy_views, type: :boolean, default: true,
        desc: "Copy custom Solid Errors views to the host app"
      class_option :agent, type: :boolean, default: false,
        desc: "Generate read-only AI-agent triage tooling (bin/failures + stdio MCP server)"
      class_option :mcp_write, type: :boolean, default: false,
        desc: "Add the resolve_failure MCP write tool to the errors tools (needs maquina:mcp)"
      class_option :quiet, type: :boolean, default: false,
        desc: "Suppress post-install instructions"

      # 1. BackstageController
      def create_backstage_controller
        backstage_path = "app/controllers/backstage_controller.rb"
        return if File.exist?(File.join(destination_root, backstage_path))

        template "app/controllers/backstage_controller.rb.tt", backstage_path
      end

      # 2. Helper
      def create_helper
        copy_file "app/helpers/solid_errors_helper.rb",
          "app/helpers/solid_errors_helper.rb"
      end

      # 3. Initializer
      def create_initializer
        return if backstage_signin_converted?(SOLID_ERRORS_INITIALIZER, "config.solid_errors.password =")

        template "config/initializers/solid_errors.rb.tt",
          "config/initializers/solid_errors.rb"
      end

      # 4. Enrich job failures with job context (always — benefits the dashboard
      #    too, not just the agent). On Solid Queue >= 1.0.2 a failed job's
      #    exception already flows to the Rails error reporter that Solid Errors
      #    subscribes to; this only attaches the job class/arguments/id to that
      #    report so a job failure is distinguishable and replayable.
      def configure_application_job
        job_path = "app/jobs/application_job.rb"
        full_path = File.join(destination_root, job_path)
        return unless File.exist?(full_path)
        return if File.read(full_path).include?("Rails.error.set_context")

        inject_into_class job_path, "ApplicationJob", <<~RUBY
          # Attach job context to errors reported to Rails.error so background-job
          # failures are distinguishable from request failures in Solid Errors,
          # and carry replayable arguments. Sets context only and lets Solid
          # Queue's built-in reporting forward the exception (reported once).
          #
          # If your Solid Queue version does not propagate this context to its
          # report, fall back to rescuing in the block, reporting explicitly with
          # `Rails.error.report(e, handled: false)`, and RE-RAISING (re-raising is
          # required: it preserves the failed_execution record and retries).
          around_perform do |job, block|
            Rails.error.set_context(
              active_job: job.class.name,
              arguments: job.arguments,
              job_id: job.job_id,
              queue_name: job.queue_name
            )
            block.call
          end
        RUBY
      end

      # 4b. Tag request errors with who and where (request id, method, path,
      #     user and account ids), from an error reporter middleware
      #     (ErrorContextFiles). Kept as it is when present.
      def create_error_context
        install_error_context_initializer
      end

      # 5. Add gem to Gemfile
      def add_gem
        gemfile_path = File.join(destination_root, "Gemfile")
        return unless File.exist?(gemfile_path)

        content = File.read(gemfile_path)
        unless content.include?('gem "solid_errors"')
          append_to_file "Gemfile", "\n#{GEM_LINE}\n"
        end

        if agent? && !content.include?('gem "mcp"')
          append_to_file "Gemfile", "\ngem \"mcp\"\n"
        end
      end

      # 6. Routes
      def add_route
        mount_path = "#{options[:prefix]}/errors"

        route "mount SolidErrors::Engine, at: \"#{mount_path}\""
      end

      # 7. Admin navigation
      def create_admin_navigation
        nav_path = "app/views/layouts/_admin_navigation.html.erb"
        return if File.exist?(File.join(destination_root, nav_path))

        template "app/views/layouts/_admin_navigation.html.erb.tt", nav_path
      end

      # 8. Layout
      def copy_layout
        copy_file "app/views/layouts/solid_errors/application.html.erb",
          "app/views/layouts/solid_errors/application.html.erb"
      end

      # 8b. Backstage dashboard — admin overview at the prefix root, linking to
      #     the installed engines. Shared with the mission_control_jobs
      #     generator, so guard every step for idempotency when both run.
      def create_backstage_dashboard
        install_backstage_dashboard
      end

      # 9. Stimulus controllers
      def copy_stimulus_controllers
        copy_file "app/javascript/controllers/clipboard_controller.js",
          "app/javascript/controllers/clipboard_controller.js"
        copy_file "app/javascript/controllers/backtrace_filter_controller.js",
          "app/javascript/controllers/backtrace_filter_controller.js"
      end

      # 10. Custom views
      def copy_views
        return unless options[:copy_views]

        view_files.each do |view|
          copy_file view, view
        end
      end

      # 11. AI-agent triage tooling (opt-in). Read-only query/triage layer over
      #     the errors store, a bin/ runner, and a stdio MCP server. Resolution
      #     stays a human action in the Backstage dashboards.
      def create_agent_files
        return unless agent?

        agent_files.each do |file|
          copy_file file, file
        end

        copy_file "bin/failures", "bin/failures"
        copy_file "bin/failures-mcp", "bin/failures-mcp"
        chmod "bin/failures", 0o755
        chmod "bin/failures-mcp", 0o755
      end

      # 12. MCP tools (admin only), when maquina:mcp is installed. Read-only
      #     unless --mcp-write adds resolve_failure. They call FailureTriage,
      #     so the three app/agents query files come along even without --agent.
      def create_mcp_tools
        @mcp_tools_installed = install_mcp_tools(:solid_errors, write: options[:mcp_write])
        @mcp_write_pending = mcp_write_pending?(:solid_errors)
      end

      # The backstage behind the app's Clave sign-in instead of Basic Auth,
      # when Clave is installed (BackstageSignin).
      def put_backstage_behind_signin
        @backstage_signin = install_backstage_signin
      end

      # 13. Bundle install
      def run_bundle_install
        return unless rails_app?

        Bundler.with_unbundled_env do
          system("bundle install", chdir: destination_root)
        end
      end

      # 14. Post-install message
      def show_post_install
        return if options[:quiet]

        say ""
        say "Solid Errors has been installed!", :green
        say ""
        say "Next steps:", :yellow
        say "  1. bin/rails generate solid_errors:install"
        say "     (when prompted to overwrite the initializer, choose 'n' to keep your config)"
        say "  2. bin/rails db:migrate"
        say ""
        say "Configuration:", :yellow
        if @backstage_signin
          say_backstage_access
        else
          say "  - Set credentials: bin/rails credentials:edit"
          say "    backstage:"
          say "      username: your_user"
          say "      password: your_password"
          say "  - Or set ENV vars: #{options[:user_env_var]}, #{options[:password_env_var]}"
        end
        say_backstage_signin_pending if @backstage_signin
        say ""
        say "Job failures: app/jobs/application_job.rb now tags reported errors with", :yellow
        say "  job class, arguments, and id so background-job failures show up in the"
        say "  Solid Errors dashboard with replayable context (Solid Queue >= 1.0.2)."
        say ""
        say_error_context_installed

        show_agent_post_install if agent?
        show_mcp_tools_post_install if @mcp_tools_installed
        show_mcp_write_pending if @mcp_write_pending
      end

      private

      def agent?
        options[:agent]
      end

      def show_agent_post_install
        say "AI-agent triage tooling (read-only):", :green
        say ""
        say "  bin/failures overview                 # unresolved errors as JSON"
        say "  bin/failures top [limit]              # most frequent unresolved"
        say "  bin/failures exception <fingerprint>  # full detail + backtrace"
        say ""
        say "  Register the local stdio MCP server with Claude Code (app root):", :yellow
        say "    claude mcp add failures -- bin/failures-mcp"
        say ""
        say "  Query a DEPLOYED app from your machine (server runs where the", :yellow
        say "  errors DB lives — pick what matches your deploy):"
        say "    ssh:    claude mcp add failures -- ssh user@host 'cd /app && bin/failures-mcp'"
        say "    docker: claude mcp add failures -- ssh user@host 'docker exec -i <container> bin/failures-mcp'"
        say "    kamal:  claude mcp add failures -- kamal app exec -i --reuse \"bin/failures-mcp\""
        say "    offline: copy storage/production_errors.sqlite3 down, run bin/failures locally"
        say ""
        say "  Review app/agents/error_redactor.rb — it masks sensitive keys", :yellow
        say "  (passwords, tokens, email, ...) before any data reaches the agent."
        say ""
      end

      def show_mcp_tools_post_install
        say "MCP tools (admin only):", :green
        say "  app/models/mcp/tools/solid_errors.rb: list_failures, get_failure, top_exceptions" \
          "#{", resolve_failure (needs the write scope)" if options[:mcp_write]}"
        say ""
      end

      def show_mcp_write_pending
        say "app/models/mcp/tools/solid_errors.rb already exists without resolve_failure.", :yellow
        say "  Delete it and run `rails g maquina:solid_errors --prefix #{options[:prefix]} --mcp-write` again to add it."
        say ""
      end

      def rails_app?
        File.exist?(File.join(destination_root, "bin/rails"))
      end

      # Idempotent install of the shared backstage dashboard (controller, layout,
      # prefix-aware view, and the prefix-root route). Safe to run from both this
      # generator and mission_control_jobs.
      def install_backstage_dashboard
        unless File.exist?(File.join(destination_root, "app/controllers/backstage_dashboard_controller.rb"))
          copy_file "app/controllers/backstage_dashboard_controller.rb",
            "app/controllers/backstage_dashboard_controller.rb"
        end

        unless File.exist?(File.join(destination_root, "app/views/layouts/admin.html.erb"))
          copy_file "app/views/layouts/admin.html.erb", "app/views/layouts/admin.html.erb"
        end

        unless File.exist?(File.join(destination_root, "app/views/backstage_dashboard/index.html.erb"))
          template "app/views/backstage_dashboard/index.html.erb.tt",
            "app/views/backstage_dashboard/index.html.erb"
        end

        routes_path = File.join(destination_root, "config/routes.rb")
        if File.exist?(routes_path) && !File.read(routes_path).include?("backstage_dashboard#index")
          route %(get "#{options[:prefix]}" => "backstage_dashboard#index", as: :backstage_dashboard)
        end
      end

      def view_files
        views_dir = File.join(self.class.source_root, "app/views/solid_errors")
        Dir.glob("**/*.erb", base: views_dir).map do |file|
          File.join("app/views/solid_errors", file)
        end
      end

      def agent_files
        agents_dir = File.join(self.class.source_root, "app/agents")
        Dir.glob("**/*.rb", base: agents_dir).map do |file|
          File.join("app/agents", file)
        end
      end
    end
  end
end
