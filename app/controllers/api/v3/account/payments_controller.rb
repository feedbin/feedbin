module Api
  module V3
    module Account
      # What the account has paid, newest first, as the website's Payment
      # History lists it, each with the address of its receipt there and what
      # that receipt says.
      class PaymentsController < ApiController
        before_action -> { doorkeeper_authorize! :account }

        def index
          purchases = @user.purchases
          invoice_lines = @user.billing_events.invoice_lines_for(purchases.grep(BillingEvent))
          data = purchases.map { PaymentSerializer.new(it, receipt_host:, invoice_lines:).to_h }
          return unless stale?(etag: digest(data))
          render_list(data)
        end

        private

        # Receipts are the website's: the API's domain without its api subdomain.
        def receipt_host
          request.domain
        end

        # A lapsed account can still see what it paid.
        def lapsed_account_allowed?
          true
        end
      end
    end
  end
end
