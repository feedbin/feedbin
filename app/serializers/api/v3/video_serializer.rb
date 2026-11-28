module Api
  module V3
    # channel and channel_image may be nil.
    class VideoSerializer
      POSTER_SIZES = %w[maxres standard high medium default].freeze
      WATCH_URL = Addressable::Template.new("https://youtu.be/{id}")

      def initialize(video, channel: nil, channel_image: nil)
        @video = video
        @channel = channel
        @channel_image = channel_image
      end

      def to_h
        {
          object: "video",
          provider: "youtube",
          id: @video.provider_id,
          url: WATCH_URL.expand(id: @video.provider_id).to_s,
          title: @video.data.safe_dig("snippet", "title"),
          duration_in_seconds: @video.duration_in_seconds,
          live: @video.live_broadcast_content || "none",
          scheduled_start_at: @video.scheduled_time&.utc&.iso8601,
          poster: poster,
          channel: channel,
          chapters: chapters
        }
      end

      private

      def poster
        thumbnails = @video.data.safe_dig("snippet", "thumbnails") || {}
        size = POSTER_SIZES.find { thumbnails.dig(it, "url").present? } or return nil
        thumbnail = thumbnails[size]
        {url: thumbnail["url"], width: thumbnail["width"], height: thumbnail["height"]}
      end

      def channel
        return nil unless @channel
        {
          id: @channel.provider_id,
          title: @channel.data.safe_dig("snippet", "title"),
          icon: @channel_image && ImageSerializer.new(@channel_image).to_h
        }
      end

      def chapters
        @video.chapters.map do
          {start_in_seconds: it[:seconds], title: it[:title], duration_in_seconds: it[:duration]}
        end
      end
    end
  end
end
