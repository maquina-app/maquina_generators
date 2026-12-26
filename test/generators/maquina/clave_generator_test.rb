require "test_helper"
require "generators/maquina/clave/clave_generator"

class Maquina::Generators::ClaveGeneratorTest < Rails::Generators::TestCase
  tests Maquina::Generators::ClaveGenerator
  destination File.expand_path("../../tmp", __dir__)

  setup do
    prepare_destination

    # Create a minimal Rails app structure
    mkdir_p("app/controllers")
    File.write(
      File.join(destination_root, "app/controllers/application_controller.rb"),
      "class ApplicationController < ActionController::Base\nend\n"
    )

    mkdir_p("config")
    File.write(
      File.join(destination_root, "config/routes.rb"),
      "Rails.application.routes.draw do\nend\n"
    )

    File.write(
      File.join(destination_root, "Gemfile"),
      "source \"https://rubygems.org\"\n# gem \"bcrypt\"\n"
    )
  end

  test "generates model files" do
    run_generator

    assert_file "app/models/account.rb", /class Account < ApplicationRecord/
    assert_file "app/models/account.rb", /has_many :users/
    assert_file "app/models/current.rb", /class Current < ActiveSupport::CurrentAttributes/
    assert_file "app/models/current.rb", /delegate :account, to: :user/
    assert_file "app/models/session.rb", /class Session < ApplicationRecord/
    assert_file "app/models/email_verification.rb", /class EmailVerification < ApplicationRecord/
    assert_file "app/models/user.rb", /class User < ApplicationRecord/
    assert_file "app/models/user.rb", /belongs_to :account/
    assert_file "app/models/user.rb", /enum :role/
  end

  test "generates controller files" do
    run_generator

    assert_file "app/controllers/concerns/authentication.rb", /module Authentication/
    assert_file "app/controllers/sessions_controller.rb", /class SessionsController/
    assert_file "app/controllers/session/verifications_controller.rb"
    assert_file "app/controllers/session/verification_resends_controller.rb"
    assert_file "app/controllers/registrations_controller.rb"
    assert_file "app/controllers/registration/verifications_controller.rb"
    assert_file "app/controllers/registration/verification_resends_controller.rb"
  end

  test "generates mailer" do
    run_generator

    assert_file "app/mailers/verification_mailer.rb", /class VerificationMailer/
  end

  test "generates helper" do
    run_generator

    assert_file "app/helpers/authentication_helper.rb", /module AuthenticationHelper/
    assert_file "app/helpers/authentication_helper.rb", /def mask_email/
  end

  test "generates job" do
    run_generator

    assert_file "app/jobs/authentication_cleanup_job.rb", /class AuthenticationCleanupJob/
  end

  test "generates views" do
    run_generator

    assert_file "app/views/sessions/new.html.erb"
    assert_file "app/views/session/verifications/new.html.erb"
    assert_file "app/views/registrations/new.html.erb"
    assert_file "app/views/registration/verifications/new.html.erb"
    assert_file "app/views/verification_mailer/verification_code.html.erb"
    assert_file "app/views/verification_mailer/verification_code.text.erb"
  end

  test "generates locale files" do
    run_generator

    assert_file "config/locales/clave.en.yml", /sessions/
    assert_file "config/locales/clave.es.yml", /sessions/
  end

  test "generates test helper" do
    run_generator

    assert_file "test/test_helpers/session_test_helper.rb", /module SessionTestHelper/
  end

  test "injects authentication into application controller" do
    run_generator

    assert_file "app/controllers/application_controller.rb", /include Authentication/
  end

  test "adds routes" do
    run_generator

    assert_file "config/routes.rb", /resource :session/
    assert_file "config/routes.rb", /resource :registration/
  end

  test "generates migrations" do
    run_generator

    assert_migration "db/migrate/create_accounts.rb"
    assert_migration "db/migrate/create_users.rb" do |migration|
      assert_match(/t\.references :account, null: false, foreign_key: true/, migration)
      assert_match(/t\.string :role, null: false, default: "member"/, migration)
    end
    assert_migration "db/migrate/create_sessions.rb"
    assert_migration "db/migrate/create_email_verifications.rb"
  end

  test "skips views with --skip-views" do
    run_generator %w[--skip-views]

    assert_no_file "app/views/sessions/new.html.erb"
    assert_no_file "app/views/registrations/new.html.erb"
    # Models should still be generated
    assert_file "app/models/user.rb"
  end

  test "sign-in page links to sign-up" do
    run_generator

    assert_file "app/views/sessions/new.html.erb",
      /<% end %>\n\n      <p class="mt-6 text-center text-sm text-muted-foreground">\n        <%= t\("\.no_account"\) %>\n        <%= link_to t\("\.sign_up"\), new_registration_path/
  end

  test "skips registration with --skip-registration" do
    run_generator %w[--skip-registration]

    assert_no_file "app/controllers/registrations_controller.rb"
    assert_no_file "app/controllers/registration/verifications_controller.rb"
    assert_no_file "app/controllers/registration/verification_resends_controller.rb"
    assert_no_file "app/views/registrations/new.html.erb"
    assert_no_file "app/views/registration/verifications/new.html.erb"

    # Session should still be generated, without a link to the missing sign-up
    assert_file "app/controllers/sessions_controller.rb"
    assert_file "app/views/sessions/new.html.erb" do |content|
      assert_no_match(/registration_path/, content)
      assert_no_match(/t\("\.sign_up"\)/, content)
      assert_match(/<% end %>\n    <\/div>\n  <\/div>\n<\/div>\n\z/, content)
    end

    # Routes should not include registration
    assert_file "config/routes.rb" do |routes|
      assert_match(/resource :session/, routes)
      assert_no_match(/resource :registration/, routes)
    end
  end

  test "authentication concern uses root_url" do
    run_generator

    assert_file "app/controllers/concerns/authentication.rb", /root_url/
    assert_file "app/controllers/concerns/authentication.rb" do |content|
      assert_no_match(/dashboard_url/, content)
    end
  end

  test "user model does not include resto-specific code" do
    run_generator

    assert_file "app/models/user.rb" do |content|
      assert_no_match(/currency/, content)
      assert_no_match(/timezone/, content)
      assert_no_match(/settings/, content)
      assert_no_match(/display_name/, content)
      assert_no_match(/income_sources/, content)
      assert_no_match(/transactions/, content)
    end
  end

  test "views use design system CSS variables" do
    run_generator

    assert_file "app/views/sessions/new.html.erb" do |content|
      assert_match(/bg-primary/, content)
      assert_no_match(/resto/, content)
    end
  end

  test "the sign-in code is encrypted at rest and compared in constant time" do
    run_generator

    assert_file "app/models/email_verification.rb" do |content|
      assert_match(/encrypts :code/, content)
      assert_match(/def code_matches\?\(candidate\)/, content)
      assert_match(/ActiveSupport::SecurityUtils\.secure_compare/, content)
    end
    %w[session registration].each do |flow|
      assert_file "app/controllers/#{flow}/verifications_controller.rb" do |content|
        assert_match(/unless @verification\.code_matches\?\(params\[:code\]\)/, content)
        assert_no_match(/@verification\.code !=/, content)
      end
    end
  end

  test "a code dies after five wrong guesses in both verification flows" do
    run_generator

    assert_file "app/models/email_verification.rb" do |content|
      assert_match(/MAX_ATTEMPTS = 5/, content)
      assert_match(/def locked\?\n    attempts >= MAX_ATTEMPTS/, content)
    end
    {"session" => "sessions", "registration" => "registrations"}.each do |flow, scope|
      assert_file "app/controllers/#{flow}/verifications_controller.rb" do |content|
        assert_match(/if @verification\.locked\?\n      @verification\.update!\(expires_at: Time\.current\)/, content)
        locked = (flow == "session") ? "invalid_code" : "code_locked"
        assert_match(/t\("flash\.#{scope}\.#{locked}"\)/, content)
        assert content.index("@verification.locked?") < content.index("code_matches?"),
          "the lock is checked before the guess, so a correct sixth guess is refused too"
      end
    end
    %w[en es].each do |locale|
      assert_file "config/locales/clave.#{locale}.yml" do |content|
        assert_equal 1, content.scan(/^      code_locked: /).size
      end
    end
  end

  test "signing in never says whether an address has an account" do
    run_generator

    %w[sessions session/verifications session/verification_resends].each do |name|
      assert_file "app/controllers/#{name}_controller.rb" do |content|
        assert_no_match(/code_already_sent|code_expired|code_locked|cooldown"|minutes_until_resend/, content)
      end
    end
    assert_file "app/controllers/session/verification_resends_controller.rb" do |content|
      assert_equal 2, content.scan(/^ +redirect_to_verification$/).size, "held back and sent must answer alike"
    end
    %w[en es].each do |locale|
      flashes = YAML.load_file(File.join(destination_root, "config/locales/clave.#{locale}.yml")).dig(locale, "flash", "sessions")
      assert_equal %w[code_requested code_sent create destroy invalid_code], flashes.keys.sort
    end
  end

  test "writes Active Record encryption keys into the credentials when they are missing" do
    credentials = create_credentials("secret_key_base: abc\n")

    output = run_generator

    content = credentials.read
    assert_match(/\Asecret_key_base: abc\n\nactive_record_encryption:\n  primary_key: \w{32}\n  deterministic_key: \w{32}\n  key_derivation_salt: \w{32}\n\z/, content)
    assert_match(/Added Active Record encryption keys/, output)
  end

  test "leaves existing encryption keys alone" do
    existing = "active_record_encryption:\n  primary_key: keep\n"
    credentials = create_credentials(existing)

    run_generator

    assert_equal existing, credentials.read
  end

  test "without a master key it explains how to add the encryption keys" do
    output = run_generator

    assert_no_file "config/credentials.yml.enc"
    assert_match(/bin\/rails db:encryption:init/, output)
  end

  private

  def mkdir_p(path)
    FileUtils.mkdir_p(File.join(destination_root, path))
  end

  def create_credentials(content)
    key = ActiveSupport::EncryptedConfiguration.generate_key
    File.write(File.join(destination_root, "config/master.key"), key)
    ActiveSupport::EncryptedConfiguration.new(
      config_path: File.join(destination_root, "config/credentials.yml.enc"),
      key_path: File.join(destination_root, "config/master.key"),
      env_key: "RAILS_MASTER_KEY_UNUSED", raise_if_missing_key: true
    ).tap { |credentials| credentials.write(content) }
  end
end
