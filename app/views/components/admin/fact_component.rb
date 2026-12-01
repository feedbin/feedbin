module Admin
  # One thing an admin page knows about an account: what it is, and its value
  # on the right. A block, when given, is the value.
  class FactComponent < ApplicationComponent
    def initialize(title:, value: nil, description: nil)
      @title = title
      @value = value
      @description = description
    end

    def view_template(&block)
      render Settings::ControlRowComponent.new do |row|
        row.title { @title.to_s }
        row.description { @description.to_s } if @description
        row.control do
          span(class: "text-500 text-right") { block ? yield : @value.to_s }
        end
      end
    end
  end
end
