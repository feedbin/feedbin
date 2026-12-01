# Development only: the local server may fetch from its own host (*.resolv.app, which puma-dev serves on this Mac and
# which resolves to a loopback or Tailscale address), so it can subscribe to the feeds it serves for testing
# (Development::FeedsController). Every other private address is still refused.
if Rails.env.development?
  Rails.application.config.after_initialize do
    Feedkit::PrivateAddressCheck::Socket.singleton_class.prepend(Module.new do
      def check_private_address!(address, host)
        return if host.to_s.end_with?(".resolv.app")
        super
      end
    end)
  end
end
