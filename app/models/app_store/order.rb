# An App Store order, by the ID on the receipt Apple emails a customer (such as
# MK5TTTVWJH): what it bought, and the Feedbin accounts it pays for. The ID
# doesn't say which app it bought from, so Apple is asked as each of
# Feedbin's apps in turn.
module AppStore
  class Order
    attr_reader :id, :transactions

    def self.find(id)
      id = id.to_s.strip.upcase
      transactions = Feedbin::Application.config.app_store_bundle_ids.lazy
        .map { Api.new(bundle_id: _1).order_transactions(id) }
        .find(&:present?)
      new(id, transactions || [])
    end

    def initialize(id, transactions)
      @id = id
      @transactions = transactions
    end

    def found?
      transactions.any?
    end

    def original_transaction_ids
      transactions.filter_map { _1["originalTransactionId"] }.uniq
    end

    # The accounts holding its subscriptions or, for one this server never
    # recorded, the account whose token the purchase carried.
    def users
      held = User.where(id: StoreSubscription.where(store: :apple, external_id: original_transaction_ids).select(:user_id))
      return held if held.exists?
      tokens = transactions.filter_map { _1["appAccountToken"] }
      User.where(id: AuthenticationToken.app.where(uuid: tokens).select(:user_id))
    end

    def deleted_users
      return DeletedUser.none if original_transaction_ids.empty?
      original_transaction_ids.map { DeletedUser.holding(:apple, _1) }.reduce(:or)
    end
  end
end
