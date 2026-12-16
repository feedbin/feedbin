class UserDeleter
  include Sidekiq::Worker
  sidekiq_options queue: :default_critical

  # Takes and ignores a second argument: jobs enqueued before refunds were
  # removed carry one, and must still close the account.
  def perform(user_id, *)
    @user = User.find(user_id)
    # Render the export while the associations still exist, but deliver it
    # after the account is gone: the user has already been signed out and told
    # the account is closed, so a mail failure must not leave the record — and
    # the Stripe subscription cancelled in before_destroy — alive.
    email = @user.email
    opml = subscriptions_opml
    stores = @user.store_subscriptions.select(&:renews?).map(&:store).uniq
    @user.destroy
    email_subscriptions(email, opml, stores)
  end

  def subscriptions_opml
    tags = @user.feed_tags
    feeds = @user.feeds.xml.where.not(id: @user.taggings.select(:feed_id))
    titles = @user.subscriptions.pluck(:feed_id, :title).each_with_object({}) { |(feed_id, title), hash|
      hash[feed_id] = title
    }
    SubscriptionsController.render(:index, assigns: {user: @user, tags: tags, feeds: feeds, titles: titles}, layout: nil)
  end

  # InactiveRecipientError is one of several siblings under ApiInputError, all
  # of which mean the address is permanently undeliverable.
  def email_subscriptions(email, opml, stores)
    UserMailer.account_closed(email, opml, stores).deliver_now
  rescue Net::SMTPSyntaxError, Postmark::ApiInputError
  end
end
