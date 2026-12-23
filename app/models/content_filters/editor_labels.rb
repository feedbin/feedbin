# Substack's feeds include the editor's own label on each preformatted block,
# which its site hides with CSS. For example
# https://www.deadlanguagesociety.com/p/an-anglo-saxon-christmas
module ContentFilters
  class EditorLabels < HTML::Pipeline::Filter
    LABELS = "./descendant::label[@contenteditable='false']" \
      "[contains(concat(' ', normalize-space(@class), ' '), ' hide-text ')]"

    def call
      doc.xpath(LABELS).each(&:remove)
      doc
    end
  end
end
