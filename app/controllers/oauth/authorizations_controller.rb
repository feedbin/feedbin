# Doorkeeper's authorize page, drawn by Phlex views.
class Oauth::AuthorizationsController < Doorkeeper::AuthorizationsController
  # Doorkeeper renders its pages by template name, render :new and
  # render :error; these answer them with the views.
  def render(*args, **options)
    case args.first
    when :new
      render_page Oauth::Authorizations::NewView.new(pre_auth: pre_auth, user: current_user)
    when :error
      error_response = options.dig(:locals, :error_response) || pre_auth.error_response
      render_page Oauth::Authorizations::ErrorView.new(error_response: error_response), **options.slice(:status)
    else
      super
    end
  end
end
