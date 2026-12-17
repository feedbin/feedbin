# Queues stored objects for deletion once no images row references them. The
# 15-minute delay callers schedule this with is what replaces a lock: any
# crawl about to reference one of these paths has long since written its row.
#
# The paths go into a set that SweepStoredImages::Drain works through at a
# fixed pace, so the daily entry deletion doesn't send B2 more delete requests
# than it will take.
class SweepStoredImages
  include Sidekiq::Worker
  sidekiq_options queue: :utility

  SET_NAME = "#{name}-paths"

  def self.enqueue(storage_paths)
    paths = [*storage_paths].compact.uniq
    return if paths.empty?
    Sidekiq.redis { it.call("SADD", SET_NAME, paths) }
  end

  def perform(storage_paths)
    self.class.enqueue(storage_paths)
  end
end
