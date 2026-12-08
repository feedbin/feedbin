require "test_helper"

class StarredEntriesControllerTest < ActionController::TestCase
  setup do
    @user = users(:new)
    @feeds = create_feeds(@user)
    @entries = @user.entries
    @entries.each do |entry|
      StarredEntry.create_from_owners(@user, entry)
    end
  end

  test "should get index" do
    @user.starred_feed_enabled = "1"
    @user.save
    assert @user.setting_on?(:starred_feed_enabled)
    login_as @user
    get :index, params: {starred_token: @user.starred_token}, format: :xml
    assert_response :success
    assert assigns(:entries).present?
  end

  test "should not get index with starred_feed disabled" do
    login_as @user
    get :index, params: {starred_token: @user.starred_token}, format: :xml
    assert_response :not_found
  end

  test "should export starred entries" do
    login_as @user
    assert_difference "StarredEntriesExport.jobs.size", +1 do
      post :export
      assert_redirected_to settings_import_export_url
    end
  end

  test "should update starred entries" do
    login_as @user
    entry = @entries.first
    assert_difference "StarredEntry.count", -1 do
      patch :update, params: {id: entry}
      assert_response :success
    end
    assert_difference "StarredEntry.count", +1 do
      patch :update, params: {id: entry}
      assert_response :success
    end
  end

  test "should not star an entry the user cannot read" do
    entry = create_entry(feeds(:kottke))
    refute @user.can_read_entry?(entry.id), "precondition: user cannot read this entry"

    login_as @user
    assert_no_difference "StarredEntry.count" do
      patch :update, params: {id: entry}
    end
    assert_response :not_found
  end


  # The feed is public and served from the app's own origin, where a browser
  # runs an XHTML-namespaced script found in any XML document.
  test "index keeps entry markup inside its element" do
    breakout = %(<!--]]></description><x:script xmlns:x="http://www.w3.org/1999/xhtml">alert(1)</x:script><description><![CDATA[-->)
    @entries.first.update!(title: breakout, content: "<p>hi</p>#{breakout}")
    @user.update!(starred_feed_enabled: "1")

    get :index, params: {starred_token: @user.starred_token}, format: :xml

    document = Nokogiri::XML(response.body) { |config| config.strict }
    assert_empty document.xpath("//*[local-name()='script']")
    assert_includes document.xpath("//item/description").map(&:text).join, "<p>hi</p>"
  end
end
