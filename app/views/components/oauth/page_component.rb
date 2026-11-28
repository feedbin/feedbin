module Oauth
  # The frame of the pages an app opens to sign in or sign up: the logo over a
  # card.
  #
  # Top-aligned on phones, and the page itself scrolls: layouts/form_page
  # centres a page exactly as tall as the screen, which leaves nothing to
  # scroll when the keyboard covers the lower half. The spacer is that scroll
  # room: the most the keyboard has covered since it came up, so that moving to
  # a field with a shorter keyboard doesn't take back room the page has
  # scrolled into.
  class PageComponent < ApplicationComponent
    def view_template(&)
      div class: "flex flex-col min-h-full p-4 pt-[max(1.5rem,env(safe-area-inset-top))]" do
        div class: "w-full max-w-[480px] mx-auto sm:my-auto" do
          div class: "flex justify-center items-center mb-6 md:mb-12" do
            Icon("logo-full", inline: true, class: "logo-full w-[140px] h-[38px]")
          end
          yield
        end
        div class: "shrink-0 min-h-[max(var(--visual-viewport-room,0px),env(safe-area-inset-bottom))]"
      end
    end

    # The bordered box holding the page's form or message.
    def card(&)
      div class: "border rounded-md w-full max-w-[480px] mx-auto p-[40px]", &
    end
  end
end
