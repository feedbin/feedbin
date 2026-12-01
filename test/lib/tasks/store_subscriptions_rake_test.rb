require "test_helper"
require "rake"

# The backfill runs once, on production, with no rehearsal but this.
class StoreSubscriptionsRakeTest < ActiveSupport::TestCase
  include StoreSubscriptionHelper

  Apple = Struct.new(:accepts) do
    def accepted? = accepts
    def subscription_state(_id) = nil
  end

  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("store_subscriptions:backfill")
    start_stripe
    @user = users(:ann)
    @user.update_columns(plan_id: plans(:app_subscription).id, suspended: false)
    notify @user.id, "DID_RENEW", id: "1000", expires: 3.months.ago
  end

  teardown do
    StripeMock.stop
    ENV.delete("APPLY")
  end

  test "the backfill makes the subscriptions and says who would lapse, and lapses nobody until told to apply" do
    output = backfill

    assert_includes output, "created: 1"
    assert_includes output, "would lapse (1): #{@user.id}"
    assert_includes output, "account #{@user.id}; plan app-subscription; last heard DID_RENEW"
    assert StoreSubscription.sole.expired?
    assert_not @user.reload.suspended

    ENV["APPLY"] = "1"
    assert_includes backfill, "lapsed (1): #{@user.id}"
    assert @user.reload.suspended
  end

  test "the backfill makes nothing when Apple refuses the key" do
    assert_raises(SystemExit) { backfill(accepts: false) }

    assert_equal 0, StoreSubscription.count
    assert_not @user.reload.suspended
  end

  private

  def backfill(accepts: true)
    task = Rake::Task["store_subscriptions:backfill"]
    task.reenable
    output, _errors = capture_io do
      AppStore::Api.stub(:configured?, true) do
        AppStore::Api.stub(:new, Apple.new(accepts)) { task.invoke }
      end
    end
    output
  end
end
