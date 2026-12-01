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

    # Without BUSINESS_ADDRESS, the seller is at Feedbin's own address.
    with_business_address(nil) do
      get "/v3/account/payments", headers: auth
    end

    assert_response :success
    body = JSON.parse(response.body)
    assert_equal "list", body["object"]
    assert_equal ["app_store_#{renewal.id}", "card_#{card.id}"], body["data"].map { it["id"] }
    apple, web = body["data"]
    assert_equal({"object" => "payment", "id" => "app_store_#{renewal.id}", "source" => "apple", "paid_at" => renewal.purchase_date.utc.iso8601,
      "price" => {"amount" => "59.99", "currency" => "USD"}, "period" => "yearly",
      "receipt_url" => "https://example.com/app_store_notifications/#{renewal.id}",
      "receipt" => {"number" => renewal.notification_id, "description" => "Yearly",
                    "seller" => {"name" => "Feedbin, Inc.", "address" => "548 Market Street\nSan Francisco, CA 94104"}}}, apple)
    assert_equal "web", web["source"]
    assert_equal({"amount" => "7.00", "currency" => "USD"}, web["price"])
    assert_nil web["period"]
    assert_equal "https://example.com/billing_events/#{card.id}", web["receipt_url"]
  end

  test "a card payment's receipt describes its invoice's items, as the website's receipt does" do
    charge = BillingEvent.create!(info: {"type" => "charge.succeeded", "id" => "evt_charge", "data" => {"object" => {
      "object" => "charge", "id" => "ch_1", "invoice" => "in_1", "customer" => "cus_payments", "amount" => 3000, "currency" => "usd", "created" => 1.day.ago.to_i
    }}})
    BillingEvent.create!(info: {"type" => "invoice.payment_succeeded", "id" => "evt_invoice", "data" => {"object" => {
      "object" => "invoice", "id" => "in_1", "customer" => "cus_payments", "lines" => {"data" => [
        {"description" => "Unused time on Monthly", "plan" => nil},
        {"description" => "1 × Yearly", "plan" => {"id" => "basic-yearly-3"}}
      ]}
    }}})
    other = BillingEvent.create!(info: {"type" => "charge.succeeded", "id" => "evt_other", "data" => {"object" => {
      "object" => "charge", "id" => "ch_2", "customer" => "cus_payments", "amount" => 500, "currency" => "usd", "created" => 2.days.ago.to_i,
      "calculated_statement_descriptor" => "FEEDBIN", "description" => "Subscription update"
    }}})

    with_business_address("Feedbin, Inc. Elsewhere\n1 Main Street") do
      get "/v3/account/payments", headers: auth
    end

    assert_response :success
    invoiced, plain = JSON.parse(response.body)["data"]
    assert_equal "card_#{charge.id}", invoiced["id"]
    assert_equal({"number" => "in_1", "description" => "Unused time on Monthly\nSubscription to basic-yearly-3",
      "seller" => {"name" => "Feedbin, Inc.", "address" => "Feedbin, Inc. Elsewhere\n1 Main Street"}}, invoiced["receipt"])
    assert_equal "card_#{other.id}", plain["id"]
    assert_equal({"number" => "ch_2", "description" => "FEEDBIN Subscription update"}, plain["receipt"].except("seller"))
  end

  test "an old in-app purchase's receipt names its product" do
    # Inserted, since creating one extends the account's plan.
    InAppPurchase.insert!({user_id: @user.id, transaction_id: "1000000001", purchase_date: 1.year.ago,
      receipt: {"product_id" => "com.feedbin.feedbin.one_year"}})

    get "/v3/account/payments", headers: auth

    receipt = JSON.parse(response.body)["data"].sole["receipt"]
    assert_equal "1000000001", receipt["number"]
    assert_equal "One Year", receipt["description"]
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

  def with_business_address(address)
    previous = ENV["BUSINESS_ADDRESS"]
    ENV["BUSINESS_ADDRESS"] = address
    yield
  ensure
    ENV["BUSINESS_ADDRESS"] = previous
  end

  def token_for(user)
    user.setting_on!(:api_v3)
    user.oauth_applications.create!(name: "Reader", redirect_uri: "").access_tokens.create!(resource_owner_id: user.id, scopes: "read write account")
  end

  def auth
    {"Authorization" => "Bearer #{@token.plaintext_token}"}
  end
end
