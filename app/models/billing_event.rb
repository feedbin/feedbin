class BillingEvent < ApplicationRecord
  # The events whose invoice has the items it was paid for.
  INVOICE_EVENT_TYPES = %w[invoice.finalized invoice.paid invoice.payment_succeeded].freeze

  attr_accessor :details

  belongs_to :billable, polymorphic: true

  validates_uniqueness_of :event_id

  before_validation :build_event
  after_commit :process_event, on: :create

  def build_event
    self.event_type = info["type"]
    self.event_id = info["id"]

    customer = event_object.safe_dig("customer")
    if event_object["object"] == "customer"
      customer = event_object["id"]
    end

    if customer
      self.billable = User.find_by_customer_id(customer)
    end
  end

  def process_event
    # An event for a Stripe customer we do not have -- a deleted account whose
    # customer outlived it, one created by hand in the dashboard, a webhook
    # replayed after the user was removed -- is not an event we can act on.
    # Every branch below needs it -- to call a method on it, to mail it, or to
    # put its id in a statement descriptor -- so raising here just turns one
    # orphaned customer into a retry loop: Stripe reads a non-2xx as a failed
    # delivery and redelivers on its own schedule.
    return if billable.nil?

    if charge_succeeded?
      UserMailer.payment_receipt(id).deliver_later
    end

    if charge_failed?
      UserMailer.payment_failed(id).deliver_later
    end

    if subscription_reminder?
      UserMailer.subscription_reminder(id).deliver_later
    end

    if subscription_deactivated?
      billable.deactivate unless billable.plan.stripe_id == "free"
    end

    if subscription_reactivated?
      billable.activate
    end

    if invoice_created?
      UpdateStatementDescriptor.perform_async(id)
    end

    if payment_action_required?
      UserMailer.payment_action_required(id).deliver_later
    end
  end

  def charge_succeeded?
    event_type == "charge.succeeded"
  end

  def charge_failed?
    event_type == "invoice.payment_failed" && !awaiting_authentication?
  end

  # Stripe sends invoice.payment_failed alongside invoice.payment_action_required
  # when the charge was declined with `authentication_required`. The card is fine
  # in that case, so telling the customer to update their billing information
  # would be wrong — payment_action_required? sends them the right email.
  #
  # `payment_intent` is absent from invoice payloads rendered before 2019-02-11,
  # which just means the dunning email goes out as it always did.
  def awaiting_authentication?
    payment_intent_id = event_object["payment_intent"]
    return false if payment_intent_id.blank?

    intent = Stripe::PaymentIntent.retrieve(payment_intent_id, {stripe_version: STRIPE_INTENTS_API_VERSION})
    intent.status == "requires_action"
  rescue Stripe::StripeError
    false
  end

  def subscription_deactivated?
    event_type == "customer.subscription.updated" &&
      event_object["status"] == "unpaid"
  end

  def subscription_reactivated?
    event_type == "customer.subscription.updated" &&
      event_object["status"] == "active" &&
      info.safe_dig("data", "previous_attributes", "status") == "unpaid"
  end

  def subscription_reminder?
    event_type == "invoice.upcoming" &&
      event_object["amount_remaining"].present? &&
      event_object["amount_remaining"] >= 2_000 &&
      !billable.suspended?
  end

  def invoice_created?
    event_type == "invoice.created"
  end

  # The recurring charge was attempted and the bank wants the customer to
  # authenticate it. Nothing has failed yet — the invoice stays open until they
  # do, or until Stripe gives up retrying and sends invoice.payment_failed.
  #
  # Events can arrive for customers with no user here — a deleted account, or a
  # throwaway customer from `stripe trigger` — and there's nobody to email.
  def payment_action_required?
    event_type == "invoice.payment_action_required" && billable.present?
  end

  def invoice
    if event_type == "charge.succeeded" && event_object["invoice"]
      Rails.cache.fetch(event_object["invoice"].to_s) do
        JSON.parse(Stripe::Invoice.retrieve(event_object["invoice"]).to_json)
      end
    end
  end

  def invoice_items
    if event_type == "charge.succeeded" && event_object["invoice"]
      Rails.cache.fetch("#{event_object["invoice"]}:lines") do
        JSON.parse(Stripe::Invoice.retrieve(event_object["invoice"]).lines.list(limit: 10).to_json)
      end
    end
  end

  def details
    @details ||= Stripe::StripeObject.construct_from(info)
  end

  def event_object
    info["data"]["object"]
  end

  def receipt_date
    Time.at(event_object["created"]).to_formatted_s(:date)
  end

  def receipt_description
    ""
  end

  # The invoice number the receipt prints.
  def receipt_number
    event_object["invoice"] || event_object["id"]
  end

  # The paid invoices' items, {invoice id => Stripe's invoice lines}, of these
  # charges, from the invoice's own events as Stripe sent them, so the charges'
  # receipts can be described without asking Stripe for each invoice.
  def self.invoice_lines_for(charges)
    invoice_ids = charges.filter_map { it.event_object["invoice"] }.uniq
    return {} if invoice_ids.empty?
    where(event_type: INVOICE_EVENT_TYPES)
      .where("info->'data'->'object'->>'id' IN (?)", invoice_ids)
      .order(:id)
      .each_with_object({}) do |event, lines|
        items = event.event_object.safe_dig("lines", "data")
        lines[event.event_object["id"]] = items if items.present?
      end
  end

  # What the receipt's Description column says: a line for each of the
  # invoice's items (lines: its Stripe invoice lines), else the charge's
  # statement descriptor and description.
  def receipt_item_description(lines)
    text = if lines.present?
      lines.map { |line| line["plan"] ? "Subscription to #{line["plan"]["id"]}" : line["description"] }.compact.join("\n")
    else
      [event_object["calculated_statement_descriptor"], event_object["description"]].join(" ")
    end
    text.strip.presence
  end

  def receipt_amount
    event_object["amount"].to_f / 100
  end

  def currency
    event_object["currency"].upcase
  end

  def purchase_date
    Time.at(event_object["created"])
  end

  def period_end
    Time.at(event_object["period_end"])
  end
end
