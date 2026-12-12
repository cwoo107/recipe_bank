module Dashboard
  # The household's Homemaker Mission Statement, read at the start of each
  # "Plan your week" — the reason behind the meals, chores and lists that
  # follow. A planner step only: it has no dashboard card (see
  # Dashboard.planner_sections). Written in Settings, or right on the step
  # the first time through (MissionStatementsController).
  class MissionSection < Section
    KEY   = "mission".freeze
    LABEL = "Mission statement".freeze
    ICON  = "mission".freeze

    def statement = household.mission_statement
    def written?  = statement.present?

    def reviewed?
      weekly_plan_section.done?
    end

    def empty?
      !written? || !reviewed?
    end

    def summary_line   = "Mission statement read #{week_phrase}"
    def empty_headline = "Homemaker Mission Statement"
    def empty_body     = written? ? "Not yet read #{week_phrase}." : "Not written yet."
    def cta_label      = written? ? "Read it" : "Write it"

    def page_path = household_path(anchor: "mission_statement")
  end
end
