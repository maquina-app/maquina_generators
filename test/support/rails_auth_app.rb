# The files Rails' authentication generator plus maquina:registration leave in
# an app, for the generators that build on the sign-in (AuthFlavor): a password
# User with an Account and a role enum, a Session model and the Authentication
# concern, and no Clave EmailVerification.
module RailsAuthApp
  REGISTRATION_USER = File.expand_path("../../lib/generators/maquina/registration/templates/app/models/user.rb.tt", __dir__)

  # The registration User without its role enum, the shape of an app that
  # models roles some other way.
  USER_WITHOUT_ROLE = File.read(REGISTRATION_USER).sub(/\n  enum :role.*\n/, "\n")

  SESSION_TEST_HELPER = <<~RUBY
    module SessionTestHelper
      def sign_in_as(user)
        Current.session = user.sessions.create!
      end
    end
  RUBY

  def write_rails_auth(role_enum: true)
    FileUtils.rm_f(File.join(destination_root, "app/models/email_verification.rb"))
    write_app_file "app/models/user.rb", role_enum ? File.read(REGISTRATION_USER) : USER_WITHOUT_ROLE
    write_app_file "app/models/session.rb", "class Session < ApplicationRecord\n  belongs_to :user\nend\n"
    write_app_file "app/models/account.rb", "class Account < ApplicationRecord\n  has_many :users, dependent: :destroy\nend\n"
    write_app_file "app/controllers/concerns/authentication.rb", "module Authentication\nend\n"
    write_app_file "test/test_helpers/session_test_helper.rb", SESSION_TEST_HELPER
  end

  # Every generated file under the destination, as {path => content}.
  def app_files
    Dir.glob("**/*", base: destination_root).sort
      .reject { |path| File.directory?(File.join(destination_root, path)) }
      .to_h { |path| [path, File.read(File.join(destination_root, path))] }
  end

  # Generated Ruby (and ERB) that calls Clave's blocking API.
  def clave_only_calls
    app_files.select { |path, content| path.end_with?(".rb", ".erb") && content.match?(/\bblocked\?|\bblock!|flash\.sessions|flash\.general/) }.keys
  end

  private

  def write_app_file(path, content)
    full_path = File.join(destination_root, path)
    FileUtils.mkdir_p(File.dirname(full_path))
    File.write(full_path, content)
  end
end
