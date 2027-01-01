# A to-do worth acting on in a week's plan: among the lowest-priority to-dos of
# a TodoBudget::Share that's `over` (nil when it isn't), with someone to
# assign it to, or both. `candidates` are the shares of the people it could be
# given to, most time left first.
TodoBudget::Highlight = Data.define(:todo, :candidates, :over)
