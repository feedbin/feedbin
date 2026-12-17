class FeedFinder
  # Discovery runs inside web requests, which Pitchfork stops at 30 seconds.
  # All of its downloads together get this long.
  BUDGET = 20.seconds

  attr_reader :url, :response, :import_mode

  # raise_errors: re-raise failures instead of returning no feeds.
  def initialize(url, import_mode: false, username: nil, password: nil, raise_errors: false)
    @url = url
    @import_mode = import_mode
    @username = username
    @password = password
    @raise_errors = raise_errors
    @deadline = Time.now + BUDGET
  end

  def self.feeds(url, **args)
    options = new(url, **args).find
    options.uniq { |option| option.id }
  end

  def find
    feeds = []

    existing_feed = Feed.xml.where(feed_url: url).take

    # A known feed the crawler downloaded in the last day is current enough.
    return [existing_feed] if existing_feed&.recently_downloaded?

    if feeds.empty?
      feeds = Source::ExistingFeed.find(response, deadline: @deadline)
    end

    if feeds.empty?
      feeds = Source::Xml.find(response, deadline: @deadline)
    end

    if feeds.empty? && !import_mode?
      feeds = Source::MetaLinks.find(response, deadline: @deadline)
    end

    if feeds.empty?
      feeds = Source::KnownPattern.find(response, deadline: @deadline)
    end

    if feeds.empty? && !import_mode?
      feeds = Source::BodyLinks.find(response, deadline: @deadline)
    end

    if feeds.empty? && !import_mode?
      feeds = Source::Guess.find(response, deadline: @deadline)
    end

    if feeds.empty? && import_mode? && existing_feed.present?
      feeds.push(existing_feed)
    end

    feeds
  rescue Feedkit::Unauthorized
    raise
  rescue => exception
    if import_mode? && existing_feed.present?
      [existing_feed]
    elsif import_mode? || @raise_errors || Rails.env.development?
      raise exception
    else
      Rails.logger.error exception.message
      Rails.logger.error exception.backtrace.join("\n")
      # Feedkit::Error means the user's URL itself failed to fetch/parse
      # (connection refused, 4xx/5xx, timeout, SSL, etc). That's an expected
      # upstream condition, not a bug, so log it but don't report it.
      ErrorService.notify(exception) unless exception.is_a?(Feedkit::Error)
      feeds
    end
  end

  def find_options
    feeds = []

    if feeds.empty?
      feeds = Source::MetaLinks.options(response, deadline: @deadline)
    end

    if feeds.empty?
      feeds = Source::BodyLinks.options(response, deadline: @deadline)
    end

    feeds
  end

  def import_mode?
    import_mode
  end

  def response
    @response ||= begin
      response = Feedkit::Request.download(clean_url(url), username: @username, password: @password, block_ssrf: true, timeout: {global: BUDGET.to_f})
      # Nothing here is conditional, so a 304 has no body to look in.
      raise Feedkit::ResponseError.new("304 to a request without conditions", response) if response.status == 304
      response
    end
  end

  def clean_url(url)
    # "://example.com" has lost its scheme's name; read it as a bare host.
    uri = Addressable::URI.heuristic_parse(url.to_s.delete_prefix("://"))
    uri.scheme = "http" unless ["http", "https"].include?(uri.scheme)
    Addressable::URI.heuristic_parse(uri.to_s).to_s
  rescue Addressable::URI::InvalidURIError => exception
    raise Feedkit::InvalidUrl, exception.message
  end
end
