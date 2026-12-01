module Api
  module V3
    class AccountController < ApiController
      before_action -> { doorkeeper_authorize! :account }

      def show
        render json: AccountSerializer.new(@user, web_host: request.domain).to_h
      end

      def update
        receipt_info = optional_string("receipt_info").presence if body.key?("receipt_info")
        SettingsPatch.new(@user, object("settings")).apply if body["settings"]
        # The web's Receipt Info, which its receipts print under the account.
        @user.update!(receipt_info:) if body.key?("receipt_info")
        render json: AccountSerializer.new(@user, web_host: request.domain).to_h
      end

      def destroy
        UserDeleter.perform_async(@user.id)
        @token.revoke
        head :no_content
      end

      private

      # A suspended account must still be able to see why, or leave.
      def lapsed_account_allowed?
        %w[show destroy].include?(action_name)
      end
    end
  end
end
