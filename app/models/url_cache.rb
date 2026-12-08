class UrlCache
  # Pages and oEmbed documents. The url is often one a user or a feed chose.
  MAX_SIZE = 5.megabytes

  attr_reader :url, :options

  def initialize(url, options = {})
    @url = url
    @options = options
  end

  def cache_key
    "url_cache_#{Digest::SHA1.hexdigest("#{url}#{options}")}"
  end

  def body
    result && @body
  end

  def headers
    result && @headers
  end

  private

  def result
    # skip_nil keeps a failed response out of the cache. Without it one 503
    # turns into a permanent one: the error body gets stored under the url's
    # key with no expiry and every later caller is handed it as the page.
    @body, @headers = Rails.cache.fetch(cache_key, expires_in: 1.week, skip_nil: true) {
      # global is the deadline for the whole exchange: the others only bound
      # one read, and a body sent a byte at a time meets every one of them.
      response = HTTP.timeout(write: 5, connect: 5, read: 10, global: 30).follow(max_hops: 5)
        .get(url, **options)
      if response.status.success? && (body = read(response))
        [body, response.headers.to_h]
      end
    }
  rescue HTTP::Error, OpenSSL::SSL::SSLError, Addressable::URI::InvalidURIError, URI::InvalidURIError
    nil
  end

  # nil for a body over the limit: half a page is not the page.
  def read(response)
    body = +""
    response.body.each do |chunk|
      body << chunk
      return nil if body.bytesize > MAX_SIZE
    end
    body.force_encoding(response.charset || Encoding::UTF_8)
  rescue ArgumentError
    body.force_encoding(Encoding::UTF_8)
  end
end
