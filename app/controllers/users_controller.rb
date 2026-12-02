class UsersController < ApplicationController
  skip_before_action :authorize, only: [:new, :create]

  before_action :set_user, only: [:update, :destroy]
  before_action :ensure_permission, only: [:update, :destroy]

  def new
    session[:feed_wrangler_token] = params[:feed_wrangler_token]
    @user = User.new.with_params(params)
    coupon_notice
  end

  def create
    @user = User.new(user_params).with_params(user_params)
    if @user.save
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
      # Said as the sign in page says it: one line of the flash, over the form.
      flash.now[:error] = "#{@user.errors.full_messages.join(". ")}."
      coupon_notice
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
    UserDeleter.perform_async(@user.id, params[:billing_event_id])
    sign_out
    redirect_to account_closed_public_settings_url
  end

  private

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

  # What a coupon in the link comes to, in the flash.
  def coupon_notice
    if @user.coupon_valid
      flash.now[:notice] = "Your coupon gets you a free account."
    elsif @user.coupon_valid == false
      flash.now[:error] ||= "Invalid coupon."
    end
  end

  def user_params
    params.require(:user).permit(:email, :password, :stripe_token, :coupon_code, :plan_id)
  end
end
