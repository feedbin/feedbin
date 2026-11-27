module Api
  module V3
    module Account
      # What the account has paid, newest first, as the website's Payment
      # History lists it, each with the address of its receipt there.
      class PaymentsController < ApiController
        before_action -> { doorkeeper_authorize! :account }

        def index
          data = @user.purchases.map { PaymentSerializer.new(it, receipt_host: receipt_host).to_h }
          return unless stale?(etag: digest(data))
          render_list(data)
        end

        private

        # Receipts are the website's: the API's host without its api. prefix.
        def receipt_host
          request.host.delete_prefix("api.")
        end

        # A lapsed account can still see what it paid.
        def lapsed_account_allowed?
          true
        end
      end
    end
  end
end
