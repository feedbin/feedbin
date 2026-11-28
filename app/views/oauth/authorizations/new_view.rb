module Oauth
  module Authorizations
    # Doorkeeper's authorize page: asks the account, signing it in first when
    # nobody is, to let the app in.
    class NewView < ApplicationView
      def initialize(pre_auth:, user:)
        @pre_auth = pre_auth
        @user = user
        @application = pre_auth.client.application
      end

      def view_template
        render PageComponent.new do |page|
          page.card do
            logo
            h1(class: "font-bold text-lg text-center mb-6") { "#{app_name} is requesting access to your account" }

            render partial("shared/flash", flash: view_context.flash)

            form_tag oauth_authorization_path, method: :post, novalidate: true, data: {controller: "oauth-form", action: "visual-viewport:change@window->oauth-form#reveal"} do
              hidden_fields
              @user ? signed_in_as : sign_in_fields
              button(type: "submit", class: "button flex w-full min-h-[44px]", data: {oauth_form_target: "submit"}) { "Authorize" }
            end

            if @user
              form_tag oauth_session_path, method: :delete, id: "oauth_switch_account" do
                hidden_fields
              end
            end
          end
          sign_up if !@user && Api::V3::Scopes.first_party?(@application)
        end
      end

      private

      def app_name
        @pre_auth.client.name
      end

      def logo
        logo_url = Api::V3::ApplicationProfile.for(@application).logo_url
        image_tag logo_url, alt: app_name, class: "block w-16 h-16 rounded-[14px] object-contain mx-auto mb-4" if logo_url
      end

      def hidden_fields
        hidden_field_tag :client_id, @pre_auth.client.uid, id: nil
        hidden_field_tag :redirect_uri, @pre_auth.redirect_uri, id: nil
        hidden_field_tag :state, @pre_auth.state, id: nil
        hidden_field_tag :response_type, @pre_auth.response_type, id: nil
        hidden_field_tag :response_mode, @pre_auth.response_mode, id: nil
        hidden_field_tag :scope, @pre_auth.scope, id: nil
        hidden_field_tag :code_challenge, @pre_auth.code_challenge, id: nil
        hidden_field_tag :code_challenge_method, @pre_auth.code_challenge_method, id: nil
      end

      def signed_in_as
        p class: "text-center mb-6" do
          plain "Signed in as "
          strong(class: "text-700 break-all") { @user.email }
          plain ". "
          button(type: "submit", form: "oauth_switch_account", class: "text-blue-600 whitespace-nowrap") { "Not you?" }
        end
      end

      def sign_in_fields
        div class: "mb-4" do
          render Form::TextInputComponent.new do |text|
            text.label_content do
              label(for: "email") { "Email" }
            end
            text.input do
              email_field_tag :email, view_context.flash[:email], class: "peer text-input !text-[16px] dark:[color-scheme:dark]", autocomplete: "username", autocapitalize: "off", autocorrect: "off", spellcheck: "false", enterkeyhint: "next", data: {action: "keydown.enter->oauth-form#next"}
            end
          end
        end
        div class: "mb-6" do
          render Form::TextInputComponent.new do |text|
            text.label_content do
              div class: "flex items-center" do
                label(for: "password") { "Password" }
                link_to "Forgot your password?", new_password_reset_path, class: "ml-auto text-sm"
              end
            end
            text.input do
              password_field_tag :password, nil, class: "text-input !text-[16px] dark:[color-scheme:dark]", autocomplete: "current-password", enterkeyhint: "go", data: {oauth_form_target: "password"}
            end
          end
        end
      end

      # The same request, taken to the sign-up page; its scope is worked out
      # there again.
      def sign_up
        registration_params = {
          client_id: @pre_auth.client.uid, redirect_uri: @pre_auth.redirect_uri, state: @pre_auth.state,
          response_type: @pre_auth.response_type, response_mode: @pre_auth.response_mode,
          code_challenge: @pre_auth.code_challenge, code_challenge_method: @pre_auth.code_challenge_method
        }.compact_blank
        p(class: "text-center text-500 mt-6") { "New to Feedbin?" }
        p(class: "text-center") { link_to "Create an account", new_oauth_registration_path(registration_params), class: "font-medium" }
      end
    end
  end
end
