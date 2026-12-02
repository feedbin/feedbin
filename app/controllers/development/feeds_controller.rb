module Development
  # Development only (routes.rb): feeds the local server serves itself, for trying the apps against cases a real site
  # would be needed for. The server may fetch them because development lets it reach its own host
  # (config/initializers/development_feeds.rb).
  class FeedsController < ActionController::Base
    USERNAME = "feedbin"
    PASSWORD = "basic-auth"

    # A feed behind HTTP basic auth: Add Feed asks for a username and password, and refuses a wrong one.
    http_basic_authenticate_with name: USERNAME, password: PASSWORD, only: :basic_auth

    def basic_auth
      render xml: rss("Members Only", "A feed behind a username and password (#{USERNAME} / #{PASSWORD}).", "members")
    end

    private

    # Five posts, a day apart, the newest an hour old, so the feed always looks current.
    def rss(title, description, slug)
      base = "#{request.base_url}/dev/feeds/#{slug == "members" ? "basic_auth" : slug}"
      items = 5.times.map do |index|
        published = (1 + index * 24).hours.ago.beginning_of_hour
        <<~XML
          <item>
            <title>#{title} post #{5 - index}</title>
            <link>#{base}/#{published.to_i}</link>
            <guid isPermaLink="false">#{slug}-#{published.to_i}</guid>
            <pubDate>#{published.rfc2822}</pubDate>
            <description><![CDATA[<p>Post #{5 - index} of a feed that needs a password, published #{published.to_fs(:long)}.</p>]]></description>
          </item>
        XML
      end
      <<~XML
        <?xml version="1.0" encoding="UTF-8"?>
        <rss version="2.0">
          <channel>
            <title>#{title}</title>
            <link>#{base}</link>
            <description>#{description}</description>
            #{items.join}
          </channel>
        </rss>
      XML
    end
  end
end
