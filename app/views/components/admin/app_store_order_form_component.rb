module Admin
  # Looks up an App Store order by the ID on the receipt Apple emails a customer.
  class AppStoreOrderFormComponent < ApplicationComponent
    def initialize(value: nil)
      @value = value
    end

    def view_template
      form_tag(admin_app_store_order_path, method: "get") do
        render Form::TextInputComponent.new do |text|
          text.input do
            input name: "order_id", type: "text", class: "peer text-input", value: @value, autocapitalize: "characters", placeholder: "App Store Order ID"
          end
          text.accessory_leading do
            Icon("icon-search", class: "ml-2 fill-400 pg-focus:fill-blue-600")
          end
        end
      end
    end
  end
end
