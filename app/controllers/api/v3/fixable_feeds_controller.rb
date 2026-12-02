module Api
  module V3
    class FixableFeedsController < ApiController
      def index
        data = list.subscriptions.map { FixableFeedSerializer.new(it).to_h }
        return unless stale?(etag: digest(data))
        render_list(data)
      end

      # Ignore, as the web's: the subscription keeps its feed and leaves Fix Feeds.
      def destroy
        list.find(params[:id]).fix_suggestion_ignored!
        head :no_content
      end

      private

      def list
        @list ||= FixableFeedList.new(@user)
      end
    end
  end
end
