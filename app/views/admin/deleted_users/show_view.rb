module Admin
  module DeletedUsers
    # What a closed account left behind that a store may still be billing.
    class ShowView < ApplicationView
      def initialize(deleted_user:)
        @deleted_user = deleted_user
      end

      def view_template
        render Settings::H1Component.new do
          span(class: "line-through") { @deleted_user.email }
        end
        render Settings::SubtitleComponent.new do
          plain "Closed account#{" #{@deleted_user.original_user_id}" if @deleted_user.original_user_id}. "
          link_to "All customers", admin_users_path
        end

        render SummaryComponent.new(
          summary: view_context.closed_summary(@deleted_user),
          stripe_url: (@deleted_user.stripe_url if @deleted_user.customer_id.present?)
        )

        store_subscriptions
        render NotificationsComponent.new(notifications: @deleted_user.app_store_notifications)
      end

      private

      def store_subscriptions
        return unless @deleted_user.store_subscriptions.any?

        render Settings::ControlGroupComponent.new class: "mb-14" do |group|
          group.header { "Details" }
          @deleted_user.store_subscriptions.each do |reference|
            group.item do
              render FactComponent.new(title: "#{view_context.biller_name(reference["store"])}'s ID for the subscription", description: reference["product_id"], value: reference["external_id"])
            end
          end
        end
      end
    end
  end
end
