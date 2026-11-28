module Oauth
  module Registrations
    # Creating an account from one of Feedbin's own apps.
    class NewView < ApplicationView
      def initialize(user:)
        @user = user
      end

      def view_template
        render PageComponent.new do |page|
          page.card do
            h1(class: "font-bold text-lg text-center mb-2") { "Create your Feedbin account" }
            p(class: "text-center text-500 mb-6") { "Free for #{Feedbin::Application.config.trial_days} days. No card needed." }

            if @user.errors.present?
              div(class: "alert alert-error") { "#{@user.errors.full_messages.join(". ")}." }
            end

            form_tag oauth_registration_path, method: :post, novalidate: true, data: {controller: "oauth-form", action: "visual-viewport:change@window->oauth-form#reveal"} do
              Oauth::BaseController::OAUTH_PARAMS.each do |name|
                hidden_field_tag name, params[name], id: nil if params[name].present?
              end
              fields
              button(type: "submit", class: "button flex w-full min-h-[44px]", data: {oauth_form_target: "submit"}) { "Create Account" }
            end

            p class: "text-center text-sm text-500 mt-6" do
              plain "By creating an account you agree to the "
              link_to "Privacy Policy", "/privacy-policy"
              plain "."
            end
          end
          p(class: "text-center text-500 mt-6") { "Already have an account?" }
          p(class: "text-center") { link_to "Sign In", oauth_authorization_path(params.permit(*Oauth::BaseController::OAUTH_PARAMS).to_h), class: "font-medium" }
        end
      end

      private

      def fields
        div class: "mb-4" do
          render Form::TextInputComponent.new do |text|
            text.label_content do
              label(for: "email") { "Email" }
            end
            text.input do
              email_field_tag :email, @user.email, class: "peer text-input !text-[16px] dark:[color-scheme:dark]", autocomplete: "username", autocapitalize: "off", autocorrect: "off", spellcheck: "false", enterkeyhint: "next", data: {action: "keydown.enter->oauth-form#next"}
            end
          end
        end
        div class: "mb-6" do
          render Form::TextInputComponent.new do |text|
            text.label_content do
              label(for: "password") { "Password" }
            end
            text.input do
              password_field_tag :password, nil, class: "text-input !text-[16px] dark:[color-scheme:dark]", autocomplete: "new-password", enterkeyhint: "go", data: {oauth_form_target: "password"}
            end
          end
        end
      end
    end
  end
end
