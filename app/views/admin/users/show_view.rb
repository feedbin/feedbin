module Admin
  module Users
    # What the account pays, who it pays, and what the stores have said of it.
    class ShowView < ApplicationView
      def initialize(customer:)
        @customer = customer
        @subscription = customer.billing_subscription
        @source = customer.billing_source(@subscription)
      end

      def view_template
        render Settings::H1Component.new do
          @customer.email
        end
        render Settings::SubtitleComponent.new do
          plain "Account #{@customer.id}, created #{@customer.created_at.to_formatted_s(:date)}. "
          link_to "All customers", admin_users_path
        end

        render SummaryComponent.new(
          summary: view_context.billing_summary(@customer, @subscription),
          stripe_url: (@customer.stripe_url if @source == "web" && @customer.customer_id.present?)
        )

        details
        earlier_store_subscriptions
        payments
        render NotificationsComponent.new(notifications: @customer.app_store_notifications)
        stripe_events
        account
      end

      private

      def details
        render Settings::ControlGroupComponent.new class: "mb-14" do |group|
          group.header { "Details" }
          group.item { render FactComponent.new(title: "Plan in the database", value: @customer.plan.stripe_id) }
          if @subscription && @source != "web"
            store = view_context.biller_name(@subscription.store)
            group.item do
              render FactComponent.new(
                title: "#{store}'s ID for the subscription",
                description: [@subscription.product_id, (@subscription.environment unless @subscription.environment == "production")].compact.join(" · "),
                value: @subscription.external_id
              )
            end
            if @subscription.verified_at
              group.item { render FactComponent.new(title: "Last checked with #{store}", value: @subscription.verified_at.to_formatted_s(:date)) }
            end
            if @subscription.renews_as
              group.item { render FactComponent.new(title: "Changes plan at renewal", value: @subscription.renews_as) }
            end
            if @subscription.moved_at
              group.item { render FactComponent.new(title: "Moved here from another account", value: @subscription.moved_at.to_formatted_s(:date)) }
            end
          end
          if @customer.customer_id.present? && @source != "web"
            group.item do
              render FactComponent.new(title: "Stripe customer", description: @customer.customer_id) do
                link_to "Open in Stripe", @customer.stripe_url
              end
            end
          end
          group.item { render FactComponent.new(title: "Price tier", value: @customer.price_tier) }
        end
      end

      def earlier_store_subscriptions
        others = @customer.store_subscriptions.where.not(id: @subscription&.id).order(expires_at: :desc)
        return unless others.any?

        render Settings::ControlGroupComponent.new class: "mb-14" do |group|
          group.header { "Earlier Store Subscriptions" }
          others.each do |other|
            group.item do
              render FactComponent.new(
                title: [view_context.biller_name(other.store), other.period&.capitalize].compact.join(" · "),
                description: other.external_id,
                value: view_context.store_subscription_standing(other)
              )
            end
          end
        end
      end

      def payments
        purchases = @customer.purchases
        return unless purchases.any?

        render Settings::ControlGroupComponent.new class: "mb-14" do |group|
          group.header { "Recent Payments" }
          purchases.first(6).each do |purchase|
            group.item do
              render FactComponent.new(title: purchase.receipt_date, description: view_context.payment_source(purchase), value: view_context.payment_amount(purchase))
            end
          end
          if purchases.size > 6
            group.description { "The last 6 of #{number_with_delimiter(purchases.size)}." }
          end
        end
      end

      def stripe_events
        events = @customer.billing_events.order(created_at: :desc)
        return unless events.any?

        render Settings::ControlGroupComponent.new class: "mb-14" do |group|
          group.header { "Recent Stripe Events" }
          events.limit(8).each do |event|
            group.item { render FactComponent.new(title: event.event_type, value: event.created_at.to_formatted_s(:date)) }
          end
          if events.count > 8
            group.description { "The last 8 of #{number_with_delimiter(events.count)}." }
          end
        end
      end

      def account
        render Settings::ControlGroupComponent.new class: "mb-14" do |group|
          group.header { "Account" }
          group.item do
            render Settings::ControlRowComponent.new do |row|
              row.title { "Password" }
              row.control do
                link_to "Reset Password", reset_password_admin_user_path(@customer), remote: true, data: {confirm: "Are you sure?"}, method: :post
              end
            end
          end
          group.item do
            render Settings::ControlRowComponent.new do |row|
              row.title { "Close the account" }
              if @subscription&.entitling?
                row.description { "A store bills this account, and only its owner can cancel that. Closing it does not stop the charges." }
              end
              row.control do
                link_to "Delete", admin_user_path(@customer), remote: true, data: {confirm: "Are you sure?"}, method: :delete, class: "!text-red-600"
              end
            end
          end
        end
      end
    end
  end
end
