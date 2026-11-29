require "test_helper"
require "open3"
require "tmpdir"
require "generators/maquina/oauth/oauth_generator"
require "generators/maquina/passkeys/passkeys_generator"
require "generators/maquina/csp_reports/csp_reports_generator"

# config/initializers/rack_attack.rb is one file that several generators add
# to, and the host app lints it with Standard. The repo's own standardrb never
# sees these snippets: they are strings in the generators. So the initializer
# is assembled the way an app ends up with it and Standard runs over it.
class Maquina::Generators::RackAttackSnippetsLintTest < Minitest::Test
  ROOT = File.expand_path("../../..", __dir__)
  TEMPLATE = File.join(ROOT, "lib/generators/maquina/rack_attack/templates/config/initializers/rack_attack.rb.tt")

  def test_the_assembled_initializer_passes_standard
    Dir.mktmpdir do |dir|
      path = File.join(dir, "rack_attack.rb")
      File.write(path, initializer)

      # --stdin would skip the repo's .standard.yml ignores; a file outside test/tmp is linted.
      output, status = Open3.capture2e("bundle", "exec", "standardrb", "--no-fix", path, chdir: ROOT)

      assert status.success?, "Standard flagged the generated Rack::Attack initializer:\n#{output}"
    end
  end

  private

  def initializer
    options = {login_path: "/session"}
    template = ERB.new(File.read(TEMPLATE), trim_mode: "-").result(binding)

    template +
      snippet(Maquina::Generators::OauthGenerator, :token_throttle) +
      snippet(Maquina::Generators::PasskeysGenerator, :passkey_throttle) +
      snippet(Maquina::Generators::CspReportsGenerator, :csp_throttle, path: "/csp-reports")
  end

  def snippet(generator, method, **options)
    generator.new([], options).send(method)
  end
end
