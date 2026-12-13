require "test_helper"

class PodcastSubscriptionTest < ActiveSupport::TestCase

  test "should not filter if empty" do
    podcast_subscription = podcast_subscriptions(:ben_daring_fireball)
    refute podcast_subscription.filtered?("subject")
  end

  test "should filter excluded term" do
    podcast_subscription = podcast_subscriptions(:ben_daring_fireball)
    podcast_subscription.download_filter_exclude!
    podcast_subscription.update(download_filter: "filter me, other")
    assert podcast_subscription.filtered?("filter me")
    refute podcast_subscription.filtered?("not me")
  end

  test "should not filter included term" do
    podcast_subscription = podcast_subscriptions(:ben_daring_fireball)
    podcast_subscription.download_filter_include!
    podcast_subscription.update(download_filter: "filter me, other")
    refute podcast_subscription.filtered?("filter me")
    assert podcast_subscription.filtered?("not a match")
  end

  # A new episode joins the queue server side; without the subscription's
  # playlist it landed in the plain queue, and the apps' sync then pulled a
  # downloaded episode back out of the playlist the show is assigned to.
  test "a new episode is queued into the subscription's playlist" do
    subscription = podcast_subscriptions(:ben_daring_fireball)
    playlist = subscription.user.playlists.create!(title: "Commute")
    subscription.update!(playlist: playlist)

    entry = subscription.feed.entries.create!(
      title: "Episode",
      url: "http://example.com/ep",
      public_id: SecureRandom.hex,
      entry_id: SecureRandom.hex,
      data: {"enclosure_url" => "http://example.com/ep.mp3", "enclosure_type" => "audio/mpeg"}
    )
    entry.send(:mark_as_unplayed)

    queued = subscription.user.queued_entries.find_by!(entry: entry)
    assert_equal playlist.id, queued.playlist_id
  end
end
