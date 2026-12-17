require "test_helper"

class ErrorServiceTest < ActiveSupport::TestCase
  # A connection callback hands over an exception that was never raised,
  # which has no backtrace.
  test "an exception that was never raised is reported without failing" do
    notified = []
    Honeybadger.stub(:notify, ->(*args, **kwargs) { notified << (args.first || kwargs) }) do
      assert_nothing_raised { ErrorService.notify(EOFError.new("end of file reached")) }
      assert_nothing_raised do
        ErrorService.notify(error_class: "Example", error_message: "x", parameters: {exception: EOFError.new("eof")})
      end
    end
    assert_equal 2, notified.size
  end
end
