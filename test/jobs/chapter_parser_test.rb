require "test_helper"

class ChapterParserTest < ActiveSupport::TestCase
  test "refuses an enclosure URL at a private address" do
    parser = ChapterParser.new
    parser.instance_variable_set(:@url, "http://127.0.0.1:9/audio.mp3")

    assert_raises Feedkit::PrivateNetworkAddress do
      parser.request
    end
  end

  test "passes enclosure credentials as keyword arguments" do
    url = "https://example.com/audio.mp3"
    request = stub_request(:get, url)
      .with(basic_auth: ["listener", "secret"])
      .to_return(body: "audio")
    parser = ChapterParser.new
    parser.instance_variable_set(:@url, "https://listener:secret@example.com/audio.mp3")

    parser.request

    assert_requested request
  end

  test "a redirect loop from an enclosure does not fail the job" do
    entry = create_entry(Feed.first)
    entry.update!(data: entry.data.merge("enclosure_url" => "https://example.com/audio.mp3"))
    parser = ChapterParser.new

    parser.stub(:request, -> { raise HTTP::Redirector::EndlessRedirectError }) do
      assert_nothing_raised { parser.perform(entry.id) }
    end
  end

  test "a TLS failure from an enclosure does not fail the job" do
    entry = create_entry(Feed.first)
    entry.update!(data: entry.data.merge("enclosure_url" => "https://example.com/audio.mp3"))
    parser = ChapterParser.new

    parser.stub(:request, -> { raise OpenSSL::SSL::SSLError }) do
      assert_nothing_raised { parser.perform(entry.id) }
    end
  end


  # A Content-Range header is the server's word that it honoured the range,
  # and the server is whoever a feed's enclosure names.
  test "stops reading at the size limit whatever the response headers say" do
    chunk = "a" * 1.kilobyte
    response = Struct.new(:headers, :body).new({content_range: "bytes 0-1/2"}, Array.new(50) { chunk.dup })
    probed = nil
    parser = ChapterParser.new

    ChapterParser.stub_const(:MAX_SIZE, 4.kilobytes) do
      parser.stub(:request, response) do
        Open3.stub(:capture3, ->(command) { probed = File.size(command[/-i (\S+)/, 1]); ["{}", "", nil] }) do
          parser.parse_chapters
        end
      end
    end

    assert_equal 5.kilobytes, probed
  end
end
