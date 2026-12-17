require "test_helper"

class SweepStoredImagesTest < ActiveSupport::TestCase
  setup do
    flush_redis
    @url = "http://example.com/shared.jpg"
  end

  def sweep(paths)
    SweepStoredImages.new.perform(paths)
    SweepStoredImages::Drain.new.perform
  end

  def stub_batch_delete
    stub_request(:post, "https://test-account.storage.example.com/images-test/?delete")
      .to_return(status: 200, body: "<DeleteResult/>", headers: {content_type: "application/xml"})
  end

  def seed_row(provider_id:, url: @url, provider: :entry_preview)
    create_image_row(provider: provider, provider_id: provider_id, url: url)
  end

  def seed_icon_row(storage_path)
    create_image_row(
      provider: :feed_icon,
      provider_id: SecureRandom.hex,
      url: "http://example.com/favicon.ico",
      variant: "32x32",
      original_fingerprint: SecureRandom.hex(16),
      storage_path: storage_path,
      width: 32, height: 32, bytesize: 500
    )
  end

  test "deletes an object nothing references any more" do
    with_env("UNIFIED_BUCKET_IMAGES" => "images-test") do
      stub_batch_delete
      orphan = Image.content_storage_path_for(SecureRandom.hex(16), "32x32", "png")

      sweep([orphan])

      assert_requested :post, "https://test-account.storage.example.com/images-test/?delete", times: 1 do |request|
        request.body.include?(orphan)
      end
    end
  end

  # Two hosts can serve byte-identical icons. Replacing one host's icon must
  # not delete the object the other host is still pointing at.
  test "keeps an object another row still references" do
    with_env("UNIFIED_BUCKET_IMAGES" => "images-test") do
      batch = stub_batch_delete
      shared = Image.content_storage_path_for(SecureRandom.hex(16), "32x32", "png")
      seed_icon_row(shared)

      sweep([shared])

      assert_not_requested batch
    end
  end

  test "does nothing with no paths" do
    with_env("UNIFIED_BUCKET_IMAGES" => "images-test") do
      batch = stub_batch_delete
      sweep([])
      assert_not_requested batch
    end
  end

  # Anything that re-referenced the path during the 15-minute deferral
  # keeps its object -- the interleaving the deferral replaces locks for.
  test "leaves a path that was re-referenced after the rows were deleted" do
    with_env("UNIFIED_BUCKET_IMAGES" => "images-test") do
      batch = stub_batch_delete
      row = seed_row(provider_id: 1)
      path = row.storage_path
      row.delete

      seed_row(provider_id: 2)

      sweep([path])

      assert_not_requested batch
    end
  end

  test "deletes orphaned objects in one batched call" do
    with_env("UNIFIED_BUCKET_IMAGES" => "images-test") do
      one = Image.storage_path_for(@url, "542x304")
      two = Image.storage_path_for("http://example.com/other.jpg", "542x304")
      batch = stub_batch_delete

      sweep([one, two])

      assert_requested batch, times: 1
      assert_requested :post, "https://test-account.storage.example.com/images-test/?delete", times: 1 do |request|
        request.body.include?(one) && request.body.include?(two)
      end
    end
  end

  test "a run deletes a fixed number of paths and leaves the rest queued" do
    with_env("UNIFIED_BUCKET_IMAGES" => "images-test") do
      batch = stub_batch_delete
      per_run = SweepStoredImages::Drain::PATHS_PER_RUN
      paths = (per_run + 5).times.map { Image.content_storage_path_for(SecureRandom.hex(16), "32x32", "png") }

      sweep(paths)

      assert_requested batch, times: per_run / SweepStoredImages::Drain::PATHS_PER_REQUEST
      assert_equal 5, Sidekiq.redis { it.call("SCARD", SweepStoredImages::SET_NAME) }
    end
  end

  # B2 answers SlowDown when it gets too many requests. The paths wait in the
  # set for a later run instead of the job raising.
  test "a throttled delete leaves its paths queued" do
    with_env("UNIFIED_BUCKET_IMAGES" => "images-test") do
      stub_request(:post, "https://test-account.storage.example.com/images-test/?delete")
        .to_return(status: 503, body: "<Error><Code>SlowDown</Code></Error>", headers: {content_type: "application/xml"})
        .then.to_return(status: 200, body: "<DeleteResult/>", headers: {content_type: "application/xml"})
      path = Image.content_storage_path_for(SecureRandom.hex(16), "32x32", "png")

      assert_nothing_raised { sweep([path]) }

      SweepStoredImages::Drain.new.perform
      assert_requested :post, "https://test-account.storage.example.com/images-test/?delete", times: 2 do |request|
        request.body.include?(path)
      end
    end
  end

  # Two URLs serving identical bytes are one stored object. Refcounting by url
  # would delete it while the other row still points at it.
  test "keeps an object shared by two different urls until the last row goes" do
    with_env("UNIFIED_BUCKET_IMAGES" => "images-test") do
      shared_path = Image.storage_path_for(@url, "542x304")
      one = seed_row(provider_id: 1)
      two = Image.create!(
        provider: :entry_preview, provider_id: "2", feed_id: 9,
        url: "http://example.com/a-different-url.jpg",
        variant: "542x304", image_fingerprint: one.image_fingerprint,
 original_fingerprint: SecureRandom.hex(16),
        storage_path: shared_path,
        width: 542, height: 304, bytesize: 12_345, placeholder_color: "aabbcc"
      )
      batch = stub_batch_delete

      one.delete
      sweep([shared_path])
      assert_not_requested batch

      two.delete
      sweep([shared_path])
      assert_requested :post, "https://test-account.storage.example.com/images-test/?delete", times: 1 do |request|
        request.body.include?(shared_path)
      end
    end
  end
end
