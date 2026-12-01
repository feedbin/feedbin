require "test_helper"

class DeletedUserTest < ActiveSupport::TestCase
  setup do
    @deleted_user = DeletedUser.create(email: "example@example.com", customer_id: "cus_123", original_user_id: 123)
  end

  test "should search" do
    assert_equal(1, DeletedUser.search("example").length)
  end

  test "should get stripe url" do
    assert_not_nil(@deleted_user.stripe_url)
  end

  test "should get deleted?" do
    assert @deleted_user.deleted?
  end

  test "an account closed before its id was kept isn't shown what Apple said of subscriptions nobody holds" do
    long_gone = DeletedUser.create!(email: "long-gone@example.com")
    AppStoreNotification.create!(original_transaction_id: "1000", notification_id: SecureRandom.uuid, notification_type: "DID_RENEW", version: "2.0", data: {})

    assert_empty long_gone.app_store_notifications
  end
end
