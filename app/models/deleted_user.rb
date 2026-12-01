class DeletedUser < ApplicationRecord
  def self.search(query)
    where("email like ?", "%#{query}%")
  end

  scope :holding, ->(store, external_id) { where("store_subscriptions @> ?", [{store: store, external_id: external_id}].to_json) }

  # Says once, to the address the account had, that a store still charges for it.
  def store_still_billing(store)
    return if store_billing_notified_at
    update!(store_billing_notified_at: Time.current)
    UserMailer.store_still_billing(email, store.to_s).deliver_later
  end

  # What Apple said of the account's subscriptions, before and since it closed.
  # An account closed before its id was kept has only those of the subscriptions noted on it.
  def app_store_notifications
    noted = AppStoreNotification.where(original_transaction_id: store_subscriptions.map { _1["external_id"] })
    original_user_id ? AppStoreNotification.where(user_id: original_user_id).or(noted) : noted
  end

  def stripe_url
    "https://manage.stripe.com/customers/#{customer_id}"
  end

  def deleted?
    true
  end
end
