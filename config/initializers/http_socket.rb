# Refuse private addresses on every http gem connection. Opt out with
# HTTP::Session.new(socket_class: ::TCPSocket). default_options is already
# memoized by now, so it is replaced too.
HTTP::Options.default_socket_class = Feedkit::PrivateAddressCheck::Socket
HTTP.default_options = HTTP.default_options.merge(socket_class: Feedkit::PrivateAddressCheck::Socket)
