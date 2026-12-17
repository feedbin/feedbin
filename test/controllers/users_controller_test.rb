require "test_helper"

class UsersControllerTest < ActionController::TestCase
  include SessionsHelper

  test "should get new user" do
    get :new
    assert_response :success
  end

  test "should create user" do
    StripeMock.start
    plan = plans(:trial)
    create_stripe_plan(plan)
    assert_difference "User.count", +1 do
      post :create, params: {user: {email: "example@example.com", password: default_password, plan_id: plan.id}}
      assert_redirected_to root_url
    end
    assert signed_in?
    StripeMock.stop
  end

  # A double submit can pass the uniqueness check twice; the index refuses
  # the second insert.
  test "a signup that loses the race to the same address shows the form again" do
    plan = plans(:trial)
    racing = User.new(email: "example@example.com", password: default_password, plan: plan)
    def racing.save = raise(ActiveRecord::RecordNotUnique, "duplicate key value violates unique constraint")

    User.stub(:new, racing) do
      post :create, params: {user: {email: "example@example.com", password: default_password, plan_id: plan.id}}
    end

    assert_response :success
    assert_includes racing.errors[:email], "has already been taken"
    refute signed_in?
  end

  test "returns to the page that asked for sign-in after signing up" do
    StripeMock.start
    plan = plans(:trial)
    create_stripe_plan(plan)
    session[:return_to] = "http://test.host/oauth/authorize?client_id=abc"

    post :create, params: {user: {email: "example@example.com", password: default_password, plan_id: plan.id}}

    assert_redirected_to "http://test.host/oauth/authorize?client_id=abc"
    StripeMock.stop
  end

  test "should change password" do
    user = users(:ben)
    login_as user
    new_password = "#{default_password} new"
    patch :update, params: {id: user, user: {old_password: default_password, password: new_password}}
    assert_redirected_to settings_account_url
    assert user.reload.authenticate(new_password)
  end

  test "update without a user param is a client error, not a crash" do
    user = users(:ben)
    login_as user

    assert_raises(ActionController::ParameterMissing) do
      patch :update, params: {id: user}
    end
  end

  test "should change plan" do
    StripeMock.start
    user = users(:ann)
    new_plan = plans(:basic_monthly_3)
    create_stripe_plan(user.plan)
    create_stripe_plan(new_plan)

    customer = Stripe::Customer.create({email: user.email, plan: user.plan.stripe_id})
    user.update(customer_id: customer.id)

    redirect_url = settings_billing_url

    login_as user
    stub_payment_methods do
      patch :update, params: {id: user, redirect_to: redirect_url, user: {stripe_token: "pm_new_card", plan_id: new_plan.id}}
    end
    assert_redirected_to redirect_url
    assert_equal new_plan, user.reload.plan

    customer = Stripe::Customer.retrieve(user.customer_id)
    assert_equal "pm_new_card", customer.invoice_settings.default_payment_method

    StripeMock.stop
  end

  test "should destroy user" do
    StripeMock.start
    user = users(:ben)
    customer = Stripe::Customer.create({email: user.email})
    user.update(customer_id: customer.id)

    login_as user
    assert_difference "User.count", -1 do
      Sidekiq::Testing.inline! do
        delete :destroy, params: {id: user}
        assert_redirected_to account_closed_public_settings_url
      end
    end
    StripeMock.stop
  end
end
