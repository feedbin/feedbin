require "test_helper"

class Admin::AppStoreOrdersControllerTest < ActionController::TestCase
  include StoreSubscriptionHelper

  LOOKUP = %r{\Ahttps://api\.storekit\.itunes\.apple\.com/inApps/v1/lookup/}

  setup do
    @admin = users(:ben)
    @admin.update!(admin: true)
    @customer = users(:ann)
    @key = OpenSSL::PKey::EC.generate("prime256v1").to_pem
  end

  test "it is only for admins" do
    login_as @customer
    get :show
    assert_response :not_found
  end

  test "an order leads to the account holding its subscription" do
    start_stripe
    StoreSubscription.record(apple_state(id: "7000"), user: @customer.reload)
    stub_request(:get, LOOKUP).to_return(headers: json, body: {status: 0, signedTransactions: [unsigned(apple_transaction(id: "7000"))]}.to_json)

    login_as @admin
    AppStore::Api.stub :private_key, @key do
      get :show, params: {order_id: " mk5tttvwjh "}
    end

    assert_response :success
    assert_equal "MK5TTTVWJH", assigns(:order).id
    assert_equal [@customer], assigns(:order).users.to_a
    assert_includes response.body, @customer.email
  end

  test "an order never recorded here leads to the account whose token the purchase carried" do
    token = @customer.authentication_tokens.app.create!
    stub_request(:get, LOOKUP).to_return(headers: json, body: {status: 0, signedTransactions: [unsigned(apple_transaction(id: "7100", token: token.uuid))]}.to_json)

    login_as @admin
    AppStore::Api.stub :private_key, @key do
      get :show, params: {order_id: "MK5TTTVWJH"}
    end

    assert_equal [@customer], assigns(:order).users.to_a
  end

  test "an order no Feedbin app has says so, having asked as each app" do
    lookups = stub_request(:get, LOOKUP).to_return(headers: json, body: {status: 1}.to_json)

    login_as @admin
    AppStore::Api.stub :private_key, @key do
      get :show, params: {order_id: "NOPE"}
    end

    assert_response :success
    assert_not assigns(:order).found?
    assert_requested lookups, times: Feedbin::Application.config.app_store_bundle_ids.size
    assert_includes response.body, "No Feedbin app has an order NOPE"
  end

  test "Apple not answering in time says so" do
    stub_request(:get, LOOKUP).to_timeout

    login_as @admin
    AppStore::Api.stub :private_key, @key do
      get :show, params: {order_id: "MK5TTTVWJH"}
    end

    assert_response :success
    assert_includes response.body, "Apple couldn’t be asked"
  end

  teardown { StripeMock.stop }

  private

  def json = {"Content-Type" => "application/json"}
end
