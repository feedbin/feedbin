require "test_helper"

class TrialSendExpirationTest < ActiveSupport::TestCase
  test "should send expiration notice" do
    user = users(:ann)
    assert_difference "ActionMailer::Base.deliveries.count", +1 do
      TrialSendExpiration.new.perform(user.id)
    end
  end

  test "should not send expiration notice" do
    user = users(:ann)
    user.subscriptions.destroy_all
    assert_no_difference "ActionMailer::Base.deliveries.count", +1 do
      TrialSendExpiration.new.perform(user.id)
    end
  end

  # Signup doesn't check an address's form, and Postmark refuses one without
  # an @. Retrying can't change that.
  test "an address Postmark refuses is passed over" do
    user = users(:ann)
    refused = Object.new
    def refused.deliver = raise(Postmark::InvalidEmailRequestError.new(300, "Illegal email address", {}))

    UserMailer.stub(:trial_expiration, refused) do
      assert_nothing_raised { TrialSendExpiration.new.perform(user.id) }
    end
  end
end
