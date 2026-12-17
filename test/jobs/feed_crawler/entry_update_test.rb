require "test_helper"

module FeedCrawler
  class EntryUpdateTest < ActiveSupport::TestCase
    setup do
      @feed = users(:ben).subscriptions.first.feed
      @old_content = "<p>#{"Original sentence. " * 5}</p>"
      @entry = @feed.entries.create!(url: "url", public_id: SecureRandom.hex, content: @old_content, published: Time.now)
    end

    test "first significant change stores the old content as the original" do
      new_content = significant(@old_content)

      EntryUpdate.create!(update_data(new_content), @entry)

      entry = @entry.reload
      assert_equal new_content, entry.content
      assert_equal @old_content, entry.original_content
    end

    test "second significant change keeps the first original" do
      second = significant(@old_content)
      EntryUpdate.create!(update_data(second), @entry)

      EntryUpdate.create!(update_data(significant(second)), @entry.reload)

      assert_equal @old_content, @entry.reload.original_content
    end

    test "any change a reader could see bumps the revision" do
      assert_equal 1, @entry.revision
      assert_nil @entry.edited_at

      EntryUpdate.create!(update_data(@old_content.sub("Original", "Changed")), @entry)

      entry = @entry.reload
      assert_equal 2, entry.revision
      assert_not_nil entry.edited_at
    end

    test "a revision bumped since the entry was loaded is not lost" do
      EntryVideo.record(entry_id: @entry.id, provider_ids: ["video_id"])
      EntryVideo.bump_for_videos(["video_id"])

      EntryUpdate.create!(update_data(@old_content.sub("Original", "Changed")), @entry)

      assert_equal 3, @entry.reload.revision
    end

    test "a change to other attributes leaves the revision alone" do
      EntryUpdate.create!(update_data(@old_content).merge("fingerprint" => SecureRandom.uuid), @entry)

      entry = @entry.reload
      assert_equal 1, entry.revision
      assert_nil entry.edited_at
    end

    # Nokogiri's HTML5 parser refuses an element with more than 400
    # attributes. Content it can't measure is no significant change.
    test "content too large to parse is no significant change and reports nothing" do
      attributes = 500.times.map { %(data-a#{it}="x") }.join(" ")
      update = EntryUpdate.new({}, nil)

      ErrorService.stub(:notify, ->(*) { flunk "reported a parse limit" }) do
        assert_equal false, update.significant_change?("<p>old</p>", "<div #{attributes}>#{"new " * 50}</div>")
      end
    end

    test "small change keeps the original" do
      second = significant(@old_content)
      EntryUpdate.create!(update_data(second), @entry)
      third = second.sub("Original", "Changed")

      EntryUpdate.create!(update_data(third), @entry.reload)

      entry = @entry.reload
      assert_equal third, entry.content
      assert_equal @old_content, entry.original_content
    end

    test "small change on an entry without an original stores nothing" do
      EntryUpdate.create!(update_data(@old_content.sub("Original", "Changed")), @entry)

      assert_nil @entry.reload.compressed_original_content
    end

    test "significant change on an old entry stores nothing" do
      @entry.update_columns(published: 8.days.ago)

      EntryUpdate.create!(update_data(significant(@old_content)), @entry.reload)

      assert_nil @entry.reload.compressed_original_content
    end

    private

    def update_data(content)
      {
        "author" => @entry.author,
        "content" => content,
        "title" => @entry.title,
        "url" => @entry.url,
        "entry_id" => @entry.entry_id,
        "data" => @entry.data
      }
    end

    # significant_change? needs more than 50 more characters of text.
    def significant(content)
      content + "<p>#{"An added paragraph with many more words. " * 3}</p>"
    end
  end
end
