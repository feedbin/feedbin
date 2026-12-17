class UsersController < ApplicationController
  skip_before_action :authorize, only: [:new, :create]

  before_action :set_user, only: [:update, :destroy]
  before_action :ensure_permission, only: [:update, :destroy]

  def new
    session[:feed_wrangler_token] = params[:feed_wrangler_token]
    @user = User.new.with_params(params)
  end

  def create
    @user = User.new(user_params).with_params(user_params)
    if save_new_user
      log(@user.email)
      Librato.increment("user.trial", source: "signup")
      flash[:one_time_content] = render_to_string(partial: "shared/register_protocol_handlers")
      sign_in @user
      if session[:feed_wrangler_token].present?
        @user.account_migrations.create(api_token: session.delete(:feed_wrangler_token))
        redirect_to account_migrations_url
      else
        redirect_back_or root_url
      end
    else
      render "new"
    end
  end

  def update
    old_plan_name = @user.plan.stripe_id
    @user.update_auth_token = true
    # user_params first: params.require(:user) answers a missing param with the
    # framework's 400, where reading params[:user][:old_password] ahead of it
    # was a NoMethodError. The guard three lines down knew the param was
    # optional; it just arrived after the dereference.
    attributes = user_params
    @user.old_password_valid = @user.authenticate(params[:user][:old_password])
    @user.attributes = attributes
    if params[:user][:password]
      @user.password_confirmation = params[:user][:password]
    end
    if @user.save
      new_plan_name = @user.plan.stripe_id
      if old_plan_name == "trial" && new_plan_name != "trial"
        Librato.increment("user.paid", source: "signup")
      end
      sign_in @user
      if params[:redirect_to]
        redirect_to params[:redirect_to], notice: "Account updated."
      else
        redirect_to settings_account_path, notice: "Account updated."
      end
    else
      if params[:redirect_to]
        redirect_to params[:redirect_to], alert: @user.errors.full_messages.join(". ")
      else
        redirect_to settings_account_path, alert: @user.errors.full_messages.join(". ")
      end
    end
  end

  def destroy
    UserDeleter.perform_async(@user.id)
    sign_out
    redirect_to account_closed_public_settings_url
  end

  private

  # A double submit can pass the email uniqueness check twice, and the index
  # refuses the second insert.
  def save_new_user
    @user.save
  rescue ActiveRecord::RecordNotUnique
    @user.errors.add(:email, :taken)
    false
  end

  def log(user)
    Rails.logger.error("user_created user=#{user} ip=#{request.remote_ip}")
  end

  def set_user
    @user = current_user
  end

  def ensure_permission
    unless @user.id == current_user.id
      render_404
    end
  end

  def user_params
    params.require(:user).permit(:email, :password, :stripe_token, :coupon_code, :plan_id)
  end
end
