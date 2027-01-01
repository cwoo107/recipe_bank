module TodosHelper
  PRIORITY_PILL_CLASSES = {
    "low"    => "bg-seafoam-100 text-seafoam-800 dark:bg-seafoam-900/30 dark:text-seafoam-300",
    "medium" => "bg-honey-100 text-honey-800 dark:bg-honey-900/30 dark:text-honey-300",
    "high"   => "bg-mauve-100 text-mauve-800 dark:bg-mauve-900/30 dark:text-mauve-300",
    "urgent" => "bg-dusty-rose-100 text-dusty-rose-800 dark:bg-dusty-rose-900/30 dark:text-dusty-rose-300"
  }.freeze

  def priority_pill(todo)
    tag.span todo.priority_label,
             class: "inline-flex items-center rounded-full px-2 py-0.5 text-xs font-medium #{PRIORITY_PILL_CLASSES[todo.priority]}"
  end
end
