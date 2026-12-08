# One push to a browser's push service. The endpoint is a URL the browser, or
# anyone posing as one, registered, so it goes out through the http gem, whose
# default socket refuses private addresses, and with a deadline. The web-push
# gem's own sender is Net::HTTP, which has neither.
class WebPushDelivery
  # The subscription can never be delivered to again.
  class Gone < StandardError; end
  class Failed < StandardError; end

  GONE = [401, 403, 404, 410].freeze

  def self.deliverable?(endpoint)
    uri = Addressable::URI.parse(endpoint.to_s)
    uri.scheme == "https" && uri.host.present?
  rescue Addressable::URI::InvalidURIError
    false
  end

  def initialize(device, message)
    @device = device
    @message = message
  end

  def deliver
    raise Gone, "#{endpoint} is not an https push endpoint" unless self.class.deliverable?(endpoint)

    response = HTTP.timeout(connect: 5, write: 5, read: 5, global: 10)
      .headers(request.headers)
      .post(endpoint, body: request.body)
    response.flush

    raise Gone, "#{host} answered #{response.status.code}" if GONE.include?(response.status.code)
    raise Failed, "#{host} answered #{response.status.code}" unless response.status.success?
  rescue Feedkit::RefusedHost => exception
    raise Gone, exception.message
  end

  private

  def endpoint
    @device.data["endpoint"]
  end

  def host
    Addressable::URI.parse(endpoint).host
  end

  def request
    @request ||= WebPush::Request.new(
      message: @message,
      subscription: {endpoint: endpoint, keys: {p256dh: @device.data["keys"]["p256dh"], auth: @device.data["keys"]["auth"]}},
      vapid: {
        subject: "mailto:#{ENV["FROM_ADDRESS"]}",
        pem: Feedbin::Application.config.vapid_key.to_pem
      },
      urgency: "high",
      ttl: 1.hour.to_i
    )
  end
end
