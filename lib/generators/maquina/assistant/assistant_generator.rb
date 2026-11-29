require "rails/generators"
require "rails/generators/migration"
require_relative "../backstage_signin/backstage_signin"

module Maquina
  module Generators
    # An in-app help assistant on Nexo: a panel where signed-in users ask how to
    # do something, why something won't let them, or what a message means. Each
    # question goes through five checks that each refuse when unsure: limits and
    # placeholders (Intake), a classifier call (Gated), a read-only agent, a
    # check of its answer (Reply), and counts in the backstage.
    class AssistantGenerator < Rails::Generators::Base
      include Rails::Generators::Migration
      include BackstageSignin

      source_root File.expand_path("templates", __dir__)

      USER_CLASS = /^class User < ApplicationRecord\n/
      BODY_END = %r{^([ \t]*)</body>}
      # The tab the Assistant tab goes after, whichever the app has.
      REPORTS_TAB_END = %r{<span>Reports</span>\n\s*<% end %>\n}
      SECURITY_TAB_END = %r{<span>Security</span>\n\s*<% end %>\n}
      CHAT_MODEL = "app/models/chat.rb"
      # The panel is a drawer rendered from the layout; 0.8.2 keeps the page out
      # of its close button.
      COMPONENTS_VERSION = Gem::Version.new("0.8.2")
      COMPONENTS_LOCK = /^    maquina-components \(([^)]+)\)/
      CONFIGURE_BLOCK = /^Rails\.application\.configure do\n/
      LAYOUT = "app/views/layouts/application.html.erb"
      NAVIGATION = "app/views/layouts/_admin_navigation.html.erb"

      MODELS = %w[
        app/models/assistant/vault.rb
        app/models/assistant/directory.rb
        app/models/assistant/guide.rb
        app/models/assistant/reply.rb
        app/models/assistant/tool.rb
        app/models/assistant/exchange.rb
        app/models/assistant/exchange/intake.rb
        app/models/assistant/exchange/gated.rb
        app/models/assistant/exchange/answerable.rb
        app/models/assistant/tools/search_guide.rb
        app/models/assistant/tools/read_guide_section.rb
        app/agents/assistant_agent.rb
        app/jobs/assistant/answer_job.rb
        app/jobs/assistant/purge_job.rb
      ].freeze
      VIEWS = %w[
        app/views/assistant/_panel.html.erb
        app/views/assistant/_form.html.erb
        app/views/assistant/_exchange.html.erb
        app/views/assistant/_answer.html.erb
        app/views/assistant/_progress.html.erb
        app/views/assistant/_chip.html.erb
        app/views/assistant/_checked.html.erb
        app/views/assistant/_sources.html.erb
        app/views/assistant/_suggestions.html.erb
        app/views/assistant/_handoff.html.erb
        app/views/assistant/_trigger.html.erb
        app/views/backstage/assistant_accounts/index.html.erb
        app/javascript/controllers/assistant_panel_controller.js
        config/locales/assistant.en.yml
        config/locales/assistant.es.yml
      ].freeze
      TESTS = %w[
        test/test_helpers/assistant_test_helper.rb
        test/models/assistant/vault_test.rb
        test/models/assistant/reply_test.rb
        test/models/assistant/exchange_test.rb
        test/controllers/assistant_exchanges_controller_test.rb
        test/jobs/assistant/purge_job_test.rb
      ].freeze

      class_option :prefix, type: :string, required: true,
        desc: "The backstage's path prefix (e.g. /admin)"
      class_option :path, type: :string, default: "/assistant",
        desc: "Path the panel posts questions to"
      class_option :model, type: :string, default: "deepseek-v4.1-flash",
        desc: "Model id, used when credentials set none"
      class_option :provider, type: :string, default: "ollama_cloud",
        desc: "ruby_llm provider"
      class_option :quiet, type: :boolean, default: false,
        desc: "Suppress post-install instructions"

      def self.next_migration_number(dirname)
        current = Time.now.utc.strftime("%Y%m%d%H%M%S")
        existing = Dir.glob("#{dirname}/[0-9]*_*.rb").map { |f| File.basename(f).split("_", 2).first }.max
        (existing && existing >= current) ? existing.succ : current
      end

      # 1. The sign-in (an answer is for a signed-in user), an Account (the
      #    switch and the budget are per account), a backstage the sign-in can
      #    take over, and Nexo with ruby_llm's chat tables.
      def require_prerequisites
        require_authentication!("assistant")
        refuse("needs an Account model (app/models/account.rb): the assistant is turned on per account.") unless backstage_file?("app/models/account.rb")
        refuse("adds a page to the backstage. Run `rails g maquina:security --prefix #{options[:prefix]}` (or maquina:solid_errors) first.") unless backstage_file?(BACKSTAGE_CONTROLLER)

        content = File.read(File.join(destination_root, BACKSTAGE_CONTROLLER))
        convertible = content.match?(BACKSTAGE_CLASS) && content.match?(CLASS_END)
        unless content.include?("require_backstage_access") || convertible
          refuse("found #{BACKSTAGE_CONTROLLER} changed by hand with no require_backstage_access. Put the backstage behind the sign-in first, or the assistant page would be open.")
        end

        lock = File.exist?(File.join(destination_root, "Gemfile.lock")) ? File.read(File.join(destination_root, "Gemfile.lock")) : ""
        components = lock[COMPONENTS_LOCK, 1]
        unless components && Gem::Version.new(components) >= COMPONENTS_VERSION
          refuse("renders its panel with maquina-components #{COMPONENTS_VERSION} or later. Run `bundle update maquina-components`" \
            "#{" (#{components} is installed)" if components}.")
        end

        chat = File.join(destination_root, CHAT_MODEL)
        return if lock.match?(/^    nexo_ai \(/) && File.exist?(chat) && File.read(chat).include?("acts_as_chat")

        refuse("runs on Nexo and ruby_llm's chat tables. First run:\n  bundle add nexo_ai\n  bin/rails g ruby_llm:install\n  bin/rails g nexo:install")
      end

      # 2. The backstage behind the sign-in (BackstageSignin), as the other
      #    backstage generators do.
      def put_backstage_behind_signin
        @backstage_signin = install_backstage_signin
      end

      # 3. Tables: Nexo's thread columns on chats, the per-account switch, the
      #    vaults and the exchanges.
      def create_tables
        return if Dir.glob(File.join(destination_root, "db/migrate/*_create_assistant_tables.rb")).any?

        migration_template "db/create_assistant_tables.rb.tt", "db/migrate/create_assistant_tables.rb"
      end

      # 4. Configuration and prompts
      def create_configuration
        template "config/initializers/assistant.rb.tt", "config/initializers/assistant.rb"
        template "config/assistant/scope.md.tt", "config/assistant/scope.md"
        copy_file "config/assistant/gate.md", "config/assistant/gate.md"
        copy_file "config/assistant/instructions.md", "config/assistant/instructions.md"
      end

      # 5. Models, agent, tools and jobs
      def create_models
        template "app/models/assistant.rb.tt", "app/models/assistant.rb"
        MODELS.each { |path| copy_file path, path }
      end

      def add_associations_to_user
        content = File.read(File.join(destination_root, USER_MODEL))
        return if content.include?("has_many :assistant_exchanges")
        return @user_pending = true unless content.match?(USER_CLASS)

        inject_into_file USER_MODEL, user_associations, after: USER_CLASS
      end

      # 6. Controllers and routes
      def create_controllers
        copy_file "app/controllers/assistant_exchanges_controller.rb", "app/controllers/assistant_exchanges_controller.rb"
        copy_file "app/controllers/assistant/handoffs_controller.rb", "app/controllers/assistant/handoffs_controller.rb"
        copy_file "app/controllers/concerns/assistant_enabled.rb", "app/controllers/concerns/assistant_enabled.rb"
        template "app/controllers/backstage/assistant_accounts_controller.rb.tt", "app/controllers/backstage/assistant_accounts_controller.rb"
        copy_file "app/controllers/backstage/assistant_accounts/activations_controller.rb",
          "app/controllers/backstage/assistant_accounts/activations_controller.rb"
        route backstage_routes
        route panel_routes
      end

      # 7. Views, Stimulus controllers and copy
      def create_views
        VIEWS.each { |path| copy_file path, path }
      end

      # 8. The panel in the layout, for signed-in pages
      def add_panel_to_layout
        full_path = File.join(destination_root, LAYOUT)
        return @layout_pending = true unless File.exist?(full_path)

        content = File.read(full_path)
        return if content.include?("assistant/panel")
        return @layout_pending = true unless content.match?(BODY_END)

        indent = content[BODY_END, 1]
        inject_into_file LAYOUT, "#{indent}  #{panel_render}\n", before: BODY_END
      end

      # 9. Admin navigation
      def add_navigation_tab
        full_path = File.join(destination_root, NAVIGATION)
        return @nav_pending = true unless File.exist?(full_path)

        content = File.read(full_path)
        return if content.include?(assistant_path)

        anchor = [REPORTS_TAB_END, SECURITY_TAB_END].find { |tab_end| content.match?(tab_end) }
        return @nav_pending = true unless anchor

        inject_into_file NAVIGATION, assistant_tab, after: anchor
      end

      # 10. Daily purge of quiet conversations
      def add_recurring_purge
        path = File.join(destination_root, "config/recurring.yml")
        content = File.exist?(path) ? File.read(path) : ""
        return if content.include?("purge_assistant_conversations")

        if content.match?(/^production:\n/)
          inject_into_file "config/recurring.yml", recurring_entry, after: /^production:\n/
        else
          @recurring_pending = true
        end
      end

      # 11. Tests
      def create_tests
        TESTS.each { |path| copy_file path, path }
        template "test/fixtures/ruby_llm_models.yml.tt", "test/fixtures/ruby_llm_models.yml"
        template "test/integration/backstage_assistant_test.rb.tt", "test/integration/backstage_assistant_test.rb"
        add_test_encryption_keys

        helper = "test/test_helper.rb"
        full_path = File.join(destination_root, helper)
        return unless File.exist?(full_path)
        return if File.read(full_path).include?("assistant_test_helper")

        inject_into_file helper, %(require_relative "test_helpers/assistant_test_helper"\n), after: %r{require "rails/test_help"\n}
      end

      # 12. Post-install message
      def show_post_install
        return if options[:quiet]

        say ""
        say "The assistant is set up.", :green
        say ""
        say "Next steps:", :yellow
        say "  - Add the tables: bin/rails db:migrate"
        say "  - The placeholder vault is encrypted: if credentials have no"
        say "    active_record_encryption keys, run bin/rails db:encryption:init and add them."
        say "  - Add the provider key to credentials (bin/rails credentials:edit):"
        say "      assistant:"
        say "        api_key: ..."
        say "        model: #{options[:model]}"
        say "  - Describe the app in config/assistant/scope.md, and fill in"
        say "    app/models/assistant/directory.rb (names to swap for placeholders) and"
        say "    app/models/assistant/guide.rb (the help the assistant answers from)."
        say "  - Open the panel with app/views/assistant/_trigger.html.erb, or any"
        say "    components/drawer/trigger with for_id: \"drawer-provider-assistant\"."
        say "  - Turn it on for an account at #{assistant_path}"
        say "  - Add read-only tools with: bin/rails g maquina:assistant_tool NAME"
        say_backstage_access if @backstage_signin
        if @user_pending
          say ""
          say "Add to app/models/user.rb:", :yellow
          say user_associations
        end
        if @layout_pending
          say ""
          say "Render the panel in the layout of signed-in pages:", :yellow
          say "  #{panel_render}"
        end
        if @nav_pending
          say ""
          say "Add an Assistant tab to the admin navigation:", :yellow
          say assistant_tab
        end
        if @test_keys_pending
          say ""
          say "Add to config/environments/test.rb, inside the configure block:", :yellow
          say test_encryption_keys
        end
        if @recurring_pending
          say ""
          say "Add to config/recurring.yml under your production (or shared) key:", :yellow
          say recurring_entry
        end
        say_backstage_signin_pending
        say ""
      end

      private

      # The vault is encrypted. Tests get keys of their own when credentials
      # carry none; development and production need real ones.
      def add_test_encryption_keys
        path = "config/environments/test.rb"
        full_path = File.join(destination_root, path)
        return unless File.exist?(full_path)

        content = File.read(full_path)
        return if content.include?("assistant-test-primary-key")
        return @test_keys_pending = true unless content.match?(CONFIGURE_BLOCK)

        inject_into_file path, test_encryption_keys, after: CONFIGURE_BLOCK
      end

      def test_encryption_keys
        <<-RUBY
  # maquina:assistant encrypts each user's placeholder vault. Keys for the tests
  # when credentials carry none; elsewhere run bin/rails db:encryption:init.
  unless Rails.application.credentials.active_record_encryption.present?
    config.active_record.encryption.primary_key = "assistant-test-primary-key"
    config.active_record.encryption.deterministic_key = "assistant-test-deterministic-key"
    config.active_record.encryption.key_derivation_salt = "assistant-test-key-derivation-salt"
  end
        RUBY
      end

      def refuse(message)
        raise Thor::Error, "maquina:assistant #{message}"
      end

      def assistant_path = "#{options[:prefix]}/assistant"

      # The Security layout renders the toaster the switch's notice needs; the
      # overview layout does not.
      def backstage_layout
        backstage_file?("app/views/layouts/backstage/security.html.erb") ? "backstage/security" : "admin"
      end

      def migration_version
        "[#{Rails::VERSION::MAJOR}.#{Rails::VERSION::MINOR}]"
      end

      def user_associations
        %(  has_many :assistant_exchanges, class_name: "Assistant::Exchange", dependent: :destroy\n) +
          %(  has_one :assistant_vault, class_name: "Assistant::Vault", dependent: :destroy\n)
      end

      def panel_render
        %(<%= render "assistant/panel", page: "\#{controller_path}#\#{action_name}" if authenticated? %>)
      end

      def panel_routes
        <<~RUBY
          resources :assistant_exchanges, only: :create, path: "#{options[:path].delete_prefix("/")}" do
            resource :handoff, only: :create, module: :assistant
          end
        RUBY
      end

      def backstage_routes
        <<~RUBY
          scope "#{options[:prefix]}", module: :backstage, as: :backstage do
            resources :assistant_accounts, only: :index, path: "assistant" do
              resource :activation, only: %i[create destroy], module: :assistant_accounts
            end
          end
        RUBY
      end

      def assistant_tab
        <<~ERB.gsub(/^(?=.)/, "          ")

          <%= link_to "#{assistant_path}",
              class: "inline-flex shrink-0 items-center gap-1.5 whitespace-nowrap border-b-2 px-1 py-3 text-sm font-medium \#{request.path.start_with?('#{assistant_path}') ? 'border-primary text-primary' : 'border-transparent text-muted-foreground hover:text-foreground'}" do %>
            <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" class="size-4" aria-hidden="true"><path d="M12 8V4H8"/><rect width="16" height="12" x="4" y="8" rx="2"/><path d="M2 14h2"/><path d="M20 14h2"/><path d="M15 13v2"/><path d="M9 13v2"/></svg>
            <span>Assistant</span>
          <% end %>
        ERB
      end

      def recurring_entry
        <<~YAML.gsub(/^/, "  ")
          purge_assistant_conversations:
            class: Assistant::PurgeJob
            schedule: every day at 4:45am
        YAML
      end
    end
  end
end
