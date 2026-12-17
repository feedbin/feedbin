class SweepStoredImages
  # Deletes a fixed number of queued objects each run, every minute from the
  # clock.
  class Drain
    include Sidekiq::Worker
    sidekiq_options queue: :utility, retry: false

    # S3 takes at most 1,000 keys a DeleteObjects request. B2 documents no
    # limit of its own, but has accepted batches this size.
    PATHS_PER_REQUEST = 999
    # Two requests a minute works through the ~360k objects the daily entry
    # deletion frees in about three hours.
    PATHS_PER_RUN = PATHS_PER_REQUEST * 2

    def perform
      paths = Sidekiq.redis { it.call("SPOP", SET_NAME, PATHS_PER_RUN) }
      return if paths.empty?

      # Every provider counts: an icon row and an entry row can share one
      # stored object.
      surviving = Image.where(storage_path: paths).distinct.pluck(:storage_path)

      delete_objects(paths - surviving)
    end

    private

    def delete_objects(paths)
      return if paths.empty?
      return unless Image.storage_configured?

      client = Image.storage_client
      paths.each_slice(PATHS_PER_REQUEST).with_index do |slice, index|
        client.delete_multiple_objects(Image.bucket, slice, {quiet: true})
        Librato.increment("image.gc_objects", by: slice.size)
      rescue Excon::Error::ServiceUnavailable, Excon::Error::TooManyRequests
        # Throttled: what's left waits for a later run.
        SweepStoredImages.enqueue(paths.drop(index * PATHS_PER_REQUEST))
        Librato.increment("image.gc_throttled")
        break
      end
    end
  end
end
