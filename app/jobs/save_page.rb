class SavePage
  class MissingPage < StandardError
    attr_reader :entry
    def initialize(message, entry)
      @entry = entry
      super(message)
    end
  end

  include Sidekiq::Worker
  sidekiq_options queue: :default_critical

  # MissingPage is how a page that couldn't be read asks for a retry, so
  # Honeybadger ignores it (config/honeybadger.yml) and the page is reported
  # once, when the retries run out.
  sidekiq_retries_exhausted do |job, exception|
    next unless exception.is_a?(MissingPage)
    ErrorService.notify(
      error_class: "SavePage#retries_exhausted",
      error_message: "page never became readable",
      parameters: {entry_id: exception.entry&.id, retry_count: job["retry_count"]}
    )
  end

  attr_reader :user, :url, :title, :path

  def perform(user_id, url, title, path = nil)
    # public_id concatenates the url, so a blank one is a TypeError on every
    # one of the 25 retries. Nothing here can succeed without it.
    return if url.blank?

    @user = User.find(user_id)
    @url = url
    @title = title
    @path = path

    embed = find_embed
    entry = create_webpage_entry
    if embed.present?
      entry.update(
        content: embed.data.safe_dig("snippet", "description"),
        title: embed.data.safe_dig("snippet", "title"),
        author: embed.data.safe_dig("snippet", "channelTitle"),
        embed_duration: embed.duration_in_seconds
      )
    end

    # A retry that still cannot parse produces nothing new to crawl, and this
    # runs about two dozen times over three weeks for one unreadable page.
    if entry.previously_new_record? || parsed_result
      ImageSaver.perform_async(entry.id)
      FaviconCrawler::Finder.perform_async(host)
    end

    # Not when the embed answered: the extractor has nothing to say about a
    # watch page, but the entry is already filled in — nothing is missing.
    if parsed_result.nil? && embed.blank?
      raise MissingPage.new("Missing page, retrying", entry)
    end

    entry
  end

  def find_embed
    match = IframeEmbed::Youtube.recognize_url?(url)
    return if match.blank?
    embed = Embed.youtube_video.where(provider_id: match[1]).take
    if embed.blank?
      HarvestEmbeds::Download.new.perform([match[1]])
      embed = Embed.youtube_video.where(provider_id: match[1]).take
    end
    embed
  rescue
    nil
  end

  def create_webpage_entry
    user.subscriptions.create_with(kind: Subscription.kinds[:generated]).find_or_create_by!(feed: pages_feed)
    attributes = build_entry
    entry = pages_feed.entries.create_with(attributes).find_or_create_by!(public_id: public_id)
    unless entry.previously_new_record?
      # published falls back to Time.now whenever the parse failed, and the
      # Pages list is sorted by it — so a retry that still cannot read the page
      # would float it back to the top. Only the first save sets it.
      entry.update(attributes.except(:published))
    end
    entry
  end

  def feed_url
    self.class.feed_url_for(user)
  end

  def self.feed_url_for(user)
    hash = Digest::SHA1.hexdigest(user.page_token + user.id.to_s)
    URI::HTTP.build(
      host: ENV["PAGES_DOMAIN"],
      path: "/#{hash}"
    ).to_s
  end

  def self.public_id_for(user, url)
    Digest::SHA1.hexdigest(feed_url_for(user) + url)
  end

  def parsed_result
    return @parsed_result if defined?(@parsed_result)

    @parsed_result = begin
      if path
        MercuryParser.parse(url, html: File.read(path))
      else
        MercuryParser.parse(url)
      end
    rescue
      nil
    end
  end

  def host
    URI(url).host
  rescue
    url
  end

  def public_id
    self.class.public_id_for(user, url)
  end

  def pages_feed
    @pages_feed ||= user.feeds.pages.take || Feed.create_with(build_feed).find_or_create_by!(feed_url: feed_url)
  end

  def build_feed
    {
      title: "Pages",
      feed_url: feed_url,
      site_url: URI::HTTP.build(host: ENV["PAGES_DOMAIN"]).to_s,
      protected: true,
      host: ENV["PAGES_DOMAIN"],
      feed_type: :pages
    }
  end

  def build_entry
    data = {}
    if match = IframeEmbed::Youtube.recognize_url?(url)
      data[:youtube_video_id] = match[1]
    end
    {
      author: parsed_result&.author,
      content: parsed_result&.content,
      title: parsed_result&.title || title&.sub("Sending to Feedbin: ", "")&.strip,
      url: url,
      published: parsed_result&.published || Time.now,
      public_id: public_id,
      skip_recent_post_check: true,
      data: data
    }
  end
end
