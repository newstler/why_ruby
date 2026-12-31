require "test_helper"

class MadminMailTest < ActionDispatch::IntegrationTest
  setup { get admins_verify_magic_link_path(token: admins(:one).generate_magic_link_token) }

  # A browser email field refuses "Name <address>", which is how a sender gets a name.
  test "the sender can be given a name" do
    from = '"RubyCommunity.org" <news@rubycommunity.org>'

    get "/madmin/mail/edit"
    assert_select "input[type=text][name=?]", "setting[mail_from]"

    patch "/madmin/mail", params: { setting: { mail_from: from } }
    assert_equal from, Setting.instance.mail_from
  end
end
