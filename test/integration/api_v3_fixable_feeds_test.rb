require "test_helper"

class ApiV3FixableFeedsTest < ActionDispatch::IntegrationTest
  setup do
    host! "api.example.com"
    @user = users(:new)
    @user.setting_on!(:api_v3)
    application = @user.oauth_applications.create!(name: "Reader", redirect_uri: "")
    @token = application.access_tokens.create!(resource_owner_id: @user.id, scopes: "read write account")

    @moved = erroring_feed("https://moved.example/old.xml", "https://moved.example", "Feedkit::NotFound")
    @first = DiscoveredFeed.create!(site_url: "https://moved.example", feed_url: "https://moved.example/feed.xml", title: "Moved", created_at: 2.days.ago)
    @second = DiscoveredFeed.create!(site_url: "https://moved.example", feed_url: "https://moved.example/atom.xml", title: "Moved (Atom)")
    @also = erroring_feed("https://also.example/old.xml", "https://also.example", "Feedkit::ServerError")
    DiscoveredFeed.create!(site_url: "https://also.example", feed_url: "https://also.example/feed.xml", title: "Also")
    @dead = erroring_feed("https://dead.example/rss", "https://dead.example", "Feedkit::NotFound")

    @moved_subscription = @user.subscriptions.create!(feed: @moved, title: "B Moved")
    @also_subscription = @user.subscriptions.create!(feed: @also, title: "A Also")
    @user.subscriptions.create!(feed: @dead)
    @moved_subscription.fix_suggestion_present!
    @also_subscription.fix_suggestion_ignored!
  end

  test "lists the subscriptions whose feed has others found at its site, ignored ones too, by title" do
    get "/v3/fixable_feeds", headers: bearer
    assert_response :success
    data = JSON.parse(response.body)["data"]
    assert_equal [@also_subscription.id, @moved_subscription.id], data.map { it["id"] }
    moved = data.last
    assert_equal %w[object id feed_id title feed_url site_url health ignored suggestions], moved.keys
    assert_equal ["fixable_feed", @moved.id, "B Moved", false], moved.values_at("object", "feed_id", "title", "ignored")
    assert_equal ["erroring", "not_found"], moved["health"].values_at("status", "reason")
    assert_equal [@first.id, @second.id], moved["suggestions"].map { it["id"] }
    assert_equal [true, "server_error"], [data.first["ignored"], data.first["health"]["reason"]]

    get "/v3/fixable_feeds", headers: bearer.merge("If-None-Match" => response.headers["ETag"])
    assert_response :not_modified
  end

  test "ignores a fixable feed" do
    delete "/v3/fixable_feeds/#{@moved_subscription.id}", headers: bearer
    assert_response :no_content
    assert @moved_subscription.reload.fix_suggestion_ignored?

    delete "/v3/fixable_feeds/#{@user.subscriptions.find_by(feed: @dead).id}", headers: bearer
    assert_response :not_found
  end

  test "replaces a feed with a suggestion while the request waits, keeping its tags" do
    @moved.tag("Tech", @user)
    replacement = Feed.create!(feed_url: "https://moved.example/atom.xml", site_url: "https://moved.example", title: "Moved")

    post "/v3/fixable_feeds/#{@moved_subscription.id}/replacement", params: {suggestion_id: 0}.to_json, headers: json
    assert_response :unprocessable_content
    assert_equal "/suggestion_id", JSON.parse(response.body)["errors"].first["pointer"]

    FeedFinder.stub(:feeds, [replacement]) do
      post "/v3/fixable_feeds/#{@moved_subscription.id}/replacement", params: {suggestion_id: @second.id}.to_json, headers: json
    end
    assert_response :success
    body = JSON.parse(response.body)
    assert_equal [@moved_subscription.id, replacement.id, "https://moved.example/atom.xml"], [body["id"], body["feed_id"], body["feed"]["feed_url"]]
    assert_equal ["Tech"], @user.taggings.where(feed: replacement).map { it.tag.name }
    assert @moved_subscription.reload.fix_suggestion_none?

    get "/v3/fixable_feeds", headers: bearer
    assert_equal [@also_subscription.id], JSON.parse(response.body)["data"].map { it["id"] }
  end

  test "a suggestion that can't be fetched leaves the feed as it was" do
    FeedFinder.stub(:feeds, []) do
      post "/v3/fixable_feeds/#{@moved_subscription.id}/replacement", params: {}.to_json, headers: json
    end
    assert_response :unprocessable_content
    assert_equal "replacement_failed", JSON.parse(response.body)["code"]
    assert_equal @moved.id, @moved_subscription.reload.feed_id
    assert @moved_subscription.fix_suggestion_present?
  end

  test "replaces every fixable feed not ignored in the background" do
    Sidekiq::Testing.fake! do
      Sidekiq::Worker.clear_all
      post "/v3/fixable_feeds/replacement", headers: json
      assert_response :accepted
      assert_equal [true, true], JSON.parse(response.body)["data"].map { it["ignored"] }
      assert_equal [[@user.id, @moved_subscription.id]], FeedReplacer.jobs.map { it["args"] }
    end
  end

  test "an import's progress is its items counted by status" do
    import = @user.imports.create!(filename: "feeds.opml", xml: <<~XML)
      <opml version="1.0"><body>
        <outline type="rss" text="One" xmlUrl="https://one.example/feed"/>
        <outline type="rss" text="Two" xmlUrl="https://two.example/feed"/>
        <outline type="rss" text="Three" xmlUrl="https://three.example/feed"/>
      </body></opml>
    XML
    one, two, _three = import.import_items.sort_by(&:id)
    one.complete!
    two.update!(status: :fixable, error_class: "Feedkit::NotFound")

    get "/v3/imports/#{import.id}/progress", headers: bearer
    assert_response :success
    body = JSON.parse(response.body)
    assert_equal ["import_progress", import.id, "pending"], body.values_at("object", "id", "status")
    assert_equal({"total" => 3, "pending" => 1, "complete" => 1, "failed" => 0, "fixable" => 1}, body["counts"])
    etag = response.headers["ETag"]

    get "/v3/imports/#{import.id}/progress", headers: bearer.merge("If-None-Match" => etag)
    assert_response :not_modified

    import.import_items.pending.each(&:failed!)
    get "/v3/imports/#{import.id}/progress", headers: bearer.merge("If-None-Match" => etag)
    assert_equal ["complete", 1], JSON.parse(response.body).then { [it["status"], it["counts"]["failed"]] }

    get "/v3/imports/#{import.id}", headers: bearer
    assert_equal [nil, "not_found", "no_feed_found"], JSON.parse(response.body)["items"].map { it["reason"] }
  end

  private

  def erroring_feed(url, site, error)
    Feed.create!(feed_url: url, site_url: site, title: site, crawl_data: {error_count: 40, last_error: {"class" => error}, downloaded_at: 1.day.ago.to_i})
  end

  def bearer
    {"Authorization" => "Bearer #{@token.plaintext_token}"}
  end

  def json
    bearer.merge("Content-Type" => "application/json")
  end
end
