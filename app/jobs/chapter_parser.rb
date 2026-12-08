class ChapterParser
  include Sidekiq::Worker
  sidekiq_options queue: :network_default, retry: false

  MAX_SIZE = 5.megabytes

  def perform(entry_id)
    @entry = Entry.find(entry_id)
    @url = @entry.data.safe_dig("enclosure_url")
    @url = @entry.rebase_url(@url)

    return if @url.nil?

    chapters = Rails.cache.fetch("chapters:#{Digest::SHA1.hexdigest(@url)}") do
      parse_chapters
    end

    if chapters && chapters.count > 0
      Sidekiq.logger.info "Found chapters entry=#{@entry.id}"
      @entry.update(chapters:)
    end
  rescue HTTP::Error, OpenSSL::SSL::SSLError, Feedkit::RefusedHost, Addressable::URI::InvalidURIError
  end

  def parse_chapters
    response = request
    tempfile = Tempfile.new("podcast", binmode: true)
    response.body.each do |chunk|
      tempfile.write(chunk)
      chunk.clear
      # Whatever the headers say: Content-Range is the server's claim that it
      # honoured the range, not a limit on what it goes on to send.
      break if tempfile.size > MAX_SIZE
    end
    tempfile.flush

    command = "ffprobe -i %<file>s -print_format json -show_chapters -loglevel error"
    arguments = { file: Shellwords.escape(tempfile.path) }
    out, _, status = Open3.capture3(command % arguments)
    data = JSON.load(out)
    chapters = data.safe_dig("chapters")
  ensure
    tempfile&.close!
  end

  def request
    @url = Addressable::URI.heuristic_parse(@url)

    basic_auth = {}
    basic_auth[:user] = @url.user if @url.user
    basic_auth[:pass] = @url.password if @url.user

    @url = Addressable::URI.new(scheme: @url.scheme, host: @url.host, port: @url.port, path: @url.path, query: @url.query, fragment: @url.fragment).to_s

    http= HTTP
      .follow(max_hops: 10)
      .timeout(connect: 10, write: 10, read: 30)
      .encoding(Encoding::BINARY)
      .headers(
        accept: "*/*",
        range: "bytes=0-#{MAX_SIZE}"
      )

    unless basic_auth.empty?
      http = http.basic_auth(**basic_auth)
    end

    http.get(@url)
  end
end
