# One line of a chore import's spreadsheet, read into a chore: its values
# parsed forgivingly (frequencies by key, label or common wording; days by
# full or short name), and whether it'll be added or skipped and why.
#
# Skipped: no name, or a chore by that name is already in that category
# (both compared case-insensitively). Added with a warning: a frequency we
# don't recognise (added as weekly), a day we don't recognise or that
# doesn't apply to its frequency (no day), an assignee who isn't in the
# household (unassigned), a task too long to keep whole (shortened).
class ChoreImport::Row
  # What the rows of one import are checked against, looked up once.
  class Lookup
    attr_reader :categories, :members, :existing

    def initialize(household)
      @categories = household.chore_categories.pluck(:id, :name).to_h { |id, name| [ name.downcase, [ id, name ] ] }
      @members    = household.household_members.to_a.index_by { |member| member.name.downcase }
      category_names = @categories.values.to_h
      @existing = household.chores.pluck(:name, :chore_category_id)
                           .to_set { |name, category_id| [ category_names[category_id]&.downcase, name.downcase ] }
    end
  end

  FREQUENCY_WORDS = {
    "daily"        => [ "day", "every day", "everyday", "each day", "once a day", "1 day", "nightly" ],
    "weekly"       => [ "week", "every week", "each week", "once a week", "1 week", "wk" ],
    "biweekly"     => [ "bi weekly", "fortnightly", "fortnight", "every two weeks", "every other week", "2 weeks", "twice a month", "semimonthly", "semi monthly" ],
    "monthly"      => [ "month", "every month", "each month", "once a month", "1 month" ],
    "quarterly"    => [ "quarter", "every quarter", "every 3 months", "every three months", "3 months" ],
    "semiannually" => [ "semi annually", "semiannual", "semi annual", "biannually", "bi annually", "twice a year", "every six months", "6 months", "half yearly" ],
    "annually"     => [ "annual", "yearly", "year", "every year", "once a year", "1 year" ]
  }.freeze

  # Every way of writing each frequency we accept, normalised, to its key:
  # the app's keys, labels ("Every 2 weeks") and short labels ("2 wks"), and
  # FREQUENCY_WORDS.
  FREQUENCY_LOOKUP = Chore::FREQUENCIES.each_with_object({}) do |key, lookup|
    [ key, Chore::FREQUENCY_LABELS[key], Chore::FREQUENCY_SHORT_LABELS[key], *FREQUENCY_WORDS[key] ].each do |word|
      lookup[word.downcase.gsub(/[^a-z0-9]+/, " ").squish] = key
    end
  end.freeze

  TASK_MAX = 100 # ChoreTask's name length limit

  attr_reader :line, :name, :category_name, :new_category, :frequency, :description,
              :assignee, :weekday, :tasks, :warnings
  attr_accessor :skip_reason

  def initialize(line:, values:, lookup:)
    @line     = line
    @lookup   = lookup
    @warnings = []

    @name        = values["name"]
    @description = values["description"]
    @frequency   = parse_frequency(values["frequency"])
    @weekday     = parse_weekday(values["day"])
    @assignee    = parse_assignee(values["assignee"])
    @tasks       = parse_tasks(values["tasks"])
    parse_category(values["category"])

    @skip_reason = if @name.blank?
      "No name"
    elsif @lookup.existing.include?(key)
      "Already on the chart#{" in #{category_name}" if category_name}"
    end
  end

  # What makes two chores the same: category and name, ignoring case.
  def key = [ category_name&.downcase, name.to_s.downcase ]

  def skipped? = skip_reason.present?

  def chore_attributes
    {
      name:, description:, frequency:, assignee:,
      default_weekday: weekday,
      # The remembered day applies from this week on, as when it's picked
      # on Manage Chores (Chore#reschedule_forward!).
      default_weekday_started_on: (Date.current.beginning_of_week if weekday)
    }
  end

  def frequency_label = Chore::FREQUENCY_LABELS[frequency]
  def day_name = weekday && Date::DAYNAMES[weekday]

  private

  def normalize(text) = text.to_s.downcase.gsub(/[^a-z0-9]+/, " ").squish

  def parse_frequency(value)
    return "weekly" if value.blank?

    FREQUENCY_LOOKUP.fetch(normalize(value)) do
      @warnings << "Frequency \"#{value}\" not recognised, so it's set to Weekly"
      "weekly"
    end
  end

  # Monday, Mon, mon., Mondays, Tues, Thurs… — any start of a day's name of
  # at least two letters ("tu", "th"), with a trailing s allowed. A day only
  # sticks to weekly and every-2-weeks chores (Chore::RECURRING_FREQUENCIES).
  def parse_weekday(value)
    return if value.blank?

    word = value.to_s.downcase.gsub(/[^a-z]/, "")
    word = word.delete_suffix("s") if word.end_with?("days")
    word = "wed" if word == "weds"
    weekday = (Date::DAYNAMES.index { |day| word.length >= 2 && day.downcase.start_with?(word) } if word.present?)

    if weekday.nil?
      @warnings << "Day \"#{value}\" not recognised, so it has no set day"
    elsif !Chore::RECURRING_FREQUENCIES.include?(@frequency)
      @warnings << "Only weekly and every-2-weeks chores keep a set day, so #{Date::DAYNAMES[weekday]} is left off"
      weekday = nil
    end
    weekday
  end

  def parse_assignee(value)
    return if value.blank?

    @lookup.members[value.downcase] || begin
      @warnings << "No one called \"#{value}\" in your household, so it's unassigned"
      nil
    end
  end

  def parse_tasks(value)
    value.to_s.split(ChoreSheet::TASK_SPLIT).filter_map(&:presence).map do |task|
      next task if task.length <= TASK_MAX

      @warnings << "A task was longer than #{TASK_MAX} characters and has been shortened"
      task.truncate(TASK_MAX)
    end
  end

  # An existing category (in its own capitalisation), or a new one.
  def parse_category(value)
    return if value.blank?

    _, existing_name = @lookup.categories[value.downcase]
    @category_name = existing_name || value
    @new_category  = existing_name.nil?
  end
end
