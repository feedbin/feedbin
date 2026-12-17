class ViewLinkCache
  include Sidekiq::Worker
  sidekiq_options queue: :network_default, retry: false

  def perform(url, expires_at = nil)
    MercuryParser.parse(url).content unless Expires.expired?(expires_at)
  rescue HTTP::TimeoutError, HTTP::ConnectionError
    true
  rescue MercuryParser::Error => exception
    Librato.increment("view_link_cache.extract_error", source: exception.status)
    true
  end
end
