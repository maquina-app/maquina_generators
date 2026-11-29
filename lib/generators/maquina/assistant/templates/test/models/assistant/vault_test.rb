require "test_helper"

class Assistant::VaultTest < ActiveSupport::TestCase
  setup do
    @user = users(:backstage_member)
    @vault = Assistant::Vault.for(@user)
  end

  test "swaps the account's names, accents and case aside, and fills them back in" do
    name = users(:backstage_operator).name
    scrubbed = @vault.scrub("Why can't #{name.upcase} see the invoice?")

    assert_no_match(/#{name}/i, scrubbed)
    assert_match(/\[\[usuario_\d+\]\]/, scrubbed)
    assert_equal "Why can't #{name} see the invoice?", @vault.fill(scrubbed)
  end

  test "swaps identifiers it recognizes by shape" do
    scrubbed = @vault.scrub("RFC XAXX010101000, CLABE 002180700000000019, mail ana@example.com, container MSKU 123456-7")

    assert_equal "RFC [[rfc_1]], CLABE [[clabe_1]], mail [[correo_1]], container [[contenedor_1]]", scrubbed
  end

  test "issues one placeholder per value and leaves placeholders alone" do
    first = @vault.token_for("cliente", "Acme")

    assert_equal first, @vault.token_for("cliente", "ACME")
    assert_equal "#{first} again", @vault.scrub("#{first} again")
    assert @vault.issued?(first)
    assert_not @vault.issued?("[[cliente_9]]")
  end
end
