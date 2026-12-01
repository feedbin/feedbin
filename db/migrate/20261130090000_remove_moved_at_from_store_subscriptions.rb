# A subscription is no longer moved between accounts by the API: an app names
# the account it pays for and offers to switch to it, and support moves one.
# The column came with store_subscriptions on this branch and was never read
# in production.
class RemoveMovedAtFromStoreSubscriptions < ActiveRecord::Migration[8.1]
  def change
    safety_assured { remove_column :store_subscriptions, :moved_at, :datetime }
  end
end
