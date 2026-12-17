require "test_helper"

class GuessTest < ActiveSupport::TestCase
  test "should guess /feed" do
    url = "https://example.com"
    stub_request(:get, url)
    stub_request(:get, "#{url}/rss").to_return(status: 404)
    stub_request_file("atom.xml", "#{url}/feed")
    response = Feedkit::Request.download(url)
    assert_difference "Feed.count", +1 do
      Source::Guess.find(response)
    end
  end

  test "should guess /rss" do
    url = "https://example.com"
    stub_request(:get, url)
    stub_request(:get, "#{url}/feed").to_return(status: 404)
    stub_request_file("atom.xml", "#{url}/rss")
    response = Feedkit::Request.download(url)
    assert_difference "Feed.count", +1 do
      Source::Guess.find(response)
    end
  end

  # Discovery runs inside a web request. Once its time is spent, the
  # remaining guesses aren't tried.
  test "makes no request once the deadline has passed" do
    url = "https://example.com"
    stub_request(:get, url)
    guesses = stub_request(:get, /example\.com\/(rss|feed)/)
    response = Feedkit::Request.download(url)

    assert_no_difference "Feed.count" do
      Source::Guess.find(response, deadline: Time.now - 1)
    end
    assert_not_requested guesses
  end

  test "gives each download only the time left" do
    url = "https://example.com"
    stub_request(:get, url)
    response = Feedkit::Request.download(url)
    timeouts = []
    download = ->(_url, **options) { timeouts << options[:timeout]; raise Feedkit::NotFound, "404" }

    Feedkit::Request.stub :download, download do
      Source::Guess.find(response, deadline: Time.now + 10)
    end

    assert_equal 2, timeouts.size
    timeouts.each { assert_in_delta 10, it[:global], 1 }
  end
end
