module Maquina
  module Generators
    # Which sign-in the app has, for the generators that build on it (oauth,
    # passkeys, mcp and the backstage sign-in):
    #
    # - :clave, maquina:clave's email code. Its User can be blocked (blocked?,
    #   block!), and who opens the backstage is a list of emails in credentials.
    # - :rails, Rails' authentication generator (maquina:registration): a
    #   password, a Session record and Account-owned users with a role. It has
    #   no blocking, and who opens the backstage is an admin of an account with
    #   allow_backstage on.
    #
    # Every method is private: a public method on a generator is a Thor step.
    module AuthFlavor
      AUTHENTICATION_CONCERN = "app/controllers/concerns/authentication.rb"

      private

      def auth_flavor
        return @auth_flavor if defined?(@auth_flavor)

        @auth_flavor = if !auth_file?(AUTHENTICATION_CONCERN) then nil
        elsif auth_file?("app/models/email_verification.rb") then :clave
        elsif auth_file?("app/models/session.rb") && auth_file_include?("app/models/user.rb", "has_secure_password") then :rails
        end
      end

      def clave? = auth_flavor == :clave

      def rails_auth? = auth_flavor == :rails

      # The registration generator's `enum :role` (member/admin), which gives
      # User#admin? and the role column a fixture can set.
      def user_role_enum? = auth_file_include?("app/models/user.rb", /enum :role\b/)

      def require_authentication!(generator)
        return if auth_flavor

        raise Thor::Error, "maquina:#{generator} needs the app's sign-in. Run `rails g maquina:clave` " \
          "(email code) or `rails g maquina:registration` (password) first."
      end

      # A fixture user who can sign in: Clave's sign in by email code, Rails'
      # need a password digest, and a role when the User has the enum.
      def auth_fixture_attributes(role:)
        attributes = {}
        attributes["password_digest"] = %(<%= BCrypt::Password.create("password") %>) if rails_auth?
        attributes["role"] = role if clave? || user_role_enum?
        attributes
      end

      def auth_file?(path) = File.exist?(File.join(destination_root, path))

      def auth_file_include?(path, text)
        auth_file?(path) && File.read(File.join(destination_root, path)).match?(text)
      end
    end
  end
end
