module Admin
  # An account's billing at a glance (AdminBillingHelper::Summary), with a link
  # to the account in Stripe when Stripe has it.
  class SummaryComponent < ApplicationComponent
    def initialize(summary:, stripe_url: nil)
      @summary = summary
      @stripe_url = stripe_url
    end

    def view_template
      div class: "border rounded-lg p-4 mb-14" do
        div class: "flex items-center gap-2 text-sm font-bold text-700 mb-2" do
          span class: "block rounded-full h-[8px] w-[8px] #{AdminBillingHelper::TONES.fetch(@summary.tone)}"
          plain @summary.status
        end
        div(class: "text-xl font-bold text-700") { @summary.headline }
        div(class: "text-600 mt-1") { @summary.line } if @summary.line.present?
        if @stripe_url
          div(class: "mt-4") { link_to "Open in Stripe", @stripe_url, class: "button" }
        end
        div(class: "text-sm text-500 mt-4") { @summary.note }
      end
    end
  end
end
