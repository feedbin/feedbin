module Api
  module V3
    # One payment the website's Payment History lists: a card charge on the
    # web (BillingEvent), an App Store renewal (AppStoreNotification) or an
    # old in-app purchase (InAppPurchase).
    class PaymentSerializer
      SELLER_NAME = "Feedbin, Inc."

      # invoice_lines: the card charges' invoice items, from
      # BillingEvent.invoice_lines_for.
      def initialize(purchase, receipt_host:, invoice_lines: {})
        @purchase = purchase
        @receipt_host = receipt_host
        @invoice_lines = invoice_lines
      end

      def to_h
        {
          object: "payment",
          id: "#{kind}_#{@purchase.id}",
          source: (kind == "card") ? "web" : "apple",
          paid_at: @purchase.purchase_date.utc.iso8601,
          price: price,
          period: @purchase.receipt_description.to_s.downcase.presence_in(%w[monthly yearly]),
          receipt_url: receipt_url,
          receipt: receipt
        }
      end

      private

      # What the website's receipt for it says, for an app to draw its own.
      def receipt
        {
          number: receipt_number,
          description: description,
          seller: {name: SELLER_NAME, address: ApplicationController.helpers.business_address(:text).presence}
        }
      end

      def receipt_number
        case @purchase
        when BillingEvent then @purchase.receipt_number
        when AppStoreNotification then @purchase.notification_id
        else @purchase.transaction_id
        end
      end

      def description
        case @purchase
        when BillingEvent then @purchase.receipt_item_description(@invoice_lines[@purchase.event_object["invoice"]])
        else @purchase.receipt_description.presence
        end
      end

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
