module RestockItemsHelper
  # A date as the restock card shows it: "Sep 14", with the year only when
  # it isn't this year ("Sep 14, 2025").
  def restock_card_date(date)
    date.strftime(date.year == Date.current.year ? "%b %-d" : "%b %-d, %Y")
  end

  # The stale flag's sentence: "Last restocked 120 days ago".
  def restock_stale_flag(item)
    "Last restocked #{pluralize(item.days_since_restocked, "day")} ago"
  end

  # Hover text for the flag: the exact date behind its number.
  def restock_stale_flag_title(item)
    "Last restocked #{restock_card_date(item.last_restocked)}"
  end
end
