module ContentFilters
  # Wraps each outermost table in a container that scrolls sideways, so a
  # table wider than the column scrolls on its own instead of being clipped
  # by the entry. Nested tables scroll with the table that holds them.
  class TableScroll < HTML::Pipeline::Filter
    TABLES = "./descendant::table[not(ancestor::table)]"

    def call
      doc.xpath(TABLES).each do |table|
        wrapper = doc.document.create_element("div", class: "table-scroll")
        table.add_previous_sibling(wrapper)
        wrapper.add_child(table)
      end
      doc
    end
  end
end
