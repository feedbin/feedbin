namespace :store_subscriptions do
  # In this order, once, when the table is new:
  #   1. store_subscriptions:backfill            makes the rows, and says who would lapse or be activated
  #   2. store_subscriptions:replay              takes in the notifications that died in Sidekiq
  #   3. store_subscriptions:backfill APPLY=1    lapses and activates
  # Look at who step 1 says would lapse before step 3: a subscription the server never placed (bought with
  # no token) leaves its account looking unpaid. EXCEPT=51532,162401 leaves accounts as they are: those two
  # were paying through subscriptions on other Apple Accounts in November 2026, attached to nobody, and
  # were to keep their service (QUESTIONS.md 193 in feedbin-ios-reflex).
  desc "Make store subscriptions from the App Store's notifications. APPLY=1 also puts accounts on, or takes them off, a plan; without it the task says who would change. EXCEPT=1,2 leaves those accounts alone."
  task backfill: :environment do
    progress = ->(index, total) { puts "#{index}/#{total}" if (index % 50).zero? || index == total }
    result = StoreSubscription::Backfill.new(apply: ENV["APPLY"].present?, progress: progress, except: ENV["EXCEPT"].to_s.split(",")).run
    puts "created: #{result.created}"
    puts "noted on deleted users: #{result.noted_on_deleted_users}"
    puts "with no account at all: #{result.without_an_account}"
    puts "#{ENV["APPLY"].present? ? "lapsed" : "would lapse"}: #{result.would_lapse.inspect}"
    puts "#{ENV["APPLY"].present? ? "activated" : "would activate"}: #{result.would_activate.inspect}"
  end

  desc "Process again the App Store notifications that failed in Sidekiq (its retry and dead sets), oldest first, and take them out of those sets."
  task replay: :environment do
    require "sidekiq/api"
    jobs = [Sidekiq::RetrySet.new, Sidekiq::DeadSet.new].flat_map { |set| set.select { _1.klass == "AppStoreNotificationProcessor" } }
    jobs.sort_by { _1["failed_at"].to_f }.each do |job|
      AppStoreNotificationProcessor.new.perform(*job.args)
      job.delete
    end
    puts "replayed: #{jobs.size}"
    puts "still held by no account: #{AppStoreNotification.where(user_id: nil).distinct.count(:original_transaction_id)}"
  end

  desc "Development only: puts purchase-test@example.com on a fresh trial, clears what Xcode's test store left on this server, and prints the account's id."
  task test_account: :environment do
    abort "Only on a development server." unless Rails.env.development?
    trial = Plan.find_by_stripe_id!("trial")
    user = User.find_or_initialize_by(email: "purchase-test@example.com")
    if user.new_record?
      password = SecureRandom.hex
      user.assign_attributes(password: password, password_confirmation: password, api_v3: "1", plan: trial)
      user.update_auth_token = true
      user.save!
    end
    # Xcode numbers its test transactions from zero each time, so the last run's rows would be taken for this one's.
    stale = StoreSubscription.where(user: user).or(StoreSubscription.where(environment: "xcode"))
    owners = User.where(id: stale.select(:user_id)).where.not(id: user.id).to_a
    stale.delete_all
    owners.each(&:sync_store_plan)
    AppStoreNotification.where(user_id: user.id).delete_all
    user.update_columns(plan_id: trial.id, suspended: false, expires_at: 30.days.from_now)
    ensure_stripe_customer(user)
    puts user.id
  end

  desc "Development only: puts purchase-test-other@example.com on a fresh trial, for a subscription that pays for another account, and prints its id. Run after test_account, which clears Xcode's rows."
  task test_other_account: :environment do
    abort "Only on a development server." unless Rails.env.development?
    trial = Plan.find_by_stripe_id!("trial")
    user = User.find_or_initialize_by(email: "purchase-test-other@example.com")
    if user.new_record?
      password = SecureRandom.hex
      user.assign_attributes(password: password, password_confirmation: password, api_v3: "1", plan: trial)
      user.update_auth_token = true
      user.save!
    end
    user.update_columns(plan_id: trial.id, suspended: false, expires_at: 30.days.from_now)
    ensure_stripe_customer(user)
    puts user.id
  end

  desc "Development only: what the server holds for purchase-test@example.com."
  task test_account_status: :environment do
    abort "Only on a development server." unless Rails.env.development?
    user = User.find_by!(email: "purchase-test@example.com")
    subscriptions = user.store_subscriptions.map { "#{_1.product_id} #{_1.status} (#{_1.environment})" }
    puts "plan #{user.plan.stripe_id}#{user.suspended ? ", suspended" : ""}; subscriptions: #{subscriptions.presence&.join(", ") || "none"}"
  end

  desc "Whether Apple takes the App Store key in APPLE_STORE_KEY, _KEY_ID and _ISSUER_ID. ENVIRONMENT=production asks production; the sandbox by default."
  task check_apple: :environment do
    abort "APPLE_STORE_KEY, APPLE_STORE_KEY_ID and APPLE_STORE_ISSUER_ID aren't all set." unless AppStore::Api.configured?
    abort "No file at APPLE_STORE_KEY." unless File.file?(ENV["APPLE_STORE_KEY"])
    environment = ENV.fetch("ENVIRONMENT", "sandbox")
    bundle_id = ENV.fetch("BUNDLE_ID", "com.feedbin.feedbin.app")
    accepted = AppStore::Api.new(bundle_id: bundle_id, environment: environment).accepted?
    puts accepted ? "Apple's #{environment} accepts the key for #{bundle_id}." : "Apple's #{environment} refuses the key for #{bundle_id}: check the key ID, the issuer ID and that the key is an In-App Purchase key."
  end

  desc "Development only: takes in what Apple's sandbox has sent for the app, again and again, since Apple can't reach this server. EVERY=15 seconds, SINCE=60 minutes back."
  task watch_sandbox: :environment do
    abort "Only on a development server." unless Rails.env.development?
    abort "APPLE_STORE_KEY, APPLE_STORE_KEY_ID and APPLE_STORE_ISSUER_ID aren't all set." unless AppStore::Api.configured?
    api = AppStore::Api.new(bundle_id: ENV.fetch("BUNDLE_ID", "com.feedbin.feedbin.app"), environment: "sandbox")
    since = ENV.fetch("SINCE", "60").to_i.minutes.ago
    every = ENV.fetch("EVERY", "15").to_i
    puts "watching Apple's sandbox every #{every} s; stop with Control-C"
    loop do
      api.notifications(since: since).each do |payload|
        claims = AppStore::SignedPayload.decode(payload)
        next if AppStoreNotification.exists?(notification_id: claims["notificationUUID"])
        AppStoreNotificationProcessor.new.perform(payload)
        notification = AppStoreNotification.find_by(notification_id: claims["notificationUUID"])
        account = notification&.user_id ? "account #{notification.user_id}" : "no account"
        puts "#{Time.now.strftime("%H:%M:%S")} #{[claims["notificationType"], claims["subtype"]].compact.join("/")} -> #{account}"
      end
      sleep every
    end
  end

  # A plan change goes to Stripe once Stripe is set up (STRIPE_API_KEY), and an
  # account made before then has no customer there, so a purchase couldn't
  # change its plan. Made as an account is (User#create_customer), in Stripe's
  # test mode on a development server.
  def ensure_stripe_customer(user)
    return if user.customer_id.present? || ENV["STRIPE_API_KEY"].blank?
    user.update_column(:customer_id, Customer.create(user.email, user.plan.stripe_id, user.trial_end).id)
  end
end
