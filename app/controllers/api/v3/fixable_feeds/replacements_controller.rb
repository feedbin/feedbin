module Api
  module V3
    module FixableFeeds
      # Replace Feed: the subscription moves to one of the feeds found at its site, `suggestion_id` or the first, with
      # its tags and the actions that name it, as the web's FeedReplacer does. Done while the request waits (the
      # suggestion is fetched once, as Find feeds fetches a site), so the answer is the subscription on its new feed:
      # another subscription's id when the user already had that feed. A suggestion that can't be fetched leaves
      # everything as it was.
      class ReplacementsController < ApiController
        include BodyFields

        FETCH_ERRORS = [Feedkit::Error, HTTP::Error, Addressable::URI::InvalidURIError].freeze

        def create
          subscription = FixableFeedList.new(@user).find(params[:fixable_feed_id])
          old_feed_id = subscription.feed_id
          fix_status = subscription.fix_status
          replaced = begin
            FeedReplacer.new.perform(@user.id, subscription.id, suggestion(subscription).id)
          rescue *FETCH_ERRORS
            nil
          end

          if replaced.nil? || replaced.feed_id == old_feed_id
            # FeedReplacer ignores a suggestion that turns out to be the same feed; the user can try another.
            Subscription.where(id: subscription.id).update_all(fix_status: Subscription.fix_statuses[fix_status])
            return render_problem :unprocessable_content, "replacement_failed",
              title: "Replacement failed",
              detail: "Feedbin couldn’t download that feed. Try another, or try again later."
          end

          render json: serialize(replaced.reload)
        end

        private

        def suggestion(subscription)
          found = subscription.feed.discovered_feeds.sort_by(&:created_at)
          return found.first if body["suggestion_id"].nil?
          found.find { it.id == body["suggestion_id"] } or raise invalid("suggestion_id", "invalid_value", "suggestion_id must be one of the feed's suggestions.")
        end

        def serialize(subscription)
          tags = SubscriptionList.new(@user).tags_by_feed_id.fetch(subscription.feed_id, [])
          feed = FeedSerializer.new(subscription.feed).to_h
          SubscriptionSerializer.new(subscription, tags: tags, feed: feed, expand: ["feed"]).to_h
        end
      end
    end
  end
end
