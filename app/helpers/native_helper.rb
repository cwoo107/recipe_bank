# Per-page chrome for the iOS / Android app (Ruby Native, Advanced Mode).
#
# A page gets exactly one native navigation bar, rendered by the layout
# (shared/_native_navbar) — a second native_navbar_tag would be ignored. So a
# view never calls native_navbar_tag or native_fab_tag itself: it *declares*
# what it wants with the helpers below, and the layout (which renders after
# the view) puts it all in that one bar. Everything here renders nothing on
# the website.
#
#   <%# app/views/meals/index.html.erb %>
#   <% native_title "Meals" %>                                  # short bar title (defaults to content_for(:title))
#   <% native_button icons: { ios: "chart.bar", android: "bar_chart" },
#                    click: "#week-stats-toggle" %>              # trailing bar button (href: or click:)
#   <% native_menu_item "Print meal plan", href: week_section_pdf_path("meals", @date),
#                       icons: { ios: "printer", android: "print" } %>  # the page's "Actions" menu
#   <% native_fab icons: { ios: "plus", android: "add" }, title: "Add meal",
#                 href: new_meal_path(week: @date) if household_admin? %>   # floating action button
#
#   <%# switchers — pick one per page %>
#   <% native_segment "List", href: todos_path, selected: true %>             # up to three
#   <% native_title_menu_item "By date", href: inbox_path(sort: "due"), selected: @sort == "due" %>
#
#   <%# app/views/meals/new.html.erb — opens as a native modal (URL ends in /new) %>
#   <%= native_form_tag %>
#   <% native_title "Add meal" %>
#   <% native_submit_button "Save" %>       # clicks the form's (native-hidden) web submit button
#
# A page with a submit button is a form (usually a modal), so it gets no
# "More" menu. Options are passed straight to the ruby_native builders, so
# they take exactly what https://rubynative.com/docs/navbar documents.
module NativeHelper
  APP_NAME = "HomemakersHaven".freeze

  # What the current page asked for. Read by shared/_native_navbar.
  class Chrome
    attr_accessor :title, :submit, :fab
    attr_reader :buttons, :menu_items, :segments, :title_menu_items

    def initialize
      @buttons = []
      @menu_items = []
      @segments = []
      @title_menu_items = []
    end

    # The bar title: the page's short native title, else its <title> without
    # the " — HomemakersHaven" suffix, else the app name.
    def navbar_title(page_title)
      title.presence || page_title.to_s.delete_suffix(" — #{APP_NAME}").presence || APP_NAME
    end

    def more_menu?
      submit.nil?
    end
  end

  def native_chrome
    @native_chrome ||= Chrome.new
  end

  # A short title for the native bar, when the page's <title> is long or
  # branded. The web <title> is unchanged.
  def native_title(title)
    native_chrome.title = title
    nil
  end

  # A trailing button in the bar: icon:/icons: or a title, and href: or click:.
  def native_button(title = nil, **options)
    native_chrome.buttons << [ title, options ]
    nil
  end

  # An item in the bar's "Actions" menu — this page's own actions, in a button
  # beside the app-wide "More" menu (href: or click:, icon:/icons:, selected:,
  # destructive:).
  def native_menu_item(title, **options)
    native_chrome.menu_items << [ title, options ]
    nil
  end

  # A segmented control in the bar, for switching between sibling pages.
  # Render the same set on each sibling and mark the current one selected:.
  def native_segment(title, **options)
    native_chrome.segments << [ title, options ]
    nil
  end

  # An item in a dropdown on the bar's title (a sort or filter switcher).
  # Visits replace the current screen unless you pass action: :push.
  def native_title_menu_item(title, action: :replace, **options)
    native_chrome.title_menu_items << [ title, options.merge(action:) ]
    nil
  end

  # A submit button in the bar that clicks the page's web submit button (keep
  # that one in the DOM with `native-hidden`). The default selector skips the
  # layout's hidden sign-out button; pass click: when a page has more than one
  # form in <main>.
  def native_submit_button(title = "Save", click: "main form [type='submit']")
    native_chrome.submit = { title:, click: }
    nil
  end

  # The page's floating action button. Same options as native_fab_tag
  # (icon:/icons:, href: or click:, title:, color:).
  def native_fab(**options)
    native_chrome.fab = options
    nil
  end

  # A "•••" button on a list row that opens a native menu (UIMenu on iOS, a
  # Material dropdown on Android) with the row's actions. Renders nothing on
  # the website, where the row keeps its own Edit / Delete controls — give
  # those `native-hidden` and an id, and point the menu's click: items at them.
  #
  #   <%= native_row_menu(recipe) do |menu| %>
  #     <% menu.item "Edit", href: edit_recipe_path(recipe), icons: { ios: "pencil", android: "edit" } %>
  #     <% menu.item "Delete", click: "##{dom_id(recipe, :delete)}",
  #                  icons: { ios: "trash", android: "delete" }, destructive: true %>
  #   <% end %>
  def native_row_menu(record, label: "Actions", class: nil, &block)
    return unless native_app?

    id = dom_id(record, :native_menu)
    button = tag.button(type: "button", id:, aria: { label: },
                        class: [ "inline-flex size-9 items-center justify-center rounded-full text-gray-500 dark:text-gray-400", binding.local_variable_get(:class) ]) do
      tag.svg(viewBox: "0 0 20 20", fill: "currentColor", class: "size-5", aria: { hidden: true }) do
        tag.path(d: "M3 10a1.5 1.5 0 1 1 3 0 1.5 1.5 0 0 1-3 0Zm5.5 0a1.5 1.5 0 1 1 3 0 1.5 1.5 0 0 1-3 0Zm5.5 0a1.5 1.5 0 1 1 3 0 1.5 1.5 0 0 1-3 0Z")
      end
    end
    safe_join([ button, native_menu_tag(anchor: "##{id}", &block) ])
  end

  # Data attributes for a link that should swap the current screen in the app
  # instead of pushing a new one — Prev/Next week arrows, filters, anything
  # that re-shows the same page with different params. Nothing changes on the
  # website (where Turbo keeps adding history entries as it does today).
  #
  #   link_to "Next", meals_path(date: @date + 1.week),
  #           data: native_haptic_data(:selection, **native_replace_data)
  def native_replace_data(**data)
    native_app? ? data.merge(turbo_action: "replace") : data
  end
end
