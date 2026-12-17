class Source
  attr_accessor :response, :feeds

  # deadline: when discovery has to be done by. Each download gets only the
  # time left, and none starts after it.
  def initialize(response, deadline: nil)
    @response = response
    @deadline = deadline
    @feeds = []
  end

  def self.find(...)
    source = new(...)
    source.find
    source.feeds
  end

  def self.options(...)
    source = new(...)
    source.options
  end

  # Collection-returning methods here return [], never nil: callers chain
  # .uniq/.each straight onto the result, and FeedFinder runs the sources in
  # order, so one of them returning nil takes every later strategy down with
  # it — the site is reported as having no feed rather than falling through to
  # the known patterns and the guesses.
  def options
    []
  end

  def document
    @document ||= begin
      parsed = response.parse(validate: false)
      parsed.document if parsed.respond_to?(:document)
    end
  end

  def document?
    !document.nil?
  end

  def create_from_url!(url)
    create_from_request!(Feedkit::Request.download(url, block_ssrf: true, timeout: timeout))
  end

  def timeout
    return nil unless @deadline
    remaining = @deadline - Time.now
    raise Feedkit::TimeoutError, "feed discovery ran out of time" unless remaining.positive?
    {global: remaining}
  end

  def create_from_request!(response)
    feed = Feed.xml.where(feed_url: response.url).take
    if feed.present? && (feed.last_download.nil? || feed.last_download.before?(1.day.ago))
      response.persist!
      FeedCrawler::Parser.new.parse_and_save(feed, response.path, encoding: response.encoding.to_s, import: true)
    else
      feed = Feed.create_from_parsed_feed(response.parse)
    end
    stamp_download(feed)
    feed
  rescue
    raise unless Rails.env.production?
  end

  def stamp_download(feed)
    return unless feed&.crawl_data&.error_count == 0
    feed.crawl_data.log_download
    feed.update_column(:crawl_data, feed.crawl_data)
  end

  def join_url(base, path)
    base = Addressable::URI.parse(base)
    path = Addressable::URI.parse(path)
    Addressable::URI.join(base, path).to_s
  end
end
