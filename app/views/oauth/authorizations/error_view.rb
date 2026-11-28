module Oauth
  module Authorizations
    # Doorkeeper's error page, for a request no app can be answered for.
    class ErrorView < ApplicationView
      def initialize(error_response:)
        @error_response = error_response
      end

      def view_template
        render PageComponent.new do |page|
          page.card do
            h1(class: "font-bold text-lg mb-4") { "This app can’t connect to Feedbin" }
            p(class: "text-500") { @error_response.body[:error_description] }
          end
        end
      end
    end
  end
end
