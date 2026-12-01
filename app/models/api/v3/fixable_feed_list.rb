module Api
  module V3
    # The user's subscriptions to feeds Feedbin can't download but found others for at their sites (Feed#fixable?):
    # the web's Fix Feeds, with the ones the user ignored too, which the web still offers on a subscription's page.
    class FixableFeedList
      def initialize(user)
        @user = user
      end

      # By title. Feeds are narrowed in SQL to those erroring (Feed#crawl_error?) before any is loaded.
      def subscriptions
        @subscriptions ||= SubscriptionList.new(@user).subscriptions
          .joins(:feed)
          .where("(feeds.crawl_data->>'error_count')::integer > 23")
          .includes(feed: :discovered_feeds)
          .select { it.feed.fixable? }
          .sort_by { [it.title.to_s.downcase, it.id] }
      end

      def find(id)
        subscriptions.find { it.id == id.to_i } or raise ActiveRecord::RecordNotFound
      end
    end
  end
end
