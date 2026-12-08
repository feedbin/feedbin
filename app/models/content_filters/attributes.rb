module ContentFilters
  ALLOWED_CLASSES = %w[
    twitter-tweet
    instagram-media
    imgur-embed-pub
    kg-bookmark-card
    kg-bookmark-author
    kg-bookmark-container
    kg-bookmark-content
    kg-bookmark-description
    kg-bookmark-icon
    kg-bookmark-metadata
    kg-bookmark-publisher
    kg-bookmark-thumbnail
    kg-bookmark-title
  ]

  class Attributes < HTML::Pipeline::Filter
    IDENTIFIER = /\A[\w:.-]+\z/

    def call
      elements_with("style").each do |element|
        element.delete("style")
      end
      elements_with("align").each do |element|
        element.delete("align")
      end
      elements_with("class").each do |element|
        classes = (element["class"] || "").split
        classes = classes & ALLOWED_CLASSES
        if classes.empty?
          element.delete("class")
        else
          element["class"] = classes.join(" ")
        end
      end
      # Loofah allows every data-* attribute through without a protocol check,
      # and Feedbin's front end dispatches on them: data-behavior, data-controller
      # and data-iframe-* all reach the app's own handlers. None of them may come
      # from the content, so they go here rather than being allow-listed. The
      # ones Feedbin sets itself are added by filters that run after this one.
      #
      # Selecting the attribute nodes directly keeps the matching in libxml.
      # Walking every element and every attribute from Ruby measured ~6x slower
      # on real entry content and got worse as the document grew.
      doc.xpath('.//@*[starts-with(name(), "data-")]').each(&:unlink)
      # An id is a link target and nothing else. bigfoot.js substitutes a
      # footnote anchor's id into an HTML string, so one holding a quote or an
      # angle bracket is markup by the time it reaches the page.
      doc.xpath(".//@id | .//@name").each do |attribute|
        attribute.unlink unless attribute.value.match?(IDENTIFIER)
      end
      doc
    end
  end
end