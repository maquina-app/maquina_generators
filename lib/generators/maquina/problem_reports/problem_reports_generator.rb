require "rails/generators"
require "rails/generators/migration"
require_relative "../backstage_signin/backstage_signin"
require_relative "../mcp/mcp_sibling_tools"

module Maquina
  module Generators
    class ProblemReportsGenerator < Rails::Generators::Base
      include Rails::Generators::Migration
      include McpSiblingTools
      include BackstageSignin

      source_root File.expand_path("templates", __dir__)

      # The end of the Security tab in the generated admin navigation: the
      # Reports tab goes after it.
      SECURITY_TAB_END = %r{<span>Security</span>\n\s*<% end %>\n}
      USER_CLASS = /^class User < ApplicationRecord\n/

      class_option :prefix, type: :string, required: true,
        desc: "The backstage's path prefix (e.g. /admin)"
      class_option :path, type: :string, default: "/problem_reports",
        desc: "Path of the page signed-in users report a problem from"
      class_option :mcp_write, type: :boolean, default: false,
        desc: "Add the resolve_problem_report MCP write tool (needs maquina:mcp)"
      class_option :quiet, type: :boolean, default: false,
        desc: "Suppress post-install instructions"

      def self.next_migration_number(dirname)
        current = Time.now.utc.strftime("%Y%m%d%H%M%S")
        existing = Dir.glob("#{dirname}/[0-9]*_*.rb").map { |f| File.basename(f).split("_", 2).first }.max
        (existing && existing >= current) ? existing.succ : current
      end

      # 1. A report comes from a signed-in user and is read in the backstage,
      #    behind that same sign-in. A backstage the sign-in cannot take over
      #    would leave the reports page open, so the generator stops first.
      def require_signin_and_backstage
        require_authentication!("problem_reports")

        unless backstage_file?(BACKSTAGE_CONTROLLER)
          raise Thor::Error, "maquina:problem_reports adds a page to the backstage. Run `rails g maquina:security --prefix #{options[:prefix]}` (or maquina:solid_errors) first."
        end

        content = File.read(File.join(destination_root, BACKSTAGE_CONTROLLER))
        return if content.include?("require_backstage_access") || (content.match?(BACKSTAGE_CLASS) && content.match?(CLASS_END))

        raise Thor::Error, "#{BACKSTAGE_CONTROLLER} was changed by hand and has no require_backstage_access. " \
          "Put the backstage behind the sign-in first, or the reports page would be open."
      end

      # 2. The backstage behind the sign-in (BackstageSignin), as the other
      #    backstage generators do.
      def put_backstage_behind_signin
        @backstage_signin = install_backstage_signin
      end

      # 3. Model, table and User association
      def create_model
        template "app/models/problem_report.rb.tt", "app/models/problem_report.rb"
        return if Dir.glob(File.join(destination_root, "db/migrate/*_create_problem_reports.rb")).any?

        migration_template "db/create_problem_reports.rb.tt", "db/migrate/create_problem_reports.rb"
      end

      def add_reports_to_user
        content = File.read(File.join(destination_root, USER_MODEL))
        return if content.include?("has_many :problem_reports")
        return @user_pending = true unless content.match?(USER_CLASS)

        inject_into_file USER_MODEL, "  has_many :problem_reports, dependent: :destroy\n", after: USER_CLASS
      end

      # 4. The reporter's page
      def create_report_page
        copy_file "app/controllers/problem_reports_controller.rb", "app/controllers/problem_reports_controller.rb"
        copy_file "app/views/problem_reports/new.html.erb", "app/views/problem_reports/new.html.erb"
        copy_file "app/views/problem_reports/_form.html.erb", "app/views/problem_reports/_form.html.erb"
        route %(resource :problem_report, only: %i[new create], path: "#{options[:path].delete_prefix("/")}")
      end

      # 5. The backstage pages
      def create_backstage_pages
        template "app/controllers/backstage/problem_reports_controller.rb.tt", "app/controllers/backstage/problem_reports_controller.rb"
        copy_file "app/controllers/backstage/problem_reports/resolutions_controller.rb",
          "app/controllers/backstage/problem_reports/resolutions_controller.rb"
        copy_file "app/views/backstage/problem_reports/index.html.erb", "app/views/backstage/problem_reports/index.html.erb"
        template "app/views/backstage/problem_reports/show.html.erb.tt", "app/views/backstage/problem_reports/show.html.erb"
        route backstage_routes
      end

      # 6. Admin navigation
      def add_navigation_tab
        nav_path = "app/views/layouts/_admin_navigation.html.erb"
        full_path = File.join(destination_root, nav_path)
        return @nav_pending = true unless File.exist?(full_path)

        content = File.read(full_path)
        return if content.include?(reports_path)

        if content.match?(SECURITY_TAB_END)
          inject_into_file nav_path, reports_tab, after: SECURITY_TAB_END
        else
          @nav_pending = true
        end
      end

      # 7. Copy, English and Spanish
      def create_locales
        copy_file "config/locales/problem_reports.en.yml", "config/locales/problem_reports.en.yml"
        copy_file "config/locales/problem_reports.es.yml", "config/locales/problem_reports.es.yml"
      end

      # 8. Tests
      def create_tests
        copy_file "test/controllers/problem_reports_controller_test.rb", "test/controllers/problem_reports_controller_test.rb"
        template "test/integration/backstage_problem_reports_test.rb.tt", "test/integration/backstage_problem_reports_test.rb"
      end

      # 9. MCP tools (admin only), when maquina:mcp is installed
      def create_mcp_tools
        @mcp_tools_installed = install_mcp_tools(:problem_reports, write: options[:mcp_write])
      end

      # 10. Post-install message
      def show_post_install
        return if options[:quiet]

        say ""
        say "Problem reports are set up.", :green
        say ""
        say "Next steps:", :yellow
        say "  - Add the table: bin/rails db:migrate"
        say "  - Link to the report page from your layout or error pages: #{options[:path]}/new"
        say "    (app/views/problem_reports/_form.html.erb also fits in a dialog)"
        say "  - Reports are listed at #{reports_path}"
        say_backstage_access if @backstage_signin
        if @mcp_tools_installed
          say ""
          say "MCP tools (admin only): app/models/mcp/tools/problem_reports.rb", :green
          say "  list_problem_reports, get_problem_report#{", resolve_problem_report" if options[:mcp_write]}"
        end
        if mcp_write_pending?(:problem_reports)
          say ""
          say "app/models/mcp/tools/problem_reports.rb was already there without resolve_problem_report.", :yellow
          say "Delete it and rerun with --mcp-write to add it."
        end
        if @user_pending
          say ""
          say "Add to app/models/user.rb:", :yellow
          say "  has_many :problem_reports, dependent: :destroy"
        end
        if @nav_pending
          say ""
          say "Add a Reports tab to the admin navigation:", :yellow
          say reports_tab
        end
        say_backstage_signin_pending
        say ""
      end

      private

      def accounts? = backstage_file?("app/models/account.rb")

      def reports_path = "#{options[:prefix]}/reports"

      # The Security layout renders the toaster the resolve notice needs; the
      # overview layout does not.
      def backstage_layout
        backstage_file?("app/views/layouts/backstage/security.html.erb") ? "backstage/security" : "admin"
      end

      def migration_version
        "[#{Rails::VERSION::MAJOR}.#{Rails::VERSION::MINOR}]"
      end

      def backstage_routes
        <<~RUBY
          scope "#{options[:prefix]}", module: :backstage, as: :backstage do
            resources :problem_reports, only: %i[index show], path: "reports" do
              resource :resolution, only: %i[create destroy], module: :problem_reports
            end
          end
        RUBY
      end

      def reports_tab
        <<~ERB.gsub(/^(?=.)/, "          ")

          <%= link_to "#{reports_path}",
              class: "inline-flex shrink-0 items-center gap-1.5 whitespace-nowrap border-b-2 px-1 py-3 text-sm font-medium \#{request.path.start_with?('#{reports_path}') ? 'border-primary text-primary' : 'border-transparent text-muted-foreground hover:text-foreground'}" do %>
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" class="size-4" aria-hidden="true"><path d="M22 17a2 2 0 0 1-2 2H6.828a2 2 0 0 0-1.414.586l-2.202 2.202A.71.71 0 0 1 2 21.286V5a2 2 0 0 1 2-2h16a2 2 0 0 1 2 2z"/><path d="M12 7v2"/><path d="M12 13h.01"/></svg>
            <span>Reports</span>
          <% end %>
        ERB
      end
    end
  end
end
