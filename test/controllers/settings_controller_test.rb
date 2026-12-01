require "test_helper"
require "minitest/stub_any_instance"

class SettingsControllerTest < ActionController::TestCase
  include StoreSubscriptionHelper

  setup do
    @user = users(:ben)
  end

  test "should get settings" do
    login_as @user
    get :index
    assert_response :success
  end

  test "the nav links to Developers below API, only with API v3 on" do
    login_as @user

    get :index
    assert_select "a[href=?]", settings_api_applications_path, count: 0

    @user.setting_on!(:api_v3)
    get :index
    assert_select "li:has(a[href='https://github.com/feedbin/feedbin-api#readme']) + li a[href=?]", settings_api_applications_path, text: "Developers"
    refute_includes response.body, "Apps &amp; tokens"
  end

  test "should get account" do
    login_as @user
    get :account
    assert_response :success
  end

  test "account warns, before the delete button, that a renewing store subscription goes on charging" do
    start_stripe
    user = users(:ann)
    StoreSubscription.record(apple_state, user: user)
    login_as user
    get :account
    assert_select "[data-store-warning]", text: /App Store will go on charging you/
    refute_includes response.body, "will end your subscription immediately"

    user.billing_subscription.update!(auto_renew: false)
    get :account
    assert_select "[data-store-warning]", count: 0
    assert_includes response.body, "App Store subscription won’t renew"
    refute_includes response.body, "will end your subscription immediately"
  ensure
    StripeMock.stop
  end

  test "account lists each app the user signed in to once, with a way to revoke it" do
    application = users(:ann).oauth_applications.create!(name: "Someone Else's Reader", redirect_uri: "myreader://callback")
    2.times { application.access_tokens.create!(resource_owner_id: @user.id, scopes: "") }
    login_as @user

    get :account

    assert_includes response.body, "Authorized Apps"
    assert_includes response.body, "Someone Else&#39;s Reader"
    assert_select "form[action=?]", settings_api_authorization_path(application), count: 1
  end

  test "account lists sign-ins to the user's own apps, but not tokens they created" do
    application = @user.oauth_applications.create!(name: "My Reader", redirect_uri: "myreader://callback")
    application.access_tokens.create!(resource_owner_id: @user.id, device_name: "curl on my Mac", scopes: "")
    login_as @user

    get :account
    assert_select "form[action=?]", settings_api_authorization_path(application), count: 0

    application.access_tokens.create!(resource_owner_id: @user.id, scopes: "")
    get :account
    assert_select "form[action=?]", settings_api_authorization_path(application), count: 1
  end

  test "account shows an authorized app's logo" do
    with_image_store do
      application = users(:ann).oauth_applications.create!(name: "Their Reader", redirect_uri: "theirreader://callback")
      application.access_tokens.create!(resource_owner_id: @user.id, scopes: "")
      Api::V3::ApplicationProfile.for(application).update!(logo_file: Rack::Test::UploadedFile.new(support_file("image.png"), "image/png"))
      login_as @user

      get :account

      assert_select "img[alt=?][src=?]", "Their Reader logo", Api::V3::ApplicationProfile.for(application).logo_url
    end
  end

  test "account has no Authorized Apps section when nothing is authorized" do
    login_as @user

    get :account

    refute_includes response.body, "Authorized Apps"
  end

  test "should get account @last_payment" do
    StripeMock.start
    event = StripeMock.mock_webhook_event("charge.succeeded", {customer: @user.customer_id})
    BillingEvent.create(info: event.as_json)
    login_as @user
    get :account
    assert_response :success
    assert assigns(:last_payment).present?, "@last_payment should exist"
    StripeMock.stop
  end

  test "should not get account @last_payment because it is too old" do
    StripeMock.start
    event = StripeMock.mock_webhook_event("charge.succeeded", {customer: @user.customer_id})
    BillingEvent.create(info: event.as_json).update(created_at: 8.days.ago)
    login_as @user
    get :account
    assert_response :success
    assert_nil assigns(:last_payment)
    StripeMock.stop
  end

  test "should update settings" do
    login_as @user

    settings = [
      :entry_sort, :starred_feed_enabled, :precache_images,
      :show_unread_count, :sticky_view_inline, :mark_as_read_confirmation,
      :apple_push_notification_device_token, :receipt_info, :entries_display,
      :entries_feed, :entries_time, :entries_body, :ui_typeface, :theme,
      :hide_recently_read, :hide_updated, :disable_image_proxy, :entries_image
    ].each_with_object({}) { |setting, hash| hash[setting.to_s] = "1" }

    patch :settings_update, params: {id: @user, user: settings}
    assert_redirected_to settings_url
    assert_equal settings, @user.reload.settings
  end

  test "should update now playing" do
    @feeds = create_feeds(@user)
    @entries = @user.entries

    login_as @user
    post :now_playing, params: {now_playing_entry: @entries.first.id}
    assert_equal @entries.first.id.to_s, @user.reload.now_playing_entry.to_s
  end

  test "settings_update cannot write now_playing_entry" do
    entry = create_entry(feeds(:kottke))
    refute @user.can_read_entry?(entry.id), "precondition: ben cannot read this entry"

    login_as @user
    patch :settings_update, params: {id: @user.id, user: {now_playing_entry: entry.id.to_s}}
    assert_nil @user.reload.now_playing_entry
  end

  test "should remove now playing" do
    login_as @user
    now_playing_entry = "1"
    @user.update(now_playing_entry: now_playing_entry)
    assert_equal @user.reload.now_playing_entry, now_playing_entry

    post :now_playing, params: {remove_now_playing_entry: 1}
    assert_nil @user.reload.now_playing_entry
  end

  test "should change audio panel size" do
    login_as @user
    %w[minimized maximized].each do |audio_panel_size|
      post :audio_panel_size, params: {audio_panel_size: audio_panel_size}
      assert_equal(audio_panel_size, @user.reload.audio_panel_size)
    end
  end

  test "GET appearance assigns @user" do
    login_as @user
    get :appearance, xhr: true
    assert_equal @user, assigns(:user)
  end

  test "settings_update with invalid params alerts and redirects" do
    login_as @user
    User.stub_any_instance(:save, false) do
      User.stub_any_instance(:errors, OpenStruct.new(full_messages: ["bad"])) do
        patch :settings_update, params: {id: @user.id, user: {entry_sort: "ASC"}}
      end
    end
    assert_redirected_to settings_url
    assert_equal "bad.", flash[:alert]
  end

  test "settings_update with redirect_to param redirects to that URL" do
    login_as @user
    patch :settings_update, params: {id: @user.id, user: {entry_sort: "ASC"}, redirect_to: "/somewhere"}
    assert_redirected_to "/somewhere"
  end

  test "view_settings_update flips a tag visibility when one is provided" do
    login_as @user
    patch :view_settings_update, params: {id: @user.id, tag_visibility: "1", tag: "42"}, xhr: true
    assert_response :ok
    assert_equal true, @user.reload.tag_visibility["42"]

    patch :view_settings_update, params: {id: @user.id, tag_visibility: "1", tag: "42"}, xhr: true
    assert_equal false, @user.reload.tag_visibility["42"]
  end

  test "view_settings_update stores column widths in the session" do
    login_as @user
    patch :view_settings_update, params: {id: @user.id, column_widths: "1", column: "main", width: "320"}, xhr: true
    assert_response :ok
    assert_equal "320", session[:column_widths]["main"]
  end

  test "format updates user attributes and merges into the cookie" do
    login_as @user
    cookies.signed[:settings] = JSON.generate({"font" => "serif", "font_size" => "3"})
    patch :format, params: {id: @user.id, user: {font_size: "5", theme: "dark"}}, xhr: true
    assert_response :success
    assert_equal "5", @user.reload.font_size.to_s
    assert_equal({"font" => "serif", "font_size" => "5", "theme" => "dark"}, JSON.parse(cookies.signed[:settings]))
  end

  test "sticky toggles view_inline on the matching subscription" do
    login_as @user
    feed = @user.feeds.first
    sub = @user.subscriptions.where(feed_id: feed.id).first
    initial = sub.view_inline
    post :sticky, params: {feed_id: feed.id}, xhr: true
    assert_equal !initial, sub.reload.view_inline
    assert_includes @response.body, "readability_settings"
  end

  test "sticky answers json with the new view_inline" do
    login_as @user
    feed = @user.feeds.first
    initial = @user.subscriptions.where(feed_id: feed.id).first.view_inline
    @request.accept = "application/json"
    post :sticky, params: {feed_id: feed.id}, xhr: true
    assert_equal({"view_inline" => !initial}, JSON.parse(@response.body))
  end

  # An old tab posts with $.post, which sends Accept: */*.
  test "sticky answers an old tab's */* request with javascript" do
    login_as @user
    feed = @user.feeds.first
    @request.accept = "*/*"
    post :sticky, params: {feed_id: feed.id}, xhr: true
    assert_includes @response.body, "readability_settings"
  end

  test "sticky answers no content when the user has no subscription" do
    login_as @user
    feed = @user.feeds.first
    @user.subscriptions.where(feed_id: feed.id).delete_all
    @request.accept = "application/json"
    post :sticky, params: {feed_id: feed.id}, xhr: true
    assert_response :no_content
  end

  test "subscription_view_mode updates the subscription view_mode" do
    login_as @user
    feed = @user.feeds.first
    post :subscription_view_mode, params: {feed_id: feed.id, subscription: {view_mode: "extract"}}, xhr: true
    assert_response :success
    assert_equal "extract", @user.subscriptions.where(feed_id: feed.id).first.view_mode
  end

  test "sticky renders when the user has no subscription for the feed" do
    login_as @user
    feed = @user.feeds.first
    @user.subscriptions.where(feed_id: feed.id).delete_all

    post :sticky, params: {feed_id: feed.id}, xhr: true

    assert_response :success
    assert_empty @response.body
  end

  test "subscription_view_mode renders when the user has no subscription for the feed" do
    login_as @user
    feed = @user.feeds.first
    @user.subscriptions.where(feed_id: feed.id).delete_all

    post :subscription_view_mode, params: {feed_id: feed.id, subscription: {view_mode: "extract"}}, xhr: true

    assert_response :success
    assert_empty @response.body
  end
end
