require "test_helper"

class ApiV3PaymentsTest < ActionDispatch::IntegrationTest
  setup do
    host! "api.example.com"
    Sidekiq::Worker.clear_all
    @user = users(:ann)
    @user.update_columns(customer_id: "cus_payments")
    @token = token_for(@user)
  end

  test "the account's payments are listed newest first, each with its receipt on the website" do
    card = BillingEvent.create!(info: {"type" => "charge.succeeded", "id" => "evt_payments", "data" => {"object" => {
      "object" => "charge", "customer" => "cus_payments", "amount" => 700, "currency" => "usd", "created" => 2.months.ago.to_i
    }}})
    renewal = AppStoreNotification.create!(user: @user, original_transaction_id: "4000", notification_id: SecureRandom.uuid,
      notification_type: "DID_RENEW", version: "2.0", processed_at: Time.now,
      data: {"data" => {"signedTransactionInfo" => {"productId" => "yearly_pro_v1", "price" => 59990, "currency" => "USD", "purchaseDate" => 1.day.ago.to_i * 1000}}})

    get "/v3/account/payments", headers: auth

    assert_response :success
    body = JSON.parse(response.body)
    assert_equal "list", body["object"]
    assert_equal ["app_store_#{renewal.id}", "card_#{card.id}"], body["data"].map { it["id"] }
    apple, web = body["data"]
    assert_equal({"object" => "payment", "id" => "app_store_#{renewal.id}", "source" => "apple", "paid_at" => renewal.purchase_date.utc.iso8601,
      "price" => {"amount" => "59.99", "currency" => "USD"}, "period" => "yearly",
      "receipt_url" => "https://example.com/app_store_notifications/#{renewal.id}"}, apple)
    assert_equal "web", web["source"]
    assert_equal({"amount" => "7.00", "currency" => "USD"}, web["price"])
    assert_nil web["period"]
    assert_equal "https://example.com/billing_events/#{card.id}", web["receipt_url"]
  end

  test "a payment from before Apple sent prices, for a product with no price kept here, is listed without one" do
    AppStoreNotification.create!(user: @user, original_transaction_id: "4100", notification_id: SecureRandom.uuid,
      notification_type: "DID_RENEW", version: "2.0", processed_at: Time.now,
      data: {"data" => {"signedTransactionInfo" => {"productId" => "yearly_podcast_v1", "purchaseDate" => 1.day.ago.to_i * 1000}}})

    get "/v3/account/payments", headers: auth

    assert_response :success
    payment = JSON.parse(response.body)["data"].sole
    assert_nil payment["price"]
    assert_equal "yearly", payment["period"]
  end

  test "a lapsed account can still see what it paid" do
    @user.update_columns(suspended: true)
    get "/v3/account/payments", headers: auth
    assert_response :success
    assert_equal [], JSON.parse(response.body)["data"]
  end

  test "it needs the account scope" do
    token = @user.oauth_applications.create!(name: "Other", redirect_uri: "").access_tokens.create!(resource_owner_id: @user.id, scopes: "read")
    get "/v3/account/payments", headers: {"Authorization" => "Bearer #{token.plaintext_token}"}
    assert_response :forbidden
  end

  private

  def token_for(user)
    user.setting_on!(:api_v3)
    user.oauth_applications.create!(name: "Reader", redirect_uri: "").access_tokens.create!(resource_owner_id: user.id, scopes: "read write account")
  end

  def auth
    {"Authorization" => "Bearer #{@token.plaintext_token}"}
  end
end
