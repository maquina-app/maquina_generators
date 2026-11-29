require "test_helper"
require "support/rails_auth_app"
require "action_view"
require "generators/maquina/problem_reports/problem_reports_generator"
require "generators/maquina/mcp/mcp_generator"

class Maquina::Generators::ProblemReportsGeneratorTest < Rails::Generators::TestCase
  include RailsAuthApp

  tests Maquina::Generators::ProblemReportsGenerator
  destination File.expand_path("../../tmp", __dir__)

  TEMPLATES = File.expand_path("../../../lib/generators/maquina", __dir__)
  BACKSTAGE_CONTROLLER = File.read(File.join(TEMPLATES, "security/templates/app/controllers/backstage_controller.rb.tt"))
  NAVIGATION = ERB.new(File.read(File.join(TEMPLATES, "security/templates/app/views/layouts/_admin_navigation.html.erb.tt")))
    .result_with_hash(options: {prefix: "/admin"})

  CLAVE_USER = <<~RUBY
    class User < ApplicationRecord
      belongs_to :account
      has_many :sessions, dependent: :destroy

      def blocked?
        blocked_at.present?
      end
    end
  RUBY

  setup do
    prepare_destination
    write_host_app
  end

  test "refuses without the app's sign-in" do
    FileUtils.rm_rf(File.join(destination_root, "app/models"))
    FileUtils.rm_rf(File.join(destination_root, "app/controllers/concerns"))

    error = capture(:stderr) { run_generator %w[--prefix /admin] }

    assert_match(/needs the app's sign-in/, error)
    assert_no_file "app/models/problem_report.rb"
  end

  test "refuses without a backstage" do
    FileUtils.rm(File.join(destination_root, "app/controllers/backstage_controller.rb"))

    error = capture(:stderr) { run_generator %w[--prefix /admin] }

    assert_match(/maquina:security --prefix \/admin/, error)
    assert_no_file "app/models/problem_report.rb"
  end

  test "refuses a backstage controller it cannot put behind the sign-in" do
    write "app/controllers/backstage_controller.rb", "BackstageController = Class.new(ActionController::Base)\n"

    error = capture(:stderr) { run_generator %w[--prefix /admin] }

    assert_match(/reports page would be open/, error)
    assert_no_file "app/models/problem_report.rb"
  end

  test "with Rails' sign-in, reports belong to a user and an account" do
    run_generator %w[--prefix /admin]

    assert_file "app/models/problem_report.rb" do |content|
      assert_match(/belongs_to :user\n/, content)
      assert_match(/belongs_to :account, default: -> \{ user&\.account \}/, content)
    end
    assert_migration "db/migrate/create_problem_reports.rb" do |content|
      assert_match(/t\.references :account, null: false, foreign_key: true/, content)
      assert_match(/t\.json :error_fingerprints, null: false, default: \[\]/, content)
    end
    assert_file "app/models/user.rb", /class User < ApplicationRecord\n  has_many :problem_reports, dependent: :destroy\n/
    assert_file "app/controllers/backstage_controller.rb", /before_action :require_backstage_access/
    assert_file "app/controllers/backstage/problem_reports_controller.rb", /layout "backstage\/security"/
    assert_file "app/views/backstage/problem_reports/show.html.erb", %r{"/admin/errors/#\{error\.id\}"}
    assert_file "config/locales/problem_reports.en.yml"
    assert_file "config/locales/problem_reports.es.yml"
    assert_file "test/controllers/problem_reports_controller_test.rb"
    assert_file "test/integration/backstage_problem_reports_test.rb" do |content|
      assert_no_match(/backstage_emails/, content)
    end
    assert_empty clave_only_calls
  end

  test "draws the report page and the backstage routes" do
    run_generator %w[--prefix /admin --path /report]

    assert_file "config/routes.rb" do |content|
      assert_match(/  resource :problem_report, only: %i\[new create\], path: "report"\n/, content)
      assert_match(<<~RUBY.indent(2), content)
        scope "/admin", module: :backstage, as: :backstage do
          resources :problem_reports, only: %i[index show], path: "reports" do
            resource :resolution, only: %i[create destroy], module: :problem_reports
          end
        end
      RUBY
    end
  end

  test "adds the Reports tab after Security" do
    run_generator %w[--prefix /admin]

    assert_file "app/views/layouts/_admin_navigation.html.erb" do |content|
      assert_operator content.index("<span>Security</span>"), :<, content.index("<span>Reports</span>")
      assert_match(%r{link_to "/admin/reports"}, content)
    end
  end

  test "a navigation it does not recognize gets the tab in the post-install message" do
    write "app/views/layouts/_admin_navigation.html.erb", "<nav>custom</nav>\n"

    output = run_generator %w[--prefix /admin]

    assert_file "app/views/layouts/_admin_navigation.html.erb", "<nav>custom</nav>\n"
    assert_match(/Add a Reports tab/, output)
  end

  test "without an Account, a report belongs to its user only" do
    FileUtils.rm(File.join(destination_root, "app/models/account.rb"))

    run_generator %w[--prefix /admin]

    assert_file "app/models/problem_report.rb" do |content|
      assert_no_match(/account/, content)
    end
    assert_migration "db/migrate/create_problem_reports.rb" do |content|
      assert_no_match(/account/, content)
    end
    assert_file "app/views/backstage/problem_reports/show.html.erb" do |content|
      assert_no_match(/account/, content)
    end
  end

  test "without the Security layout the pages use the overview's" do
    FileUtils.rm(File.join(destination_root, "app/views/layouts/backstage/security.html.erb"))

    run_generator %w[--prefix /admin]

    assert_file "app/controllers/backstage/problem_reports_controller.rb", /layout "admin"/
  end

  test "with Clave, the backstage test sets the backstage list" do
    write_clave

    run_generator %w[--prefix /admin]

    assert_file "app/models/user.rb", /has_many :problem_reports, dependent: :destroy/
    assert_file "test/integration/backstage_problem_reports_test.rb" do |content|
      assert_match(/Rails\.configuration\.x\.backstage_emails = \[users\(:backstage_operator\)\.email_address\]/, content)
    end
  end

  test "a second run changes nothing" do
    run_generator %w[--prefix /admin]
    first = snapshot
    run_generator %w[--prefix /admin]

    assert_equal first, snapshot
  end

  test "the generated Ruby and ERB compile" do
    run_generator %w[--prefix /admin --mcp-write]
    write_mcp_registry
    run_generator %w[--prefix /admin --mcp-write]

    snapshot.each do |path, content|
      if path.end_with?(".rb")
        RubyVM::InstructionSequence.compile(content, path)
      elsif path.end_with?(".erb")
        # Wrapped in a method, as Action View compiles a template: a layout yields.
        RubyVM::InstructionSequence.compile("def render_template\n#{ActionView::Template::Handlers::ERB::Erubi.new(content).src}\nend", path)
      end
    end
    assert_file "app/models/mcp/tools/problem_reports.rb"
  end

  test "running before or after maquina:mcp ends in the same files" do
    sibling_first = in_fresh_app do
      run_generator %w[--prefix /admin]
      run_mcp_generator
    end
    mcp_first = in_fresh_app do
      run_mcp_generator
      run_generator %w[--prefix /admin]
    end

    assert sibling_first.key?("app/models/mcp/tools/problem_reports.rb")
    assert sibling_first.key?("test/models/mcp/tools/problem_reports_test.rb")
    assert_equal sibling_first.delete("config/routes.rb").to_s.lines.sort, mcp_first.delete("config/routes.rb").to_s.lines.sort
    assert_equal sibling_first, mcp_first
  end

  test "--mcp-write adds resolve_problem_report" do
    write_mcp_registry

    run_generator %w[--prefix /admin --mcp-write]

    assert_file "app/models/mcp/tools/problem_reports.rb" do |content|
      assert_match(/WRITE_TOOLS = %w\[resolve_problem_report\]/, content)
      assert_match(/def self\.resolve_problem_report\(scope:, id:\)/, content)
    end
    assert_file "test/models/mcp/tools/problem_reports_test.rb", /resolves a report with a write token/
  end

  test "without --mcp-write the tools are read-only" do
    write_mcp_registry

    run_generator %w[--prefix /admin]

    assert_file "app/models/mcp/tools/problem_reports.rb" do |content|
      assert_match(/WRITE_TOOLS = %w\[\]/, content)
      assert_no_match(/resolve_problem_report/, content)
    end
  end

  test "maquina:mcp leaves out the report tools until the model exists" do
    in_fresh_app { run_mcp_generator }

    assert_no_file "app/models/mcp/tools/problem_reports.rb"
  end

  private

  def write_host_app
    write "config/routes.rb", "Rails.application.routes.draw do\nend\n"
    write "Gemfile", "source \"https://rubygems.org\"\n"
    write "app/controllers/backstage_controller.rb", BACKSTAGE_CONTROLLER
    write "app/views/layouts/_admin_navigation.html.erb", NAVIGATION
    write "app/views/layouts/backstage/security.html.erb", "<%= yield %>\n"
    write_rails_auth
  end

  def write_clave
    write "app/models/user.rb", CLAVE_USER
    write "app/models/email_verification.rb", "class EmailVerification < ApplicationRecord\nend\n"
    FileUtils.rm_f(File.join(destination_root, "app/models/session.rb"))
  end

  # app/models/mcp/tools.rb is what tells a sibling generator maquina:mcp ran.
  def write_mcp_registry
    write "app/models/mcp/tools.rb", "module Mcp\n  module Tools\n  end\nend\n"
  end

  # The files an app ends with after the block, from a fresh copy of the host
  # app that maquina:oauth has run on. Migration timestamps are normalized.
  def in_fresh_app
    prepare_destination
    write_host_app
    write "app/models/access_token.rb", "class AccessToken < ApplicationRecord\nend\n"
    yield
    snapshot.to_h do |path, content|
      [path.gsub(/\d{14}/, "TIMESTAMP"), content.gsub(/\d{4}_\d{2}_\d{2}_\d{6}/, "VERSION")]
    end
  end

  def run_mcp_generator
    capture(:stdout) { Maquina::Generators::McpGenerator.start(["--quiet"], destination_root: destination_root) }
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
