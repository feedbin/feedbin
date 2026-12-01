class Admin::AppStoreOrdersController < Admin::ApplicationController
  # An order ID from a customer's App Store receipt, and the accounts it pays for.
  def show
    @order = AppStore::Order.find(params[:order_id]) if params[:order_id].present?
    render Admin::AppStoreOrders::ShowView.new(order: @order), layout: "settings"
  rescue AppStore::Api::Error, HTTP::Error => error
    render Admin::AppStoreOrders::ShowView.new(error: error), layout: "settings"
  end
end
