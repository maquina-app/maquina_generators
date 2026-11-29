require "rails/generators"
require_relative "../backstage_signin/backstage_signin"

module Maquina
  module Generators
    class MissionControlJobsGenerator < Rails::Generators::Base
      include BackstageSignin

      source_root File.expand_path("templates", __dir__)

      class_option :prefix, type: :string, required: true,
        desc: "Base path prefix (e.g. /admin)"
      class_option :user_env_var, type: :string, default: "MISSION_CONTROL_JOBS_USER",
        desc: "Environment variable for HTTP auth username"
      class_option :password_env_var, type: :string, default: "MISSION_CONTROL_JOBS_PASSWORD",
        desc: "Environment variable for HTTP auth password"
      class_option :copy_views, type: :boolean, default: true,
        desc: "Copy custom Mission Control Jobs views to the host app"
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
        copy_file "app/helpers/mission_control_helper.rb",
          "app/helpers/mission_control_helper.rb"
      end

      # 3. Initializer
      def create_initializer
        return if backstage_signin_converted?(MISSION_CONTROL_INITIALIZER, "http_basic_auth_user")

        template "config/initializers/mission_control.rb.tt",
          "config/initializers/mission_control.rb"
      end

      # 4. Add gem to Gemfile
      def add_gem
        gemfile_path = File.join(destination_root, "Gemfile")
        if File.exist?(gemfile_path)
          content = File.read(gemfile_path)
          unless content.include?('gem "mission_control-jobs"')
            append_to_file "Gemfile", "\ngem \"mission_control-jobs\"\n"
          end
        end
      end

      # 5. Routes
      def add_route
        mount_path = "#{options[:prefix]}/jobs"

        route "mount MissionControl::Jobs::Engine, at: \"#{mount_path}\""
      end

      # 6. Admin navigation
      def create_admin_navigation
        nav_path = "app/views/layouts/_admin_navigation.html.erb"
        return if File.exist?(File.join(destination_root, nav_path))

        template "app/views/layouts/_admin_navigation.html.erb.tt", nav_path
      end

      # 7. Layout
      def copy_layout
        layout_files.each { |f| copy_file f, f }
      end

      # 7b. Backstage dashboard — admin overview at the prefix root, linking to
      #     the installed engines. Shared with the solid_errors generator, so
      #     guard every step for idempotency when both run.
      def create_backstage_dashboard
        install_backstage_dashboard
      end

      # 8. Custom views
      def copy_views
        return unless options[:copy_views]

        view_files.each { |f| copy_file f, f }
      end

      # The backstage behind the app's Clave sign-in instead of Basic Auth,
      # when Clave is installed (BackstageSignin).
      def put_backstage_behind_signin
        @backstage_signin = install_backstage_signin
      end

      # 9. Bundle install
      def run_bundle_install
        return unless rails_app?

        Bundler.with_unbundled_env do
          system("bundle install", chdir: destination_root)
        end
      end

      # 10. Post-install message
      def show_post_install
        return if options[:quiet]

        say ""
        say "Mission Control Jobs has been installed!", :green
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
      end

      private

      def rails_app?
        File.exist?(File.join(destination_root, "bin/rails"))
      end

      # Idempotent install of the shared backstage dashboard (controller, layout,
      # prefix-aware view, and the prefix-root route). Safe to run from both this
      # generator and solid_errors.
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

      def layout_files
        layouts_dir = File.join(self.class.source_root, "app/views/layouts/mission_control")
        Dir.glob("**/*.erb", base: layouts_dir).map do |file|
          File.join("app/views/layouts/mission_control", file)
        end
      end

      def view_files
        views_dir = File.join(self.class.source_root, "app/views/mission_control")
        Dir.glob("**/*.erb", base: views_dir).map do |file|
          File.join("app/views/mission_control", file)
        end
      end
    end
  end
end
