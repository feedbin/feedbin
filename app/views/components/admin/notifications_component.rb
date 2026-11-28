module Admin
  # The latest of what Apple has said about an account, if it has said anything.
  class NotificationsComponent < ApplicationComponent
    def initialize(notifications:, limit: 8)
      @notifications = notifications
      @limit = limit
    end

    def render?
      total.positive?
    end

    def view_template
      render Settings::ControlGroupComponent.new class: "mb-14" do |group|
        group.header { "Recent Apple Events" }
        @notifications.order(created_at: :desc).limit(@limit).each do |notification|
          group.item do
            render FactComponent.new(
              title: view_context.notification_name(notification),
              description: [notification.plan, ("not processed" if notification.processed_at.nil?), ("no account" if notification.user_id.nil?)].compact.join(" · "),
              value: notification.created_at.to_formatted_s(:date)
            )
          end
        end
        if total > @limit
          group.description { "The last #{@limit} of #{number_with_delimiter(total)}." }
        end
      end
    end

    private

    def total
      @total ||= @notifications.count
    end
  end
end
