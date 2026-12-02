module Api
  module V3
    # Preload Feed::ICON_PRELOADS and :touch_icon_image_record to avoid N+1s.
    # candidate: fields beyond the feed's own. {subscription_id:, daily_entry_counts:} from Find feeds;
    # {daily_entry_counts:} from GET /feeds and GET /feeds/{id} with expand=daily_entry_counts.
    class FeedSerializer
      EXPANSIONS = %w[daily_entry_counts].freeze

      def initialize(feed, candidate: nil)
        @feed = feed
        @candidate = candidate
      end

      def to_h
        hash = {
          object: "feed",
          id: @feed.id,
          title: @feed.title.presence,
          description: @feed.feed_description&.to_plain_text.presence,
          kind: kind,
          feed_url: @feed.feed_url,
          site_url: @feed.site_url.presence,
          hostname: @feed.hostname,
          images: {
            favicon: image(@feed.favicon_image_record),
            touch_icon: image(@feed.touch_icon_image_record),
            icon: image(@feed.icon_image_record || @feed.channel_image_record)
          },
          health: self.class.health(@feed),
          channel_id: @feed.channel_id
        }
        hash.merge!(@candidate) if @candidate
        hash
      end

      # The feed's crawl status; erroring is a feed Feedbin found others for at its site (Feed#fixable?).
      def self.health(feed)
        status = if !feed.crawl_error?
          "ok"
        elsif feed.dead?
          "dead"
        else
          "erroring"
        end
        {
          status: status,
          reason: status == "ok" ? nil : CrawlingError.reason(feed.crawl_data.last_error.safe_dig("class")),
          last_published_at: feed.last_published_entry&.utc&.iso8601,
          message: status == "ok" ? nil : feed.crawl_error_message
        }
      end

      private

      def kind
        @feed.newsletter? ? "newsletter" : @feed.pages? ? "pages" : "xml"
      end


      def image(record)
        record && ImageSerializer.new(record).to_h
      end
    end
  end
end
