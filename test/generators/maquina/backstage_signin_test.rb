require "test_helper"
require "support/rails_auth_app"
require "generators/maquina/solid_errors/solid_errors_generator"
require "generators/maquina/mission_control_jobs/mission_control_jobs_generator"
require "generators/maquina/security/security_generator"
require "generators/maquina/mcp/mcp_generator"

# The dashboard generators put the backstage behind the app's Clave sign-in
# when Clave is installed (BackstageSignin), and keep the shared Basic Auth
# login when it is not.
class Maquina::Generators::BackstageSigninTest < Rails::Generators::TestCase
  include RailsAuthApp

  tests Maquina::Generators::SolidErrorsGenerator
  destination File.expand_path("../../tmp", __dir__)

  USER_MODEL = <<~RUBY
    class User < ApplicationRecord
      belongs_to :account
      has_many :sessions, dependent: :destroy

      def blocked?
        blocked_at.present?
      end

      private

      def email_cannot_contain_plus
      end
    end
  RUBY

  setup do
    prepare_destination
    write_host_app
  end

  test "without Clave the backstage keeps its Basic Auth" do
    output = run_generator %w[--prefix /admin]

    assert_file "app/controllers/backstage_controller.rb" do |content|
      assert_no_match(/include Authentication|require_backstage_access/, content)
    end
    assert_file "app/controllers/backstage_dashboard_controller.rb", /authenticate_or_request_with_http_basic/
    assert_file "config/initializers/solid_errors.rb", /config\.solid_errors\.password = /
    assert_no_file "test/integration/backstage_access_test.rb"
    assert_match(/username: your_user/, output)
  end

  test "an email verification without Rails' sign-in keeps Basic Auth" do
    write_clave
    FileUtils.rm(File.join(destination_root, "app/models/email_verification.rb"))

    run_generator %w[--prefix /admin]

    assert_file "app/controllers/backstage_controller.rb" do |content|
      assert_no_match(/include Authentication/, content)
    end
    assert_file "app/models/user.rb" do |content|
      assert_no_match(/backstage_access\?/, content)
    end
  end

  test "with Rails' sign-in the backstage opens to admins of an account with allow_backstage" do
    write_rails_auth

    output = run_generator %w[--prefix /admin]

    assert_file "app/controllers/backstage_controller.rb", /raise ActiveRecord::RecordNotFound unless Current\.user&\.backstage_access\?/
    assert_file "app/models/user.rb" do |content|
      assert_match(/  def backstage_access\?\n    account\.allow_backstage\? && admin\?\n  end\n/, content)
      assert_no_match(/blocked\?|backstage_emails/, content)
    end
    assert_migration "db/migrate/add_allow_backstage_to_accounts.rb",
      /add_column :accounts, :allow_backstage, :boolean, default: false, null: false/
    assert_file "test/fixtures/accounts.yml", /^backstage:\n  name: Backstage\n  allow_backstage: true\n/
    assert_file "test/fixtures/users.yml" do |content|
      assert_match(/^backstage_operator:\n(  .*\n)*  password_digest: <%= BCrypt::Password\.create\("password"\) %>\n  role: admin\n/, content)
      assert_match(/^backstage_member:\n(  .*\n)*  role: member\n/, content)
    end
    assert_file "test/integration/backstage_access_test.rb" do |content|
      assert_match(/test "an admin of an account with the backstage off gets not found"/, content)
      assert_no_match(/block!|backstage_emails/, content)
      assert RubyVM::InstructionSequence.compile(content)
    end
    assert_empty clave_only_calls
    assert_match(/update!\(allow_backstage: true\)/, output)
  end

  test "keeps an app's own backstage_access? and adds the column once" do
    write_rails_auth
    user = File.join(destination_root, "app/models/user.rb")
    File.write(user, File.read(user).sub(/^end\n\z/, "\n  def backstage_access? = can_manage_account?\nend\n"))

    run_generator %w[--prefix /admin]
    run_sibling Maquina::Generators::MissionControlJobsGenerator

    assert_file "app/models/user.rb" do |content|
      assert_equal 1, content.scan("def backstage_access?").size
      assert_match(/def backstage_access\? = can_manage_account\?/, content)
    end
    assert_equal 1, Dir.glob(File.join(destination_root, "db/migrate/*_add_allow_backstage_to_accounts.rb")).size
  end

  test "with Rails' sign-in and no admin role it leaves backstage_access? to the app" do
    write_rails_auth(role_enum: false)

    output = run_generator %w[--prefix /admin]

    assert_file "app/models/user.rb" do |content|
      assert_no_match(/backstage_access\?/, content)
    end
    assert_match(%r{- app/models/user\.rb}, output)
  end

  test "with Clave the backstage is behind the app's sign-in" do
    write_clave

    output = run_generator %w[--prefix /admin]

    assert_file "app/controllers/backstage_controller.rb" do |content|
      assert_match(/class BackstageController < ActionController::Base\n  # The app's sign-in/, content)
      assert_match(/  include Authentication\n\n.*\n.*\n  before_action :require_backstage_access\n/, content)
      assert_match(/helper SolidErrorsHelper/, content)
      assert_match(/raise ActiveRecord::RecordNotFound unless Current\.user&\.backstage_access\?/, content)
      assert_match(/redirect_to main_app\.new_session_path\n    response\.status = :see_other if request\.patch\? \|\| request\.put\? \|\| request\.delete\?/, content)
      assert RubyVM::InstructionSequence.compile(content)
    end
    assert_file "app/controllers/backstage_dashboard_controller.rb" do |content|
      assert_no_match(/http_basic|require_backstage_credentials|private/, content)
      assert_match(/behind the same backstage sign-in/, content)
      assert RubyVM::InstructionSequence.compile(content)
    end
    assert_file "config/initializers/solid_errors.rb" do |content|
      assert_no_match(/config\.solid_errors\.(username|password)/, content)
      assert_match(/a password turns Basic Auth back on/, content)
    end
    assert_file "app/models/user.rb" do |content|
      assert_match(/  def backstage_access\?\n    !blocked\? && self\.class\.backstage_emails\.include\?\(email_address\)\n  end\n\n  private\n/, content)
      assert_match(/Rails\.application\.credentials\.dig\(:backstage, :emails\)/, content)
      assert RubyVM::InstructionSequence.compile(content)
    end
    assert_file "test/integration/backstage_access_test.rb", /class BackstageAccessTest < ActionDispatch::IntegrationTest/
    assert_file "test/fixtures/users.yml" do |content|
      assert_match(/^backstage_operator:\n  email_address: backstage-operator@example\.com\n/, content)
      assert_match(/^backstage_member:\n/, content)
    end
    assert_file "test/fixtures/accounts.yml", /^backstage:\n  name: Backstage\n/
    assert_match(/emails:\n\s+- you@example\.com/, output)
    assert_no_match(/username: your_user/, output)
  end

  test "Mission Control Jobs and Security convert their files too" do
    write_clave

    run_generator %w[--prefix /admin]
    run_sibling Maquina::Generators::MissionControlJobsGenerator
    run_sibling Maquina::Generators::SecurityGenerator

    assert_file "config/initializers/mission_control.rb" do |content|
      assert_no_match(/http_basic_auth_(user|password)/, content)
      assert_match(/MissionControl::Jobs\.http_basic_auth_enabled = false/, content)
    end
    assert_file "app/controllers/backstage/security_controller.rb" do |content|
      assert_no_match(/http_basic|require_backstage_credentials|def authenticate/, content)
      assert_match(/Behind the\n# backstage sign-in/, content)
      assert RubyVM::InstructionSequence.compile(content)
    end
    assert_file "app/controllers/backstage_controller.rb" do |content|
      assert_equal 1, content.scan("include Authentication").size
      assert_equal 1, content.scan("def require_backstage_access").size
    end
    assert_file "app/models/user.rb" do |content|
      assert_equal 1, content.scan("def backstage_access?").size
    end
    assert_file "test/fixtures/users.yml" do |content|
      assert_equal 1, content.scan(/^backstage_operator:/).size
    end
  end

  test "running a dashboard generator again changes nothing" do
    write_clave

    run_generator %w[--prefix /admin]
    first = snapshot
    output = run_generator %w[--prefix /admin]

    assert_equal first, snapshot
    assert_no_match(/conflict/, output)
  end

  # A file the sign-in converted no longer matches its template, so Thor used
  # to ask whether to overwrite it, and with stdin open the run waited forever.
  test "running every dashboard generator again asks nothing" do
    write_clave
    generators = [Maquina::Generators::SolidErrorsGenerator, Maquina::Generators::MissionControlJobsGenerator, Maquina::Generators::SecurityGenerator]
    generators.each { |generator| run_sibling(generator) }
    first = snapshot

    outputs = generators.map { |generator| run_sibling(generator) }

    assert_equal first, snapshot
    outputs.each { |output| assert_no_match(/conflict/, output) }
  end

  test "a file changed by hand keeps its Basic Auth and is named" do
    write_clave
    mkdir_p("app/controllers")
    File.write(File.join(destination_root, "app/controllers/backstage_dashboard_controller.rb"), <<~RUBY)
      class BackstageDashboardController < BackstageController
        before_action :require_backstage_credentials, :check_ip

        def index
        end
      end
    RUBY

    output = run_generator %w[--prefix /admin]

    assert_file "app/controllers/backstage_dashboard_controller.rb", /before_action :require_backstage_credentials, :check_ip/
    assert_match(%r{keep their Basic Auth.*\n.*\n  - app/controllers/backstage_dashboard_controller\.rb}, output)
  end

  test "a user model without a private section gets the methods before its end" do
    write_clave(user: "class User < ApplicationRecord\n  def blocked? = false\nend\n")

    run_generator %w[--prefix /admin]

    assert_file "app/models/user.rb" do |content|
      assert_match(/def blocked\? = false\n\n  # Who may open the backstage/, content)
      assert_match(/  def backstage_access\?\n.*\n  end\nend\n\z/, content)
      assert RubyVM::InstructionSequence.compile(content)
    end
  end

  test "maquina:mcp gives the user the same backstage access its admin tools check" do
    write_clave
    File.write(File.join(destination_root, "app/models/access_token.rb"), "class AccessToken < ApplicationRecord\nend\n")

    output = capture(:stdout) { Maquina::Generators::McpGenerator.start([], destination_root: destination_root) }

    assert_file "app/models/user.rb", /def backstage_access\?/
    assert_file "app/models/mcp/tool_definitions.rb", /user\.backstage_access\? && Mcp\.enabled_for\?\(user\)/
    assert_file "test/test_helpers/mcp_test_helper.rb", /Rails\.configuration\.x\.backstage_emails = MCP_BACKSTAGE_EMAILS\.dup/
    assert_match(/An account's admin role is not enough/, output)
  end

  test "on Rails' sign-in maquina:mcp gates its admin tools on the account's allow_backstage" do
    write_rails_auth
    File.write(File.join(destination_root, "app/models/access_token.rb"), "class AccessToken < ApplicationRecord\nend\n")

    output = capture(:stdout) { Maquina::Generators::McpGenerator.start([], destination_root: destination_root) }

    assert_file "app/models/user.rb", /account\.allow_backstage\? && admin\?/
    assert_migration "db/migrate/add_allow_backstage_to_accounts.rb"
    assert_file "test/test_helpers/mcp_test_helper.rb" do |content|
      assert_match(/accounts\(:mcp\)\.update_column\(:allow_backstage, true\)/, content)
      assert_no_match(/backstage_emails/, content)
      assert RubyVM::InstructionSequence.compile(content)
    end
    assert_match(/update!\(allow_backstage: true\)/, output)
    assert_no_match(/backstage:\n\s+emails:/, output)
  end

  private

  def write_host_app
    mkdir_p("config")
    File.write(File.join(destination_root, "config/routes.rb"), "Rails.application.routes.draw do\nend\n")
    File.write(File.join(destination_root, "Gemfile"), "source \"https://rubygems.org\"\n")
  end

  def write_clave(user: USER_MODEL)
    mkdir_p("app/models")
    mkdir_p("app/controllers/concerns")
    mkdir_p("test/test_helpers")
    File.write(File.join(destination_root, "app/models/user.rb"), user)
    File.write(File.join(destination_root, "app/models/email_verification.rb"), "class EmailVerification < ApplicationRecord\nend\n")
    File.write(File.join(destination_root, "app/controllers/concerns/authentication.rb"), "module Authentication\nend\n")
    File.write(File.join(destination_root, "test/test_helpers/session_test_helper.rb"), "module SessionTestHelper\nend\n")
  end

  def run_sibling(generator)
    capture(:stdout) { generator.start(%w[--prefix /admin], destination_root: destination_root) }
  end

  def snapshot
    Dir.glob("**/*", base: destination_root).sort
      .reject { |path| File.directory?(File.join(destination_root, path)) }
      .to_h { |path| [path, File.read(File.join(destination_root, path))] }
  end

  def mkdir_p(path)
    FileUtils.mkdir_p(File.join(destination_root, path))
  end
end
