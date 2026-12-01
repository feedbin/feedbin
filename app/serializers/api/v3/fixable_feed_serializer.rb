module Api
  module V3
    # A subscription whose feed can't be downloaded, with the feeds found at its site that can replace it.
    # Preload feed: :discovered_feeds.
    class FixableFeedSerializer
      def initialize(subscription)
        @subscription = subscription
        @feed = subscription.feed
      end

      def to_h
        {
          object: "fixable_feed",
          id: @subscription.id,
          feed_id: @feed.id,
          title: @subscription.title.presence || @feed.hostname || "Untitled",
          feed_url: @feed.feed_url,
          site_url: @feed.site_url.presence,
          health: FeedSerializer.health(@feed),
          ignored: !@subscription.fix_suggestion_present?,
          suggestions: @feed.discovered_feeds.sort_by(&:created_at).map do |found|
            {id: found.id, title: found.title, feed_url: found.feed_url, site_url: found.site_url}
          end
        }
      end
    end
  end
end
