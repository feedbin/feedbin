module Api
  module V3
    module FixableFeeds
      # Replace All, as the web's: every fixable feed not ignored moves to the first feed found at its site, in the
      # background. They are `ignored` at once, so they leave Fix Feeds, and leave the list altogether as each is
      # replaced; one that can't be stays ignored.
      class BulkReplacementsController < ApiController
        def create
          list = FixableFeedList.new(@user)
          list.subscriptions.select(&:fix_suggestion_present?).each do |subscription|
            subscription.fix_suggestion_none!
            FeedReplacer.perform_async(@user.id, subscription.id)
          end
          render json: {object: "list", data: list.subscriptions.map { FixableFeedSerializer.new(it).to_h }}, status: :accepted
        end
      end
    end
  end
end
