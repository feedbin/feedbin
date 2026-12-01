module Api
  module V3
    # One payment the website's Payment History lists: a card charge on the
    # web (BillingEvent), an App Store renewal (AppStoreNotification) or an
    # old in-app purchase (InAppPurchase).
    class PaymentSerializer
      def initialize(purchase, receipt_host:)
        @purchase = purchase
        @receipt_host = receipt_host
      end

      def to_h
        {
          object: "payment",
          id: "#{kind}_#{@purchase.id}",
          source: (kind == "card") ? "web" : "apple",
          paid_at: @purchase.purchase_date.utc.iso8601,
          price: price,
          period: @purchase.receipt_description.to_s.downcase.presence_in(%w[monthly yearly]),
          receipt_url: receipt_url
        }
      end

      private

      # None for an App Store payment from before Apple sent prices, of a product whose price isn't kept here.
      def price
        amount = @purchase.receipt_amount
        amount && {amount: format("%.2f", amount), currency: @purchase.currency}
      end

      def kind
        case @purchase
        when BillingEvent then "card"
        when AppStoreNotification then "app_store"
        else "in_app"
        end
      end

      def receipt_url
        helpers = Rails.application.routes.url_helpers
        options = {host: @receipt_host, protocol: "https"}
        case @purchase
        when BillingEvent then helpers.billing_event_url(@purchase, **options)
        when AppStoreNotification then helpers.app_store_notification_url(@purchase, **options)
        else helpers.in_app_purchase_url(@purchase, **options)
        end
      end
    end
  end
end
