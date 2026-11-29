require "test_helper"
require "digest"
require "active_support/core_ext/object/try"
require "active_support/error_reporter"
require "generators/maquina/error_context/error_context_generator"

class Maquina::Generators::ErrorContextGeneratorTest < Rails::Generators::TestCase
  tests Maquina::Generators::ErrorContextGenerator
  destination File.expand_path("../../tmp", __dir__)

  # The files as maquina_generators 0.10.0 wrote them.
  PREVIOUS = File.expand_path("../../fixtures/error_context/0.10.0", __dir__)
  TEMPLATE = File.expand_path("../../../lib/generators/maquina/solid_errors/templates/config/initializers/error_context.rb", __dir__)
  QUERY_FILES = %w[app/agents/errors_query.rb app/agents/failure_triage.rb app/agents/list_failures_tool.rb].freeze
  TOOL = "app/models/mcp/tools/solid_errors.rb"
  FILTERS_TEST = "test/models/mcp/tools/solid_errors_filters_test.rb"

  setup do
    prepare_destination
    write_file("config/initializers/solid_errors.rb", "SolidErrors.base_controller_class = \"BackstageController\"\n")
  end

  test "refuses to run without maquina:solid_errors" do
    FileUtils.rm_f(File.join(destination_root, "config/initializers/solid_errors.rb"))

    output = capture(:stderr) { run_generator }
    assert_match(/Run `rails g maquina:solid_errors/, output)
    assert_no_file "config/initializers/error_context.rb"
  end

  test "adds the initializer and nothing else to an app without MCP or agent files" do
    output = run_generator

    assert_file "config/initializers/error_context.rb", File.read(TEMPLATE)
    assert_equal ["config/initializers/error_context.rb", "config/initializers/solid_errors.rb"], files
    assert_match(/tags every reported error/, output)
  end

  test "the PREVIOUS_RENDERS digests are the 0.10.0 files" do
    digests = Maquina::Generators::ErrorContextFiles::PREVIOUS_RENDERS

    QUERY_FILES.each { |path| assert_includes digests.fetch(path), digest(File.read(File.join(PREVIOUS, path))), path }
    %w[solid_errors.rb solid_errors_write.rb].each do |name|
      assert_includes digests.fetch(TOOL), digest(File.read(File.join(PREVIOUS, "app/models/mcp/tools", name))), name
    end
  end

  test "upgrades the files 0.10.0 wrote and adds the filters test" do
    install_previous

    output = run_generator

    QUERY_FILES.each { |path| assert_file path, /user_id: nil, account_id: nil, since: nil/ }
    assert_file TOOL do |content|
      assert_match(/def self\.list_failures\(scope:, limit: 20, user_id: nil, account_id: nil, since: nil\)/, content)
      assert_no_match(/resolve_failure/, content)
    end
    assert_file FILTERS_TEST, /class Mcp::Tools::SolidErrorsFiltersTest/
    assert_no_match(/was edited/, output)
  end

  test "keeps the write variant of the tool file when it upgrades it" do
    install_previous(tool: "solid_errors_write.rb")

    run_generator

    assert_file TOOL do |content|
      assert_match(/user_id: nil, account_id: nil, since: nil/, content)
      assert_match(/WRITE_TOOLS = %w\[resolve_failure\]\.freeze/, content)
      assert_match(/def self\.resolve_failure\(scope:, fingerprint:\)/, content)
    end
  end

  test "keeps an edited file, names it, and gives no filters test to an edited tool file" do
    install_previous
    write_file(TOOL, File.read(File.join(PREVIOUS, "app/models/mcp/tools/solid_errors.rb")) + "# ours\n")
    write_file("app/agents/errors_query.rb", "# our query\n")

    output = run_generator

    assert_file TOOL, /# ours\n\z/
    assert_file "app/agents/errors_query.rb", "# our query\n"
    assert_file "app/agents/failure_triage.rb", /since: since/
    assert_no_file FILTERS_TEST
    assert_match(%r{app/models/mcp/tools/solid_errors\.rb was edited}, output)
    assert_match(%r{app/agents/errors_query\.rb was edited}, output)
  end

  test "never touches a customized tool test" do
    install_previous
    write_file("test/models/mcp/tools/solid_errors_test.rb", "# our tests\n")

    run_generator

    assert_file "test/models/mcp/tools/solid_errors_test.rb", "# our tests\n"
  end

  test "running twice changes nothing the second time" do
    install_previous
    run_generator
    first = snapshot

    output = run_generator

    assert_equal first, snapshot
    assert_no_match(/was edited/, output)
  end

  test "the middleware adds request and Current ids, and explicit context wins" do
    reported = report_through_middleware(current: current_double(user_id: 7, account_id: 3),
      context: {controller: controller_double(request_id: "req-1", method: "PATCH", path: "/orders/1"), job_id: "j-1", path: "/explicit"})

    assert_equal "req-1", reported[:request_id]
    assert_equal "PATCH", reported[:method]
    assert_equal "/explicit", reported[:path]
    assert_equal 7, reported[:user_id]
    assert_equal 3, reported[:account_id]
    assert_equal "j-1", reported[:job_id]
  end

  test "the middleware adds nothing for a job without a signed-in user" do
    reported = report_through_middleware(current: current_double(user_id: nil, account_id: nil), context: {job_id: "j-1"})

    assert_equal({job_id: "j-1"}, reported)
  end

  test "the middleware keeps the context when reading Current fails" do
    broken = Class.new { def self.user = raise("no session") }

    reported = report_through_middleware(current: broken, context: {job_id: "j-1"})

    assert_equal({job_id: "j-1"}, reported)
  end

  private

  def install_previous(tool: "solid_errors.rb")
    QUERY_FILES.each { |path| write_file(path, File.read(File.join(PREVIOUS, path))) }
    write_file(TOOL, File.read(File.join(PREVIOUS, "app/models/mcp/tools", tool)))
    write_file("app/models/mcp/tools.rb", "module Mcp\n  module Tools\n  end\nend\n")
  end

  # Runs the generated initializer against its own reporter, with `current`
  # standing in for the app's Current, and returns the context a subscriber
  # receives.
  def report_through_middleware(current:, context:)
    reporter = ActiveSupport::ErrorReporter.new
    received = nil
    reporter.subscribe(Class.new { define_method(:report) { |_error, context:, **| received = context } }.new)
    Object.const_set(:Current, current)
    logger = nil # Rails.logger, which the gem tests have no app for
    eval(File.read(TEMPLATE).sub("Rails.error.add_middleware", "reporter.add_middleware").sub("Rails.logger", "logger"), binding, TEMPLATE) # standard:disable Security/Eval

    reporter.report(RuntimeError.new("boom"), context: context)
    received.except(:controller)
  ensure
    Object.send(:remove_const, :Current) if Object.const_defined?(:Current, false)
  end

  def current_double(user_id:, account_id:)
    record = Struct.new(:id)
    Class.new do
      define_singleton_method(:user) { user_id && record.new(user_id) }
      define_singleton_method(:account) { account_id && record.new(account_id) }
    end
  end

  def controller_double(request_id:, method:, path:)
    request = Struct.new(:request_id, :request_method, :path).new(request_id, method, path)
    Struct.new(:request).new(request)
  end

  def digest(content) = Digest::SHA256.hexdigest(content)

  def write_file(path, content)
    full_path = File.join(destination_root, path)
    FileUtils.mkdir_p(File.dirname(full_path))
    File.write(full_path, content)
  end

  def files
    Dir.glob("**/*", base: destination_root).sort.reject { |path| File.directory?(File.join(destination_root, path)) }
  end

  def snapshot
    files.to_h { |path| [path, File.read(File.join(destination_root, path))] }
  end
end
