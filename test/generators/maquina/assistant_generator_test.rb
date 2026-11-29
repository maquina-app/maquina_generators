require "test_helper"
require "support/rails_auth_app"
require "action_view"
require "generators/maquina/assistant/assistant_generator"
require "generators/maquina/assistant_tool/assistant_tool_generator"

class Maquina::Generators::AssistantGeneratorTest < Rails::Generators::TestCase
  include RailsAuthApp

  tests Maquina::Generators::AssistantGenerator
  destination File.expand_path("../../tmp", __dir__)

  TEMPLATES = File.expand_path("../../../lib/generators/maquina", __dir__)
  BACKSTAGE_CONTROLLER = File.read(File.join(TEMPLATES, "security/templates/app/controllers/backstage_controller.rb.tt"))
  NAVIGATION = ERB.new(File.read(File.join(TEMPLATES, "security/templates/app/views/layouts/_admin_navigation.html.erb.tt")))
    .result_with_hash(options: {prefix: "/admin"})
  LAYOUT = <<~ERB
    <!DOCTYPE html>
    <html>
      <body>
        <%= yield %>
      </body>
    </html>
  ERB
  LOCK = <<~LOCK
    GEM
      remote: https://rubygems.org/
      specs:
        maquina-components (0.8.2)
        nexo_ai (0.17.0)
          ruby_llm (~> 2.2.0)
  LOCK

  setup do
    prepare_destination
    write_host_app
  end

  test "refuses without the app's sign-in" do
    FileUtils.rm_rf(File.join(destination_root, "app/controllers/concerns"))

    assert_match(/needs the app's sign-in/, capture(:stderr) { run_generator %w[--prefix /admin] })
    assert_no_file "app/models/assistant.rb"
  end

  test "refuses without an Account" do
    FileUtils.rm(File.join(destination_root, "app/models/account.rb"))

    assert_match(/needs an Account model/, capture(:stderr) { run_generator %w[--prefix /admin] })
  end

  test "refuses without a backstage" do
    FileUtils.rm(File.join(destination_root, "app/controllers/backstage_controller.rb"))

    assert_match(/maquina:security --prefix \/admin/, capture(:stderr) { run_generator %w[--prefix /admin] })
  end

  test "refuses a maquina-components older than 0.8.2, whose drawer close button pulls in the page" do
    write "Gemfile.lock", LOCK.sub("maquina-components (0.8.2)", "maquina-components (0.8.1)")

    assert_match(/maquina-components 0\.8\.2 or later.*\(0\.8\.1 is installed\)/, capture(:stderr) { run_generator %w[--prefix /admin] })
    assert_no_file "app/models/assistant.rb"
  end

  test "refuses without Nexo and ruby_llm's chat tables, and says how to add them" do
    FileUtils.rm(File.join(destination_root, "app/models/chat.rb"))

    error = capture(:stderr) { run_generator %w[--prefix /admin] }

    assert_match(/bundle add nexo_ai/, error)
    assert_match(/rails g ruby_llm:install/, error)
    assert_no_file "app/models/assistant.rb"
  end

  test "installs the assistant on Rails' sign-in" do
    run_generator %w[--prefix /admin]

    assert_migration "db/migrate/create_assistant_tables.rb" do |content|
      assert_match(/add_index :chats, \[:agent_name, :instance_id\], unique: true/, content)
      assert_match(/add_column :accounts, :assistant_enabled, :boolean, default: false, null: false/, content)
      assert_match(/create_table :assistant_vaults/, content)
      assert_match(/create_table :assistant_exchanges/, content)
    end
    assert_file "app/models/assistant.rb", /PROVIDER = :ollama_cloud/
    assert_file "config/initializers/assistant.rb" do |content|
      assert_match(/config\.ollama_cloud_api_key = assistant\[:api_key\]/, content)
      assert_match(/"deepseek-v4\.1-flash"/, content)
    end
    assert_file "app/agents/assistant_agent.rb", /permissions :read_only/
    assert_file "app/models/user.rb", /class User < ApplicationRecord\n  has_many :assistant_exchanges, class_name: "Assistant::Exchange", dependent: :destroy\n  has_one :assistant_vault/
    assert_file "app/controllers/backstage_controller.rb", /before_action :require_backstage_access/
    assert_file "app/controllers/backstage/assistant_accounts_controller.rb", /layout "backstage\/security"/
    assert_file "app/views/layouts/application.html.erb", /    <%= render "assistant\/panel", page: "\#\{controller_path\}#\#\{action_name\}" if authenticated\? %>\n  <\/body>/
    assert_file "config/recurring.yml", /purge_assistant_conversations:\n    class: Assistant::PurgeJob/
    assert_file "test/test_helper.rb", /require_relative "test_helpers\/assistant_test_helper"/
    assert_file "config/environments/test.rb", /assistant-test-primary-key/
    assert_file "test/fixtures/ruby_llm_models.yml", /provider: ollama_cloud/
    assert_empty clave_only_calls
  end

  test "draws the panel's and the backstage's routes" do
    run_generator %w[--prefix /admin --path /ask]

    assert_file "config/routes.rb" do |content|
      assert_match(/resources :assistant_exchanges, only: :create, path: "ask" do\n    resource :handoff, only: :create, module: :assistant\n  end/, content)
      assert_match(/scope "\/admin", module: :backstage, as: :backstage do\n    resources :assistant_accounts, only: :index, path: "assistant" do/, content)
    end
  end

  test "another provider and model go into the initializer, the module and the fixture" do
    run_generator %w[--prefix /admin --provider anthropic --model claude-haiku-5-5]

    assert_file "config/initializers/assistant.rb", /config\.anthropic_api_key = assistant\[:api_key\]/
    assert_file "app/models/assistant.rb", /PROVIDER = :anthropic/
    assert_file "test/fixtures/ruby_llm_models.yml", /model_id: claude-haiku-5-5\n  name: claude-haiku-5-5\n  provider: anthropic/
  end

  test "adds the Assistant tab to the admin navigation" do
    run_generator %w[--prefix /admin]

    assert_file "app/views/layouts/_admin_navigation.html.erb" do |content|
      assert_operator content.index("<span>Security</span>"), :<, content.index("<span>Assistant</span>")
    end
  end

  test "what it can't place is listed after the install" do
    write "app/views/layouts/_admin_navigation.html.erb", "<nav>custom</nav>\n"
    write "app/views/layouts/application.html.erb", "<%= yield %>\n"
    FileUtils.rm(File.join(destination_root, "config/recurring.yml"))

    output = run_generator %w[--prefix /admin]

    assert_match(/Add an Assistant tab/, output)
    assert_match(/Render the panel in the layout/, output)
    assert_match(/Add to config\/recurring\.yml/, output)
  end

  test "with Clave, it installs the same way" do
    write "app/models/user.rb", "class User < ApplicationRecord\n  belongs_to :account\nend\n"
    write "app/models/email_verification.rb", "class EmailVerification < ApplicationRecord\nend\n"

    run_generator %w[--prefix /admin]

    assert_file "app/models/user.rb", /has_one :assistant_vault/
  end

  test "a second run changes nothing" do
    run_generator %w[--prefix /admin]
    first = snapshot
    run_generator %w[--prefix /admin]

    assert_equal first, snapshot
  end

  test "the generated Ruby and ERB compile" do
    run_generator %w[--prefix /admin]
    capture(:stdout) { Maquina::Generators::AssistantToolGenerator.start(%w[order_status], destination_root:) }

    snapshot.each do |path, content|
      next if path.start_with?("app/views/layouts/")

      if path.end_with?(".rb")
        RubyVM::InstructionSequence.compile(content, path)
      elsif path.end_with?(".erb")
        RubyVM::InstructionSequence.compile("def render_template\n#{ActionView::Template::Handlers::ERB::Erubi.new(content).src}\nend", path)
      end
    end
  end

  test "assistant_tool adds a tool and its test" do
    run_generator %w[--prefix /admin]

    capture(:stdout) { Maquina::Generators::AssistantToolGenerator.start(%w[order_status --description Why\ an\ order\ waits], destination_root:) }

    assert_file "app/models/assistant/tools/order_status.rb" do |content|
      assert_match(/class Assistant::Tools::OrderStatus < Assistant::Tool/, content)
      assert_match(/description "Why an order waits"/, content)
    end
    assert_file "test/models/assistant/tools/order_status_test.rb", /class Assistant::Tools::OrderStatusTest/
  end

  test "assistant_tool refuses before the assistant, and a name that isn't one" do
    assert_match(/Run `rails g maquina:assistant` first/,
      capture(:stderr) { Maquina::Generators::AssistantToolGenerator.start(%w[order_status], destination_root:) })

    run_generator %w[--prefix /admin]
    assert_match(/is not a tool name/,
      capture(:stderr) { Maquina::Generators::AssistantToolGenerator.start(%w[OrderStatus], destination_root:) })
  end

  private

  def write_host_app
    write "config/routes.rb", "Rails.application.routes.draw do\nend\n"
    write "Gemfile", "source \"https://rubygems.org\"\n"
    write "Gemfile.lock", LOCK
    write "app/models/chat.rb", "class Chat < ApplicationRecord\n  acts_as_chat\nend\n"
    write "app/controllers/backstage_controller.rb", BACKSTAGE_CONTROLLER
    write "app/views/layouts/_admin_navigation.html.erb", NAVIGATION
    write "app/views/layouts/backstage/security.html.erb", "<%= yield %>\n"
    write "app/views/layouts/application.html.erb", LAYOUT
    write "config/recurring.yml", "production:\n  clear_solid_queue:\n    command: \"x\"\n"
    write "config/environments/test.rb", "Rails.application.configure do\n  config.eager_load = false\nend\n"
    write "test/test_helper.rb", "ENV[\"RAILS_ENV\"] ||= \"test\"\nrequire_relative \"../config/environment\"\nrequire \"rails/test_help\"\n"
    write_rails_auth
  end

  def snapshot
    Dir.glob("**/*", base: destination_root).sort
      .reject { |path| File.directory?(File.join(destination_root, path)) }
      .to_h { |path| [path, File.read(File.join(destination_root, path))] }
  end

  def write(path, content)
    full = File.join(destination_root, path)
    FileUtils.mkdir_p(File.dirname(full))
    File.write(full, content)
  end
end
