require "test_helper"

# Download, UrlCache, WebSub::Hub, Share::Mastodon and ChapterParser fetch
# attacker-chosen urls with no socket of their own; the private-address check
# reaches them only through config/initializers/http_socket.rb.
class HttpSocketTest < ActiveSupport::TestCase
  test "a plain http client refuses private addresses" do
    assert_equal Feedkit::PrivateAddressCheck::Socket, HTTP.timeout(connect: 5).follow.default_options.socket_class
    assert_equal Feedkit::PrivateAddressCheck::Socket, HTTP::Session.new.default_options.socket_class
  end

  test "search reaches its private address" do
    connection = Search::Connection.new("http://localhost:9200").send(:connection)
    assert_equal ::TCPSocket, connection.default_options.socket_class
  end
end
