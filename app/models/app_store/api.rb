# The App Store Server API, for the two things only Apple can say or do: a
# subscription's state now, and which account token it carries.
module AppStore
  class Api
    class Error < StandardError
      attr_reader :status

      def initialize(status, body)
        @status = status
        super("App Store Server API #{status}: #{body.to_s[0, 200]}")
      end
    end

    HOSTS = {
      "production" => "api.storekit.itunes.apple.com",
      "sandbox" => "api.storekit-sandbox.itunes.apple.com"
    }.freeze

    SUBSCRIPTION = Addressable::Template.new("https://{host}/inApps/v1/subscriptions/{transaction_id}")
    NOTIFICATION_HISTORY = Addressable::Template.new("https://{host}/inApps/v1/notifications/history{?paginationToken}")
    ORDER_LOOKUP = Addressable::Template.new("https://{host}/inApps/v1/lookup/{order_id}")
    APP_ACCOUNT_TOKEN = Addressable::Template.new("https://{host}/inApps/v1/transactions/{transaction_id}/appAccountToken")

    # APPLE_STORE_KEY is the key itself (the .p8 file's contents) or the
    # path to its file.
    def self.private_key
      key = ENV["APPLE_STORE_KEY"]
      key.include?("-----BEGIN") ? key : File.read(key)
    end

    def self.configured?
      %w[APPLE_STORE_KEY APPLE_STORE_KEY_ID APPLE_STORE_ISSUER_ID].all? { ENV[_1].present? }
    end

    def initialize(bundle_id:, environment: "production")
      @bundle_id = bundle_id
      @host = HOSTS.fetch(environment.to_s.downcase, HOSTS["production"])
    end

    # The subscription's state as Apple has it now, or nil when Apple doesn't
    # know the transaction in this environment.
    def subscription_state(original_transaction_id)
      response = client.get(url(SUBSCRIPTION, transaction_id: original_transaction_id))
      return nil if response.status.to_i == 404
      raise Error.new(response.status.to_i, response.body) unless response.status.success?

      last = Array(response.parse["data"]).flat_map { Array(_1["lastTransactions"]) }
        .find { _1["originalTransactionId"] == original_transaction_id }
      return nil unless last

      SubscriptionState.new(
        transaction: SignedPayload.read(last["signedTransactionInfo"]),
        renewal: last["signedRenewalInfo"] && SignedPayload.read(last["signedRenewalInfo"]),
        status: last["status"]
      )
    end

    # Every notification Apple sent, or tried to send, for the app between two
    # times, oldest first, as the signed payloads its webhook is posted. For a
    # server Apple can't reach (a development one), and for finding what a
    # webhook missed. Apple keeps 180 days of them.
    def notifications(since:, upto: Time.now)
      payloads = []
      token = nil
      loop do
        response = client.post(url(NOTIFICATION_HISTORY, paginationToken: token), json: {startDate: (since.to_f * 1000).to_i, endDate: (upto.to_f * 1000).to_i})
        raise Error.new(response.status.to_i, response.body) unless response.status.success?
        page = response.parse
        payloads.concat(Array(page["notificationHistory"]).filter_map { _1["signedPayload"] })
        token = page["paginationToken"]
        break unless page["hasMore"] && token
      end
      payloads
    end

    # The transactions an order paid for, as the receipt Apple emails a
    # customer names it (an order ID such as MK5TTTVWJH), or none when this app
    # has no such order. Apple keeps orders only in production.
    def order_transactions(order_id)
      response = client.get(url(ORDER_LOOKUP, order_id: order_id))
      return [] if [400, 404].include?(response.status.to_i)
      raise Error.new(response.status.to_i, response.body) unless response.status.success?
      body = response.parse
      return [] unless body["status"] == 0
      Array(body["signedTransactions"]).map { SignedPayload.read(_1) }
    end

    # Whether Apple takes the key: asks about a transaction that doesn't exist,
    # which a good key is told (404) and a bad one is refused for (401).
    def accepted?
      [200, 400, 404].include?(client.get(url(SUBSCRIPTION, transaction_id: 0)).status.to_i)
    end

    # Replaces the account token Apple stamps on the subscription's
    # transactions, so its notifications name the account that now holds it.
    def set_app_account_token(original_transaction_id, token)
      response = client.put(url(APP_ACCOUNT_TOKEN, transaction_id: original_transaction_id), json: {appAccountToken: token})
      raise Error.new(response.status.to_i, response.body) unless response.status.success?
      true
    end

    private

    def url(template, **values)
      template.expand(host: @host, **values).to_s
    end

    def client
      HTTP.timeout(write: 5, connect: 5, read: 10).auth("Bearer #{token}")
    end

    def token
      key = OpenSSL::PKey.read(self.class.private_key)
      now = Time.now.utc.to_i
      payload = {iss: ENV["APPLE_STORE_ISSUER_ID"], iat: now, exp: now + 300, aud: "appstoreconnect-v1", bid: @bundle_id}
      JWT.encode(payload, key, "ES256", {alg: "ES256", kid: ENV["APPLE_STORE_KEY_ID"], typ: "JWT"})
    end
  end
end
