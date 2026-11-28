module Admin
  module AppStoreOrders
    # An order ID from a customer's App Store receipt, and the accounts it pays for.
    class ShowView < ApplicationView
      def initialize(order: nil, error: nil)
        @order = order
        @error = error
      end

      def view_template
        render Settings::H1Component.new do
          "App Store Order"
        end
        render Settings::SubtitleComponent.new do
          plain "The order ID is on the receipt Apple emails the customer. "
          link_to "All customers", admin_users_path
        end

        div class: "mb-8" do
          render AppStoreOrderFormComponent.new(value: @order&.id)
        end

        if @error
          p(class: "mb-14 text-red-600") { "Apple couldn’t be asked: #{@error.message}" }
        elsif @order && !@order.found?
          p(class: "mb-14 text-500") { "No Feedbin app has an order #{@order.id}." }
        elsif @order
          accounts
          transactions
        end
      end

      private

      def accounts
        users = @order.users.to_a + @order.deleted_users.to_a

        render Settings::ControlGroupComponent.new class: "mb-8" do |group|
          group.header { "Pays for" }
          users.each do |user|
            group.item { render partial("admin/users/user", user: user) }
          end
          if users.empty?
            group.item { render FactComponent.new(title: "No account", value: "Not recorded on this server") }
          end
        end
      end

      def transactions
        render Settings::ControlGroupComponent.new class: "mb-14" do |group|
          group.header { "Transactions" }
          @order.transactions.each do |transaction|
            group.item do
              render FactComponent.new(
                title: transaction["productId"],
                description: [
                  ("Bought #{date(transaction["purchaseDate"])}" if transaction["purchaseDate"]),
                  ("ends #{date(transaction["expiresDate"])}" if transaction["expiresDate"]),
                  ("refunded #{date(transaction["revocationDate"])}" if transaction["revocationDate"])
                ].compact.join(" · "),
                value: transaction["originalTransactionId"]
              )
            end
          end
        end
      end

      def date(milliseconds)
        Time.at(milliseconds / 1000).to_formatted_s(:date)
      end
    end
  end
end
