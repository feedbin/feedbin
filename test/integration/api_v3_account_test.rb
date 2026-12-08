require "test_helper"

class ApiV3AccountTest < ActionDispatch::IntegrationTest
  setup do
    host! "api.example.com"
    @user = users(:new)
    @user.setting_on!(:api_v3)
    application = @user.oauth_applications.create!(name: "Reader", redirect_uri: "")
    @token = application.access_tokens.create!(resource_owner_id: @user.id, scopes: "read write account")
  end

  test "shows the account with plan, settings, newsletter address and page token" do
    @user.update!(settings: @user.settings.merge("hide_airshow" => "1", "podcast_sort_order" => "newest_first", "podcast_download_limit" => "25"))

    get "/v3/account", headers: bearer

    assert_response :success
    body = JSON.parse(response.body)
    assert_equal %w[object id email created_at plan newsletter_address starred_feed_url receipt_info settings], body.keys
    assert_equal ["account", @user.id, @user.email, @user.created_at.utc.iso8601], body.values_at("object", "id", "email", "created_at")
    assert_equal({"id" => "monthly", "name" => "Monthly", "status" => "active", "expires_at" => nil}, body["plan"].except("billing"))
    assert_equal "web", body["plan"]["billing"]["source"]
    assert_equal @user.newsletter_address, body["newsletter_address"]
    assert_equal({
      "podcast_sort" => "published_desc", "podcast_download_limit" => 25, "hide_queue" => true, "hide_recently_read" => false,
      "hide_updated" => false, "hide_recently_played" => false, "unread_sort" => "published_desc", "confirm_mark_all_read" => false,
      "show_unread_count" => false, "sticky_full_content" => false, "starred_feed" => false
    }, body["settings"])
    assert_nil body["starred_feed_url"]
    assert_nil body["receipt_info"]
  end

  test "a web subscriber's billing says when Stripe next charges: the end of the period last paid for" do
    StripeMock.start
    event = StripeMock.mock_webhook_event("invoice.payment_succeeded", {customer: @user.customer_id})
    BillingEvent.create!(info: event.as_json)
    line = event.as_json.dig("data", "object", "lines", "data").reverse.find { it["type"] == "subscription" }

    get "/v3/account", headers: bearer

    assert_response :success
    billing = JSON.parse(response.body)["plan"]["billing"]
    assert_equal "web", billing["source"]
    assert_equal Time.at(line["period"]["end"]).utc.iso8601, billing["current_period_ends_at"]
  ensure
    StripeMock.stop
  end

  test "reads and writes the receipt info the web's receipts print" do
    @user.update!(receipt_info: "")
    get "/v3/account", headers: bearer
    assert_nil JSON.parse(response.body)["receipt_info"]

    patch "/v3/account", params: {receipt_info: "Example GmbH\nVAT DE123456789"}.to_json, headers: json
    assert_response :success
    assert_equal "Example GmbH\nVAT DE123456789", JSON.parse(response.body)["receipt_info"]
    assert_equal "Example GmbH\nVAT DE123456789", @user.reload.receipt_info

    patch "/v3/account", params: {settings: {hide_updated: true}}.to_json, headers: json
    assert_equal "Example GmbH\nVAT DE123456789", @user.reload.receipt_info

    patch "/v3/account", params: {receipt_info: ""}.to_json, headers: json
    assert_nil JSON.parse(response.body)["receipt_info"]
    assert_nil @user.reload.receipt_info

    @user.update!(receipt_info: "Example GmbH")
    patch "/v3/account", params: {receipt_info: nil}.to_json, headers: json
    assert_nil JSON.parse(response.body)["receipt_info"]
    assert_nil @user.reload.receipt_info
  end

  test "refuses receipt info that isn't a string, and changes nothing with it" do
    @user.update!(receipt_info: "Example GmbH")
    patch "/v3/account", params: {receipt_info: 42, settings: {hide_updated: true}}.to_json, headers: json

    assert_response :unprocessable_content
    assert_equal "/receipt_info", JSON.parse(response.body)["errors"].first["pointer"]
    assert_equal "Example GmbH", @user.reload.receipt_info
    refute @user.setting_on?(:hide_updated)
  end

  test "reads the web's reading settings" do
    @user.update!(settings: @user.settings.merge(
      "entry_sort" => "ASC", "mark_as_read_confirmation" => "1", "show_unread_count" => "1", "sticky_view_inline" => "1"
    ))

    get "/v3/account", headers: bearer

    settings = JSON.parse(response.body)["settings"]
    assert_equal ["published_asc", true, true, true], settings.values_at("unread_sort", "confirm_mark_all_read", "show_unread_count", "sticky_full_content")
  end

  test "writes the reading settings where the web reads them" do
    patch "/v3/account", params: {settings: {unread_sort: "published_asc", confirm_mark_all_read: true, show_unread_count: true, sticky_full_content: true}}.to_json, headers: json

    assert_response :success
    @user.reload
    assert_equal "ASC", @user.entry_sort
    assert @user.setting_on?(:mark_as_read_confirmation)
    assert @user.setting_on?(:show_unread_count)
    assert @user.setting_on?(:sticky_view_inline)

    patch "/v3/account", params: {settings: {unread_sort: "published_desc", sticky_full_content: false}}.to_json, headers: json
    @user.reload
    assert_equal "DESC", @user.entry_sort
    refute @user.setting_on?(:sticky_view_inline)
    assert @user.setting_on?(:show_unread_count)
  end

  test "refuses a bad reading setting" do
    patch "/v3/account", params: {settings: {unread_sort: "random"}}.to_json, headers: json
    assert_response :unprocessable_content
    assert_equal "/settings/unread_sort", JSON.parse(response.body)["errors"].first["pointer"]

    patch "/v3/account", params: {settings: {starred_feed: "yes"}}.to_json, headers: json
    assert_response :unprocessable_content
    assert_equal "/settings/starred_feed", JSON.parse(response.body)["errors"].first["pointer"]
  end

  test "the starred feed's address is there only while the feed is on" do
    @user.update_columns(starred_token: nil)

    patch "/v3/account", params: {settings: {starred_feed: true}}.to_json, headers: json

    assert_response :success
    body = JSON.parse(response.body)
    token = @user.reload.starred_token
    assert token.present?
    assert body["settings"]["starred_feed"]
    assert_equal "https://example.com/starred/#{token}.xml", body["starred_feed_url"]

    patch "/v3/account", params: {settings: {starred_feed: false}}.to_json, headers: json
    body = JSON.parse(response.body)
    refute body["settings"]["starred_feed"]
    assert_nil body["starred_feed_url"]
    assert_equal token, @user.reload.starred_token
  end

  test "an expired account reports its plan as expired" do
    @user.update!(suspended: true)
    get "/v3/account", headers: bearer
    assert_response :success
    assert_equal "expired", JSON.parse(response.body)["plan"]["status"]
    get "/v3/subscriptions", headers: bearer
    assert_response :forbidden

    @user.update_columns(suspended: false, expires_at: 1.day.ago, plan_id: Plan.find_by!(stripe_id: "timed").id)
    get "/v3/account", headers: bearer
    assert_equal "expired", JSON.parse(response.body)["plan"]["status"]
  end

  test "a plan's id names the plan, not its Stripe price" do
    {"basic-yearly-3" => "yearly", "basic-monthly-2" => "monthly", "trial" => "trial", "app-subscription" => "app_subscription"}.each do |stripe_id, id|
      @user.update_columns(plan_id: Plan.find_by!(stripe_id: stripe_id).id)
      get "/v3/account", headers: bearer
      assert_equal id, JSON.parse(response.body)["plan"]["id"], stripe_id
    end
  end

  test "updates settings as a merge patch" do
    patch "/v3/account", params: {settings: {hide_recently_played: true, podcast_sort: "manual", podcast_download_limit: 5}}.to_json, headers: json

    assert_response :success
    settings = JSON.parse(response.body)["settings"]
    assert_equal [true, "manual", 5, false], settings.values_at("hide_recently_played", "podcast_sort", "podcast_download_limit", "hide_queue")
    assert @user.reload.setting_on?(:hide_recently_played)
    assert_equal "custom", @user.podcast_sort_order

    patch "/v3/account", params: {settings: {podcast_sort: "sideways"}}.to_json, headers: json
    assert_response :unprocessable_content
    assert_equal "/settings/podcast_sort", JSON.parse(response.body)["errors"].first["pointer"]

    patch "/v3/account", params: {email: "new@example.com"}.to_json, headers: json
    assert_response :success
    assert_equal @user.email, @user.reload.email
  end

  test "deletes the account in the background and revokes the token" do
    assert_difference -> { UserDeleter.jobs.size }, +1 do
      delete "/v3/account", headers: bearer
    end
    assert_response :no_content
    assert @token.reload.revoked?
    assert_equal [@user.id], UserDeleter.jobs.last["args"]

    get "/v3/account", headers: bearer
    assert_response :unauthorized
  end

  private

  def bearer
    {"Authorization" => "Bearer #{@token.plaintext_token}"}
  end

  def json
    bearer.merge("Content-Type" => "application/json")
  end
end
