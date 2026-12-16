require "test_helper"

class UserDeleterTest < ActiveSupport::TestCase
  include StoreSubscriptionHelper

  test "should delete user" do
    StripeMock.start
    user = users(:ben)
    UserDeleter.new.perform(user.id)
    assert_raise ActiveRecord::RecordNotFound do
      User.find(user.id)
    end
    StripeMock.stop
  end

  test "should send cancelation email" do
    StripeMock.start
    user = users(:ben)
    assert_difference "ActionMailer::Base.deliveries.size", +1 do
      UserDeleter.new.perform(user.id)
    end
    StripeMock.stop
  end

  test "should delete user when the account closed email is permanently rejected" do
    StripeMock.start
    user = users(:ben)

    rejected = ->(_user_id, _opml, _stores) {
      raise Postmark::InvalidEmailRequestError.new(300, "", {"Message" => "Error parsing 'To': Illegal email address 'pricing'."})
    }

    UserMailer.stub :account_closed, rejected do
      UserDeleter.new.perform(user.id)
    end

    assert_nil User.find_by(id: user.id), "the account must be deleted even when it cannot be emailed"
    StripeMock.stop
  end

  test "an account whose store subscription was cancelled already isn't told it will keep being charged" do
    start_stripe
    user = users(:ben)
    StoreSubscription.record(apple_state(renewal: {autoRenewStatus: 0}), user: user)

    UserDeleter.new.perform(user.id)

    assert_not_includes ActionMailer::Base.deliveries.last.text_part.body.to_s, "keep being charged"
  ensure
    StripeMock.stop
  end

  test "an account whose store is still trying to collect is told only its owner can cancel" do
    start_stripe
    user = users(:ben)
    StoreSubscription.record(apple_state(expires: 1.day.ago, renewal: {isInBillingRetryPeriod: true}), user: user)

    UserDeleter.new.perform(user.id)

    assert_includes ActionMailer::Base.deliveries.last.text_part.body.to_s, "https://apps.apple.com/account/subscriptions"
  ensure
    StripeMock.stop
  end

  test "an account a store still bills is told that only its owner can cancel" do
    mail = UserMailer.account_closed("ann@example.com", "<opml/>", ["apple"])

    assert_includes mail.text_part.body.to_s, "https://apps.apple.com/account/subscriptions"
    assert_not_includes mail.text_part.body.to_s, "canceled your subscription"
    assert_includes UserMailer.account_closed("ann@example.com", "<opml/>").text_part.body.to_s, "canceled your subscription"
  end
end
