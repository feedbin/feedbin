class CrawlingError
  ERRORS = {
    "Addressable::URI::InvalidURIError" => "Invalid URL",
    "Feedkit::ClientError"              => "Connection error",
    "Feedkit::ConnectionError"          => "Connection error",
    "Feedkit::InvalidUrl"               => "Invalid URL",
    "Feedkit::NotFound"                 => "Not found",
    "Feedkit::ServerError"              => "Server error",
    "Feedkit::SSLError"                 => "Server error",
    "Feedkit::TimeoutError"             => "Connection timed out",
    "Feedkit::TooManyRedirects"         => "Server error",
    "Feedkit::Unauthorized"             => "Unauthorized",
    "HTTP::TimeoutError"                => "Connection timed out",
    "NoMethodError"                     => "Server error",
  }

  # The same errors as a code an app can put into words of its own: the v3 API's `reason`. Where they overlap,
  # the codes are Find feeds' (Api::V3::FeedCandidates).
  REASONS = {
    "Addressable::URI::InvalidURIError" => "invalid_url",
    "Feedkit::ClientError"              => "unreachable",
    "Feedkit::ConnectionError"          => "unreachable",
    "Feedkit::InvalidUrl"               => "invalid_url",
    "Feedkit::NotFound"                 => "not_found",
    "Feedkit::NotFeed"                  => "not_a_feed",
    "Feedkit::NotSupported"             => "not_a_feed",
    "Feedkit::ServerError"              => "server_error",
    "Feedkit::SSLError"                 => "server_error",
    "Feedkit::TimeoutError"             => "timed_out",
    "Feedkit::TooManyRedirects"         => "server_error",
    "Feedkit::Unauthorized"             => "unauthorized",
    "HTTP::TimeoutError"                => "timed_out",
    "NoMethodError"                     => "server_error",
  }

  def self.message(error_code)
    ERRORS[error_code] || "Connection error"
  end

  def self.reason(error_code)
    REASONS[error_code] || "unreachable"
  end
end
