# Two checks for a Stripe API key, for when the key or its permissions change.
# Both use the key the app is configured with unless STRIPE_CHECK_KEY names
# another, so a new key can be checked before anything is switched over to it.
#
#   rake stripe:check_key        any key, changes nothing, safe in production
#   rake stripe:check_key_flows  test-mode keys only, runs the real billing code
namespace :stripe do
  # Every call either lists one object or names one that doesn't exist. A key
  # that lacks the permission is told so; a key that has it gets the list, or is
  # told "no such object". Nothing is created, charged or changed either way.
  #
  # Stripe doesn't always check the permission first: creating a refund for a
  # missing charge says "no such charge" whatever the key may do. So what must be
  # forbidden is checked with calls that are known to be refused, and
  # stripe:check_key_flows tries a real refund.
  #
  # Run it on every server that talks to Stripe: a key restricted by IP address
  # fails here from a server that isn't on its list.
  desc "Check that the Stripe key has the permissions Feedbin needs, and no others"
  task check_key: :environment do
    key = ENV["STRIPE_CHECK_KEY"].presence || Stripe.api_key
    pinned = {api_key: key}
    intents = {api_key: key, stripe_version: STRIPE_INTENTS_API_VERSION}

    needed = {
      "Customers: Read" => -> { Stripe::Customer.retrieve("cus_keycheck", pinned) },
      "Customers: Write" => -> { Stripe::Customer.update("cus_keycheck", {email: "keycheck@example.com"}, pinned) },
      "Subscriptions: Write" => -> { Stripe::Subscription.update("sub_keycheck", {proration_behavior: "none"}, pinned) },
      "Invoices: Read" => -> { Stripe::Invoice.retrieve("in_keycheck", pinned) },
      "Invoices: Write" => -> { Stripe::Invoice.pay("in_keycheck", {}, intents) },
      "Payment Methods: Read" => -> { Stripe::PaymentMethod.retrieve("pm_keycheck", intents) },
      "Payment Methods: Write" => -> { Stripe::PaymentMethod.detach("pm_keycheck", {}, intents) },
      "Setup Intents: Write" => -> { Stripe::SetupIntent.create({customer: "cus_keycheck", usage: "off_session"}, intents) },
      "Payment Intents: Read" => -> { Stripe::PaymentIntent.retrieve("pi_keycheck", intents) }
    }

    forbidden = {
      "Charges and Refunds: Read" => -> { Stripe::Refund.list({limit: 1}, pinned) },
      "Charges and Refunds: Write" => -> { Stripe::Charge.create({amount: 100, currency: "usd", customer: "cus_keycheck"}, pinned) },
      "Payment Intents: Write" => -> { Stripe::PaymentIntent.cancel("pi_keycheck", {}, intents) },
      "Balance: Read" => -> { Stripe::Balance.retrieve(pinned) },
      "Payouts: Read" => -> { Stripe::Payout.list({limit: 1}, pinned) },
      "Events: Read" => -> { Stripe::Event.list({limit: 1}, pinned) },
      "Webhook Endpoints: Read" => -> { Stripe::WebhookEndpoint.list({limit: 1}, pinned) }
    }

    # Stripe reports a missing permission as a 401 or a 403 depending on the
    # endpoint, so the error's class doesn't identify one. Its code does.
    attempt = lambda do |call|
      call.call
      [:allowed, nil]
    rescue Stripe::StripeError => exception
      if exception.code == "more_permissions_required"
        [:denied, exception.message]
      elsif exception.is_a?(Stripe::InvalidRequestError)
        [:allowed, nil]
      else
        [:error, "#{exception.class}: #{exception.message}"]
      end
    end

    puts "Key #{key.to_s[0, 8]}… from #{ENV["STRIPE_CHECK_KEY"].present? ? "STRIPE_CHECK_KEY" : "the app's configuration"}"

    # A key Stripe won't accept from here says nothing about its permissions.
    begin
      Stripe::Customer.retrieve("cus_keycheck", pinned)
    rescue Stripe::AuthenticationError => exception
      abort "Stripe rejected the key outright: #{exception.message}" unless exception.code == "more_permissions_required"
    rescue Stripe::StripeError
    end

    wrong = 0
    {allowed: needed, denied: forbidden}.each do |expected, probes|
      probes.each do |permission, call|
        outcome, message = attempt.call(call)
        wrong += 1 unless outcome == expected
        puts format("%-5s %-26s %s, should be %s", (outcome == expected) ? "ok" : "WRONG", permission, outcome, expected)
        puts "      #{message}" if message && outcome != expected
      end
    end

    abort "#{wrong} #{"permission".pluralize(wrong)} not as expected." if wrong > 0
    puts "The key has what Feedbin needs and nothing this checks for beyond it."
  end

  # The check above proves which endpoints the key may call. This one proves
  # Feedbin's own billing code works with it, which also catches a permission
  # Stripe needs for something a call touches on the way — the plan behind a
  # subscription, the cards embedded in a customer. It makes and deletes
  # throwaway customers, so it refuses anything but a test-mode key.
  desc "Run Feedbin's billing flows against Stripe test mode with a test-mode key"
  task check_key_flows: :environment do
    key = ENV["STRIPE_CHECK_KEY"].presence || Stripe.api_key
    abort "This creates and charges customers, so it only runs with a test-mode key." unless key.to_s.match?(/\A(sk|rk)_test_/)
    Stripe.api_key = key

    intents = {stripe_version: STRIPE_INTENTS_API_VERSION}
    plan, other_plan = ENV.fetch("STRIPE_CHECK_PLANS", "basic-monthly-3,basic-yearly-3").split(",")
    address = -> { "keycheck-#{SecureRandom.hex(4)}@example.com" }
    customer_ids = []
    failures = 0

    step = lambda do |name, &block|
      result = block.call
      puts "ok     #{name}#{" (#{result})" if result.is_a?(String) || result.is_a?(Symbol)}"
      result
    rescue => exception
      failures += 1
      puts "FAILED #{name}\n       #{exception.class}: #{exception.message}"
      nil
    end

    # What the browser does with the card form, then what the app does with the
    # PaymentMethod id the form posts back.
    save_card = lambda do |customer_id, card|
      intent = Stripe::SetupIntent.create({customer: customer_id, usage: "off_session", payment_method: card, confirm: true}, intents)
      Customer.retrieve(customer_id).update_payment_method(intent.payment_method)
    end

    begin
      puts "Key #{key[0, 8]}…, plans #{plan} and #{other_plan}"

      paying = step.call("sign up on a trial") { Customer.create(address.call, plan, 1.day.from_now).id }
      if paying
        customer_ids << paying
        step.call("change the email address") { Customer.retrieve(paying).update_email(address.call) }
        step.call("open the card form") { Stripe::SetupIntent.create({customer: paying, usage: "off_session"}, intents).id }
        step.call("save a card") { save_card.call(paying, "pm_card_visa") }
        step.call("replace the card, detaching the old one") { save_card.call(paying, "pm_card_mastercard") }
        step.call("describe the saved card") { Customer.retrieve(paying).card_description }
        step.call("change plan and charge the card") { Customer.retrieve(paying).update_plan(other_plan, 1.minute.ago) }
        step.call("read the receipt's invoice and its lines") do
          invoice = Stripe::Invoice.list(customer: paying, limit: 1).first
          Stripe::Invoice.retrieve(invoice.id).lines.list(limit: 10)
          invoice.id
        end
        step.call("look for a payment awaiting authentication") { Customer.retrieve(paying).authentication_client_secret.present? ? :waiting : :none }
        # The one thing here that must not work, tried against a real charge.
        step.call("be refused a refund of that charge") do
          charge = Stripe::Invoice.list(customer: paying, limit: 1).first.charge
          Stripe::Refund.create(charge: charge)
          raise "the key refunded #{charge}; it must not be able to"
        rescue Stripe::StripeError => exception
          raise unless exception.code == "more_permissions_required"
          :refused
        end
      end

      failing = step.call("sign up a second customer") { Customer.create(address.call, plan, 1.day.from_now).id }
      if failing
        customer_ids << failing
        step.call("save a card that declines when charged") { save_card.call(failing, "pm_card_chargeCustomerFail") }
        # Feedbin's own plan change rolls back when the card declines. A renewal
        # doesn't: it leaves the invoice open, which is what this stands in for.
        step.call("end the trial, leaving a failed charge") do
          subscription = Customer.retrieve(failing).subscription
          Stripe::Subscription.update(subscription.id, {trial_end: "now", payment_behavior: "allow_incomplete"}, intents).status
        end
        step.call("find the invoice left open") { Customer.retrieve(failing).open_invoice? ? :open : raise("no open invoice") }
        step.call("read its payment intent") { Customer.retrieve(failing).authentication_client_secret.present? ? :waiting : :none }
        step.call("save a working card") { save_card.call(failing, "pm_card_visa") }
        step.call("collect the open invoice") { Customer.retrieve(failing).pay_open_invoice || raise("nothing was owed") }
      end

      legacy = step.call("create a customer with a legacy card") { Stripe::Customer.create(email: address.call, source: "tok_visa").id }
      if legacy
        customer_ids << legacy
        step.call("describe the legacy card") { Customer.retrieve(legacy).card_description }
      end
    ensure
      customer_ids.each do |id|
        step.call("close the account #{id}") { CancelBilling.new.perform(id) }
      end
    end

    abort "#{failures} #{"step".pluralize(failures)} failed." if failures > 0
    puts "Every flow ran."
  end
end
