require "test_helper"

class HarvestLinksTest < ActiveSupport::TestCase
  setup do
    @user = users(:ben)
  end

  test "should find tweet links" do
    entry = create_tweet_entry(@user.feeds.first)

    article_url = "https://9to5mac.com/2018/01/12/final-cut-pro-x-how-to-improve-slow-motion-in-your-projects-video/"
    url = "https://extract.example.com/parser/user/4e4143c7bd4d8c935741d37a3c14f61a268a5b79?base64_url=aHR0cHM6Ly85dG81bWFjLmNvbS8yMDE4LzAxLzEyL2ZpbmFsLWN1dC1wcm8teC1ob3ctdG8taW1wcm92ZS1zbG93LW1vdGlvbi1pbi15b3VyLXByb2plY3RzLXZpZGVvLw=="
    stub_request_file("parsed_page.json", url, headers: {"Content-Type" => "application/json; charset=utf-8"})

    HarvestLinks.new.perform(entry.id)

    saved_pages = entry.reload.data["saved_pages"]
    assert saved_pages.key?(article_url), "Entry should have saved page"
    page = saved_pages[article_url]["result"]

    %w[title author url date_published content domain].each do |key|
      assert page.key?(key), "page is missing #{key}"
    end
  end

  test "should find micropost links" do
    xml = File.read(support_file("microposts.xml"))
    parsed = Feedkit::Parser::XMLFeed.new(xml, "http://example.com")
    feed = Feed.create_from_parsed_feed(parsed)
    entry = feed.entries.first

    article_url = "https://chriscoyier.net/2022/12/14/behooves/"
    url = "https://extract.example.com/parser/user/33177dd530b122f53cc426423d4155dc70345319?base64_url=aHR0cHM6Ly9jaHJpc2NveWllci5uZXQvMjAyMi8xMi8xNC9iZWhvb3Zlcy8="
    stub_request_file("parsed_page.json", url, headers: {"Content-Type" => "application/json; charset=utf-8"})

    HarvestLinks.new.perform(entry.id)

    saved_pages = entry.reload.data["saved_pages"]
    assert saved_pages.key?(article_url), "Entry should have saved page"
    page = saved_pages[article_url]["result"]

    %w[title author url date_published content domain].each do |key|
      assert page.key?(key), "page is missing #{key}"
    end
  end

  test "saves a YouTube link from its stored video instead of extracting it" do
    entry = youtube_link_entry("AAA")
    Embed.create!(source: :youtube_video, provider_id: "AAA", data: {"snippet" => {"title" => "A video", "channelTitle" => "A channel", "publishedAt" => "2026-12-07T00:00:00Z"}})

    HarvestLinks.new.perform(entry.id)

    page = entry.reload.data.dig("saved_pages", "https://www.youtube.com/watch?v=AAA", "result")
    assert_equal "A video", page["title"]
    assert_equal "A channel", page["author"]
    assert_equal "www.youtube.com", page["domain"]
    assert_nil page["content"]
    assert_equal "AAA", entry.linked_video_id
    assert_nil entry.rendering.extracted, "a video has no article to show"
  end

  test "saves a YouTube link from oEmbed when the video is not stored yet" do
    entry = youtube_link_entry("BBB")
    stub_request(:get, "https://www.youtube.com/oembed")
      .with(query: {url: "https://youtu.be/BBB", format: "json"})
      .to_return(body: {title: "From oEmbed", author_name: "Someone"}.to_json)

    HarvestLinks.new.perform(entry.id)

    page = entry.reload.data.dig("saved_pages", "https://www.youtube.com/watch?v=BBB", "result")
    assert_equal "From oEmbed", page["title"]
    assert_equal "Someone", page["author"]
  end

  test "saves a YouTube link without a title when YouTube does not answer" do
    entry = youtube_link_entry("CCC")
    stub_request(:get, "https://www.youtube.com/oembed")
      .with(query: {url: "https://youtu.be/CCC", format: "json"})
      .to_return(status: 404)

    HarvestLinks.new.perform(entry.id)

    page = entry.reload.data.dig("saved_pages", "https://www.youtube.com/watch?v=CCC", "result")
    assert_nil page["title"]
    assert_equal "www.youtube.com", page["domain"]
  end

  test "should ignore links to itself" do
    xml = File.read(support_file("microposts.xml"))
    parsed = Feedkit::Parser::XMLFeed.new(xml, "http://example.com")
    feed = Feed.create_from_parsed_feed(parsed)

    host = "chriscoyier.net"

    entry = feed.entries.first
    entry.update(url: "http://#{host}/example")

    # if hostname filter is not present, this will raise an error when it tries to download the url
    HarvestLinks.new.perform(entry.id)

    assert_nil entry.reload.data["saved_pages"], "Links to the entry's own host should be ignored"
  end

  test "should harvest links when the entry has no parseable host" do
    xml = File.read(support_file("microposts.xml"))
    parsed = Feedkit::Parser::XMLFeed.new(xml, "http://example.com")
    feed = Feed.create_from_parsed_feed(parsed)

    entry = feed.entries.first
    # entries.url is nullable, and Entry#hostname rescues to nil besides.
    entry.update_column(:url, nil)

    article_url = "https://chriscoyier.net/2022/12/14/behooves/"
    url = "https://extract.example.com/parser/user/33177dd530b122f53cc426423d4155dc70345319?base64_url=aHR0cHM6Ly9jaHJpc2NveWllci5uZXQvMjAyMi8xMi8xNC9iZWhvb3Zlcy8="
    stub_request_file("parsed_page.json", url, headers: {"Content-Type" => "application/json; charset=utf-8"})

    HarvestLinks.new.perform(entry.id)

    assert entry.reload.data["saved_pages"].key?(article_url),
      "an unknown own-host cannot match, so nothing should be excluded"
  end

  test "should only treat the entry's own host and its subdomains as its own" do
    entry = create_tweet_entry(@user.feeds.first)
    entry.update_column(:url, "https://example.com/post")
    job = HarvestLinks.new
    job.instance_variable_set(:@entry, entry)

    assert_not job.extract_candidate?("https://example.com/story")
    assert_not job.extract_candidate?("https://www.example.com/story")
    assert_not job.extract_candidate?("https://twitter.com/someone/status/1")
    assert_not job.extract_candidate?("https://mobile.twitter.com/someone/status/1")

    assert job.extract_candidate?("https://notexample.com/story")
    assert job.extract_candidate?("https://example.com.evil.test/story")
    assert job.extract_candidate?("https://twitter.company.example/story")
  end

  # A micropost can hold an <a> with no href.
  test "a link without an address is not a candidate" do
    entry = create_tweet_entry(@user.feeds.first)
    job = HarvestLinks.new
    job.instance_variable_set(:@entry, entry)

    assert_not job.extract_candidate?(nil)
    assert_not job.extract_candidate?("")
  end

  # Extracting is best effort: the entry keeps its content without the page.
  test "an extract service error saves no page and reports nothing" do
    xml = File.read(support_file("microposts.xml"))
    parsed = Feedkit::Parser::XMLFeed.new(xml, "http://example.com")
    entry = Feed.create_from_parsed_feed(parsed).entries.first
    stub_request(:get, /extract\.example\.com/)
      .to_return(status: 502, body: "<html>Bad Gateway</html>", headers: {"Content-Type" => "text/html"})

    assert_nothing_raised { HarvestLinks.new.perform(entry.id) }
    assert_nil entry.reload.data["saved_pages"]
  end

  private

  def youtube_link_entry(video_id)
    xml = File.read(support_file("microposts.xml"))
    parsed = Feedkit::Parser::XMLFeed.new(xml, "http://example.com")
    entry = Feed.create_from_parsed_feed(parsed).entries.first
    entry.update!(content: %(<p>A video <a href="https://www.youtube.com/watch?v=#{video_id}">https://www.youtube.com/watch?v=#{video_id}</a></p>))
    entry
  end
end
