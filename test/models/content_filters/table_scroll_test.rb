require "test_helper"

module ContentFilters
  class TableScrollTest < ActiveSupport::TestCase
    test "wraps a table in a scrolling container" do
      result = ContentFormatter.format!("<p>a</p><table><tr><td>x</td></tr></table><p>b</p>")

      assert_equal %(<p>a</p><div class="table-scroll"><table><tbody><tr><td>x</td></tr></tbody></table></div><p>b</p>), result
    end

    test "wraps only the outermost table" do
      result = ContentFormatter.format!("<div><table><tr><td><table><tr><td>x</td></tr></table></td></tr></table></div>")

      assert_equal 1, result.scan("table-scroll").length
      assert_match %r{\A<div><div class="table-scroll"><table>}, result
    end

    test "leaves a newsletter's original layout unwrapped" do
      result = ContentFormatter.newsletter_format("<table><tr><td>x</td></tr></table>")

      assert_not_includes result, "table-scroll"
    end

    test "leaves api content unwrapped" do
      result = ContentFormatter.api_format("<table><tr><td>x</td></tr></table>", nil)

      assert_not_includes result, "table-scroll"
    end
  end
end
