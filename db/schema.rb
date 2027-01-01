# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_31_120200) do
  create_table "action_text_rich_texts", force: :cascade do |t|
    t.text "body"
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.bigint "record_id", null: false
    t.string "record_type", null: false
    t.datetime "updated_at", null: false
    t.index ["record_type", "record_id", "name"], name: "index_action_text_rich_texts_uniqueness", unique: true
  end

  create_table "active_storage_attachments", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.bigint "record_id", null: false
    t.string "record_type", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.string "content_type"
    t.datetime "created_at", null: false
    t.string "filename", null: false
    t.string "key", null: false
    t.text "metadata"
    t.string "service_name", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "admin_actions", force: :cascade do |t|
    t.string "action", null: false
    t.integer "admin_id", null: false
    t.datetime "created_at", null: false
    t.json "details", default: {}, null: false
    t.integer "household_id"
    t.text "note"
    t.datetime "updated_at", null: false
    t.integer "user_id"
    t.index ["admin_id"], name: "index_admin_actions_on_admin_id"
    t.index ["household_id"], name: "index_admin_actions_on_household_id"
    t.index ["user_id"], name: "index_admin_actions_on_user_id"
  end

  create_table "ai_limits", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "default_household_allowance_micros"
    t.bigint "monthly_ceiling_micros"
    t.datetime "updated_at", null: false
  end

  create_table "ai_usages", force: :cascade do |t|
    t.integer "cache_creation_input_tokens", default: 0, null: false
    t.integer "cache_read_input_tokens", default: 0, null: false
    t.bigint "cost_micros"
    t.datetime "created_at", null: false
    t.string "feature", null: false
    t.integer "household_id"
    t.integer "input_tokens", default: 0, null: false
    t.string "model", null: false
    t.integer "output_tokens", default: 0, null: false
    t.integer "user_id"
    t.index ["created_at"], name: "index_ai_usages_on_created_at"
    t.index ["household_id", "created_at"], name: "index_ai_usages_on_household_id_and_created_at"
    t.index ["user_id"], name: "index_ai_usages_on_user_id"
  end

  create_table "beta_invites", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "created_by_id"
    t.string "name"
    t.datetime "redeemed_at"
    t.integer "redeemed_by_id"
    t.string "token", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_beta_invites_on_created_by_id"
    t.index ["redeemed_by_id"], name: "index_beta_invites_on_redeemed_by_id"
    t.index ["token"], name: "index_beta_invites_on_token", unique: true
  end

  create_table "calendar_events", force: :cascade do |t|
    t.boolean "all_day", default: false, null: false
    t.integer "calendar_source_id", null: false
    t.datetime "created_at", null: false
    t.text "description"
    t.datetime "ends_at", null: false
    t.string "external_uid"
    t.integer "household_id", null: false
    t.string "location"
    t.string "recurrence_rule"
    t.datetime "starts_at", null: false
    t.string "status", default: "confirmed"
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.string "url"
    t.integer "user_id", null: false
    t.index ["calendar_source_id", "starts_at"], name: "index_calendar_events_on_calendar_source_id_and_starts_at"
    t.index ["calendar_source_id"], name: "index_calendar_events_on_calendar_source_id"
    t.index ["ends_at"], name: "index_calendar_events_on_ends_at"
    t.index ["external_uid"], name: "index_calendar_events_on_external_uid"
    t.index ["household_id", "starts_at"], name: "index_calendar_events_on_household_id_and_starts_at"
    t.index ["household_id"], name: "index_calendar_events_on_household_id"
    t.index ["starts_at"], name: "index_calendar_events_on_starts_at"
    t.index ["user_id", "starts_at"], name: "index_calendar_events_on_user_id_and_starts_at"
    t.index ["user_id"], name: "index_calendar_events_on_user_id"
  end

  create_table "calendar_grants", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "email"
    t.string "external_id", null: false
    t.string "provider", null: false
    t.string "refresh_token", null: false
    t.string "token", null: false
    t.datetime "updated_at", null: false
    t.index ["token"], name: "index_calendar_grants_on_token", unique: true
  end

  create_table "calendar_sources", force: :cascade do |t|
    t.string "access_token"
    t.string "color", default: "olive", null: false
    t.datetime "created_at", null: false
    t.string "external_id"
    t.integer "household_id", null: false
    t.string "ical_url"
    t.datetime "last_sync_attempted_at"
    t.text "last_sync_error"
    t.datetime "last_synced_at"
    t.string "name", null: false
    t.integer "position", default: 0, null: false
    t.string "provider", null: false
    t.string "refresh_token"
    t.boolean "synced", default: false, null: false
    t.datetime "token_expires_at"
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.boolean "visible", default: true, null: false
    t.index ["household_id", "position"], name: "index_calendar_sources_on_household_id_and_position"
    t.index ["household_id"], name: "index_calendar_sources_on_household_id"
    t.index ["provider"], name: "index_calendar_sources_on_provider"
    t.index ["user_id", "position"], name: "index_calendar_sources_on_user_id_and_position"
    t.index ["user_id"], name: "index_calendar_sources_on_user_id"
  end

  create_table "chore_categories", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "household_id", null: false
    t.string "name", null: false
    t.integer "position", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["household_id", "position"], name: "index_chore_categories_on_household_id_and_position"
    t.index ["household_id"], name: "index_chore_categories_on_household_id"
  end

  create_table "chore_imports", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "household_id", null: false
    t.datetime "imported_at"
    t.json "mapping"
    t.binary "source_file"
    t.string "source_filename"
    t.string "source_format", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.index ["household_id"], name: "index_chore_imports_on_household_id"
    t.index ["user_id"], name: "index_chore_imports_on_user_id"
  end

  create_table "chore_tasks", force: :cascade do |t|
    t.integer "chore_id", null: false
    t.datetime "created_at", null: false
    t.string "name", null: false
    t.integer "position", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["chore_id", "position"], name: "index_chore_tasks_on_chore_id_and_position"
    t.index ["chore_id"], name: "index_chore_tasks_on_chore_id"
  end

  create_table "chore_template_items", force: :cascade do |t|
    t.integer "chore_template_id", null: false
    t.datetime "created_at", null: false
    t.text "description"
    t.string "frequency", null: false
    t.string "name", null: false
    t.integer "position"
    t.json "tasks", default: [], null: false
    t.datetime "updated_at", null: false
    t.integer "weekday"
    t.index ["chore_template_id"], name: "index_chore_template_items_on_chore_template_id"
  end

  create_table "chore_templates", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "description"
    t.string "key", null: false
    t.string "name", null: false
    t.integer "position"
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_chore_templates_on_key", unique: true
    t.index ["position"], name: "index_chore_templates_on_position"
  end

  create_table "chores", force: :cascade do |t|
    t.integer "assignee_id"
    t.integer "chore_category_id"
    t.datetime "created_at", null: false
    t.date "daily_since"
    t.integer "default_weekday"
    t.date "default_weekday_started_on"
    t.text "description"
    t.string "frequency", default: "weekly", null: false
    t.integer "household_id", null: false
    t.datetime "last_completed_at"
    t.string "name", null: false
    t.datetime "updated_at", null: false
    t.index ["assignee_id"], name: "index_chores_on_assignee_id"
    t.index ["chore_category_id"], name: "index_chores_on_chore_category_id"
    t.index ["household_id", "name"], name: "index_chores_on_household_id_and_name"
    t.index ["household_id"], name: "index_chores_on_household_id"
  end

  create_table "collection_recipes", force: :cascade do |t|
    t.integer "collection_id", null: false
    t.datetime "created_at", null: false
    t.integer "recipe_id", null: false
    t.datetime "updated_at", null: false
    t.index ["collection_id"], name: "index_collection_recipes_on_collection_id"
    t.index ["recipe_id"], name: "index_collection_recipes_on_recipe_id"
  end

  create_table "collections", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.boolean "public"
    t.string "title"
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.index ["user_id"], name: "index_collections_on_user_id"
  end

  create_table "grocery_lists", force: :cascade do |t|
    t.boolean "checked"
    t.datetime "created_at", null: false
    t.integer "household_id", null: false
    t.integer "ingredient_id"
    t.boolean "manually_adjusted"
    t.text "meal_ids"
    t.string "note"
    t.integer "units"
    t.datetime "updated_at", null: false
    t.integer "user_id"
    t.date "week_of"
    t.index ["household_id"], name: "index_grocery_lists_on_household_id"
    t.index ["ingredient_id"], name: "index_grocery_lists_on_ingredient_id"
    t.index ["user_id"], name: "index_grocery_lists_on_user_id"
  end

  create_table "household_members", force: :cascade do |t|
    t.boolean "child"
    t.string "color", default: "olive", null: false
    t.datetime "created_at", null: false
    t.integer "household_id", null: false
    t.string "name"
    t.integer "role", default: 1, null: false
    t.integer "todo_minutes_per_week"
    t.datetime "updated_at", null: false
    t.integer "user_id"
    t.index ["household_id"], name: "index_household_members_on_household_id"
    t.index ["user_id"], name: "index_household_members_on_user_id", unique: true
  end

  create_table "households", force: :cascade do |t|
    t.bigint "ai_allowance_micros"
    t.boolean "ai_allowance_unlimited", default: false, null: false
    t.datetime "cancels_at"
    t.datetime "comped_until"
    t.datetime "created_at", null: false
    t.datetime "current_period_ends_at"
    t.json "excluded_planner_sections", default: [], null: false
    t.string "family_name"
    t.integer "family_size", default: 1, null: false
    t.integer "free_months_banked", default: 0, null: false
    t.boolean "launch_offer", default: false, null: false
    t.integer "minutes_per_day", default: 30, null: false
    t.text "mission_statement"
    t.integer "owner_id", null: false
    t.string "plan_interval"
    t.string "referral_code"
    t.datetime "renews_before_referrals_at"
    t.string "stripe_customer_id"
    t.string "stripe_subscription_id"
    t.string "subscription_status", default: "trialing", null: false
    t.string "time_zone"
    t.integer "todo_minutes_per_week", default: 420, null: false
    t.string "todo_time_period", default: "week", null: false
    t.datetime "trial_ends_at"
    t.string "trial_reminder_sent"
    t.datetime "updated_at", null: false
    t.integer "week_start_day", default: 1, null: false
    t.index ["owner_id"], name: "index_households_on_owner_id"
    t.index ["referral_code"], name: "index_households_on_referral_code", unique: true
    t.index ["stripe_customer_id"], name: "index_households_on_stripe_customer_id", unique: true
    t.index ["stripe_subscription_id"], name: "index_households_on_stripe_subscription_id", unique: true
    t.index ["subscription_status", "trial_ends_at"], name: "index_households_on_subscription_status_and_trial_ends_at"
  end

  create_table "identities", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "provider", null: false
    t.string "uid", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.index ["provider", "uid"], name: "index_identities_on_provider_and_uid", unique: true
    t.index ["user_id"], name: "index_identities_on_user_id"
  end

  create_table "ingredient_tags", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "ingredient_id", null: false
    t.integer "tag_id", null: false
    t.datetime "updated_at", null: false
    t.index ["ingredient_id"], name: "index_ingredient_tags_on_ingredient_id"
    t.index ["tag_id"], name: "index_ingredient_tags_on_tag_id"
  end

  create_table "ingredients", force: :cascade do |t|
    t.string "brand"
    t.datetime "created_at", null: false
    t.integer "created_by_id"
    t.string "family"
    t.boolean "favorite"
    t.string "former_user_email"
    t.integer "former_user_id"
    t.integer "household_id"
    t.string "ingredient"
    t.boolean "organic"
    t.integer "source_ingredient_id"
    t.float "unit_price"
    t.integer "unit_servings"
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_ingredients_on_created_by_id"
    t.index ["former_user_id"], name: "index_ingredients_on_former_user_id"
    t.index ["household_id"], name: "index_ingredients_on_household_id"
    t.index ["source_ingredient_id"], name: "index_ingredients_on_source_ingredient_id"
  end

  create_table "launch_subscribers", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "email", null: false
    t.string "unsubscribe_token", null: false
    t.datetime "unsubscribed_at"
    t.datetime "updated_at", null: false
    t.index ["email"], name: "index_launch_subscribers_on_email", unique: true
    t.index ["unsubscribe_token"], name: "index_launch_subscribers_on_unsubscribe_token", unique: true
  end

  create_table "meal_assignments", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "household_member_id", null: false
    t.integer "meal_id", null: false
    t.datetime "updated_at", null: false
    t.index ["household_member_id"], name: "index_meal_assignments_on_household_member_id"
    t.index ["meal_id", "household_member_id"], name: "index_meal_assignments_on_meal_id_and_household_member_id", unique: true
    t.index ["meal_id"], name: "index_meal_assignments_on_meal_id"
  end

  create_table "meals", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.date "date"
    t.integer "household_id", null: false
    t.string "meal_name"
    t.string "note"
    t.integer "recipe_id"
    t.integer "recurring_meal_id"
    t.integer "servings"
    t.datetime "updated_at", null: false
    t.integer "user_id"
    t.index ["household_id"], name: "index_meals_on_household_id"
    t.index ["recipe_id"], name: "index_meals_on_recipe_id"
    t.index ["recurring_meal_id"], name: "index_meals_on_recurring_meal_id"
    t.index ["user_id"], name: "index_meals_on_user_id"
  end

  create_table "nutrition_facts", force: :cascade do |t|
    t.integer "calories"
    t.datetime "created_at", null: false
    t.integer "ingredient_id", null: false
    t.float "protein"
    t.float "serving_size"
    t.string "serving_unit"
    t.float "total_carb"
    t.float "total_fat"
    t.datetime "updated_at", null: false
    t.index ["ingredient_id"], name: "index_nutrition_facts_on_ingredient_id"
  end

  create_table "receipt_scans", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "error_detail"
    t.text "error_message"
    t.integer "household_id", null: false
    t.json "items"
    t.string "source_content_type"
    t.binary "source_file"
    t.string "status", default: "pending", null: false
    t.string "store_name"
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.date "week_of", null: false
    t.index ["household_id"], name: "index_receipt_scans_on_household_id"
    t.index ["user_id"], name: "index_receipt_scans_on_user_id"
  end

  create_table "recipe_components", force: :cascade do |t|
    t.integer "component_recipe_id", null: false
    t.datetime "created_at", null: false
    t.integer "instruction_position"
    t.float "multiplier", default: 1.0, null: false
    t.integer "parent_recipe_id", null: false
    t.integer "position"
    t.datetime "updated_at", null: false
    t.index ["component_recipe_id"], name: "index_recipe_components_on_component_recipe_id"
    t.index ["parent_recipe_id", "component_recipe_id"], name: "index_recipe_components_uniqueness", unique: true
    t.index ["parent_recipe_id", "instruction_position"], name: "index_recipe_components_on_parent_and_instruction_position"
    t.index ["parent_recipe_id"], name: "index_recipe_components_on_parent_recipe_id"
  end

  create_table "recipe_import_jobs", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "current_step"
    t.text "error_detail"
    t.text "error_message"
    t.string "failed_step"
    t.json "matched_ingredients"
    t.integer "progress", default: 0
    t.integer "recipe_id"
    t.json "scraped_data"
    t.string "source_content_type"
    t.binary "source_file"
    t.string "status", default: "pending", null: false
    t.integer "total_steps", default: 5
    t.datetime "updated_at", null: false
    t.string "url"
    t.integer "user_id"
    t.index ["user_id"], name: "index_recipe_import_jobs_on_user_id"
  end

  create_table "recipe_ingredients", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "ingredient_id", null: false
    t.boolean "optional", default: false, null: false
    t.string "preparation"
    t.float "quantity"
    t.integer "recipe_id", null: false
    t.string "unit"
    t.datetime "updated_at", null: false
    t.index ["ingredient_id"], name: "index_recipe_ingredients_on_ingredient_id"
    t.index ["recipe_id"], name: "index_recipe_ingredients_on_recipe_id"
  end

  create_table "recipe_tags", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "recipe_id", null: false
    t.integer "tag_id", null: false
    t.datetime "updated_at", null: false
    t.index ["recipe_id"], name: "index_recipe_tags_on_recipe_id"
    t.index ["tag_id"], name: "index_recipe_tags_on_tag_id"
  end

  create_table "recipes", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "description"
    t.boolean "featured", default: false, null: false
    t.string "former_user_email"
    t.integer "former_user_id"
    t.integer "servings"
    t.integer "source_recipe_id"
    t.string "title"
    t.datetime "updated_at", null: false
    t.integer "user_id"
    t.string "visibility", default: "private", null: false
    t.index ["former_user_id"], name: "index_recipes_on_former_user_id"
    t.index ["source_recipe_id"], name: "index_recipes_on_source_recipe_id"
    t.index ["user_id", "visibility"], name: "index_recipes_on_user_id_and_visibility"
    t.index ["user_id"], name: "index_recipes_on_user_id"
    t.index ["visibility"], name: "index_recipes_on_visibility"
  end

  create_table "recurring_meal_assignments", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "household_member_id", null: false
    t.integer "recurring_meal_id", null: false
    t.datetime "updated_at", null: false
    t.index ["household_member_id"], name: "index_recurring_meal_assignments_on_household_member_id"
    t.index ["recurring_meal_id", "household_member_id"], name: "index_recurring_meal_assignments_on_rule_and_member", unique: true
    t.index ["recurring_meal_id"], name: "index_recurring_meal_assignments_on_recurring_meal_id"
  end

  create_table "recurring_meal_occurrences", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.date "date", null: false
    t.integer "meal_id"
    t.integer "recurring_meal_id", null: false
    t.datetime "updated_at", null: false
    t.index ["meal_id"], name: "index_recurring_meal_occurrences_on_meal_id"
    t.index ["recurring_meal_id", "date"], name: "index_recurring_meal_occurrences_on_recurring_meal_id_and_date", unique: true
    t.index ["recurring_meal_id"], name: "index_recurring_meal_occurrences_on_recurring_meal_id"
  end

  create_table "recurring_meals", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.text "days_of_week"
    t.date "end_date"
    t.integer "household_id", null: false
    t.integer "interval_days"
    t.string "meal_name", null: false
    t.string "pattern_type", default: "interval", null: false
    t.integer "recipe_id", null: false
    t.integer "servings"
    t.date "start_date", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.index ["household_id"], name: "index_recurring_meals_on_household_id"
    t.index ["recipe_id"], name: "index_recurring_meals_on_recipe_id"
    t.index ["user_id"], name: "index_recurring_meals_on_user_id"
  end

  create_table "referrals", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "paid_at"
    t.datetime "qualifies_at"
    t.integer "referred_id", null: false
    t.integer "referrer_id", null: false
    t.datetime "rewarded_at"
    t.string "stripe_invoice_id"
    t.datetime "updated_at", null: false
    t.datetime "voided_at"
    t.index ["qualifies_at"], name: "index_referrals_on_qualifies_at"
    t.index ["referred_id"], name: "index_referrals_on_referred_id", unique: true
    t.index ["referrer_id"], name: "index_referrals_on_referrer_id"
  end

  create_table "restock_categories", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "household_id", null: false
    t.string "name", null: false
    t.integer "position", default: 0, null: false
    t.datetime "updated_at", null: false
    t.index ["household_id", "position"], name: "index_restock_categories_on_household_id_and_position"
  end

  create_table "restock_item_ingredients", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "ingredient_id", null: false
    t.boolean "linked", default: true, null: false
    t.integer "restock_item_id", null: false
    t.datetime "updated_at", null: false
    t.index ["ingredient_id"], name: "index_restock_item_ingredients_on_ingredient_id"
    t.index ["restock_item_id", "ingredient_id"], name: "idx_on_restock_item_id_ingredient_id_6ea993f60f", unique: true
    t.index ["restock_item_id"], name: "index_restock_item_ingredients_on_restock_item_id"
  end

  create_table "restock_item_stores", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "restock_item_id", null: false
    t.integer "store_id", null: false
    t.datetime "updated_at", null: false
    t.index ["restock_item_id", "store_id"], name: "index_restock_item_stores_on_restock_item_id_and_store_id", unique: true
    t.index ["restock_item_id"], name: "index_restock_item_stores_on_restock_item_id"
    t.index ["store_id"], name: "index_restock_item_stores_on_store_id"
  end

  create_table "restock_items", force: :cascade do |t|
    t.string "brand"
    t.datetime "created_at", null: false
    t.integer "household_id", null: false
    t.datetime "last_date_checked_restocked"
    t.datetime "last_date_checked_stocked"
    t.date "last_restocked"
    t.string "name", null: false
    t.integer "position", default: 0, null: false
    t.boolean "restock", default: false, null: false
    t.integer "restock_category_id", null: false
    t.boolean "stocked", default: false, null: false
    t.string "store"
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.index ["restock_category_id", "position"], name: "index_restock_items_on_restock_category_id_and_position"
    t.index ["restock_category_id"], name: "index_restock_items_on_restock_category_id"
  end

  create_table "steps", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "instruction_position"
    t.integer "position"
    t.integer "recipe_id", null: false
    t.datetime "updated_at", null: false
    t.index ["recipe_id", "instruction_position"], name: "index_steps_on_recipe_id_and_instruction_position"
    t.index ["recipe_id"], name: "index_steps_on_recipe_id"
  end

  create_table "stores", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "household_id", null: false
    t.string "name", null: false
    t.datetime "updated_at", null: false
    t.index ["household_id", "name"], name: "index_stores_on_household_id_and_name", unique: true
    t.index ["household_id"], name: "index_stores_on_household_id"
  end

  create_table "stripe_events", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "event_id", null: false
    t.string "event_type", null: false
    t.datetime "updated_at", null: false
    t.index ["event_id"], name: "index_stripe_events_on_event_id", unique: true
  end

  create_table "support_requests", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "email", null: false
    t.integer "household_id"
    t.text "message", null: false
    t.string "page_path"
    t.datetime "resolved_at"
    t.integer "resolved_by_id"
    t.string "source", default: "web", null: false
    t.string "subject", null: false
    t.string "topic", null: false
    t.datetime "updated_at", null: false
    t.string "user_agent"
    t.integer "user_id"
    t.text "what_they_expected"
    t.text "what_they_were_doing"
    t.index ["household_id"], name: "index_support_requests_on_household_id"
    t.index ["resolved_at", "created_at"], name: "index_support_requests_on_resolved_at_and_created_at"
    t.index ["resolved_by_id"], name: "index_support_requests_on_resolved_by_id"
    t.index ["user_id"], name: "index_support_requests_on_user_id"
  end

  create_table "tags", force: :cascade do |t|
    t.string "color"
    t.datetime "created_at", null: false
    t.integer "household_id"
    t.string "tag"
    t.datetime "updated_at", null: false
    t.integer "user_id"
    t.index ["household_id", "tag"], name: "index_tags_on_household_id_and_tag", unique: true
    t.index ["household_id"], name: "index_tags_on_household_id"
    t.index ["user_id"], name: "index_tags_on_user_id"
  end

  create_table "todo_taggings", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "todo_id", null: false
    t.integer "todo_tag_id", null: false
    t.datetime "updated_at", null: false
    t.index ["todo_id", "todo_tag_id"], name: "index_todo_taggings_on_todo_id_and_todo_tag_id", unique: true
    t.index ["todo_id"], name: "index_todo_taggings_on_todo_id"
    t.index ["todo_tag_id"], name: "index_todo_taggings_on_todo_tag_id"
  end

  create_table "todo_tags", force: :cascade do |t|
    t.string "color", null: false
    t.datetime "created_at", null: false
    t.integer "household_id", null: false
    t.string "name", null: false
    t.datetime "updated_at", null: false
    t.index ["household_id", "name"], name: "index_todo_tags_on_household_id_and_name", unique: true
    t.index ["household_id"], name: "index_todo_tags_on_household_id"
  end

  create_table "todos", force: :cascade do |t|
    t.integer "actual_time_to_complete"
    t.integer "assignee_id"
    t.boolean "completed", default: false, null: false
    t.datetime "created_at", null: false
    t.text "description"
    t.datetime "end_date"
    t.integer "estimated_time_to_complete"
    t.integer "household_id", null: false
    t.date "planned_week"
    t.integer "position", default: 0, null: false
    t.integer "priority", null: false
    t.datetime "start_date"
    t.string "status", default: "todo", null: false
    t.string "title", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.index ["assignee_id"], name: "index_todos_on_assignee_id"
    t.index ["household_id", "status", "planned_week"], name: "index_todos_on_household_id_and_status_and_planned_week"
    t.index ["household_id", "status", "position"], name: "index_todos_on_household_id_and_status_and_position"
    t.index ["household_id", "status", "start_date"], name: "index_todos_on_household_id_and_status_and_start_date"
    t.index ["household_id", "status"], name: "index_todos_on_household_id_and_status"
    t.index ["household_id"], name: "index_todos_on_household_id"
    t.index ["user_id", "status", "position"], name: "index_todos_on_user_id_and_status_and_position"
    t.index ["user_id", "status", "start_date"], name: "index_todos_on_user_id_and_status_and_start_date"
    t.index ["user_id", "status"], name: "index_todos_on_user_id_and_status"
    t.index ["user_id"], name: "index_todos_on_user_id"
  end

  create_table "user_favorites", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "recipe_id", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id", null: false
    t.index ["recipe_id"], name: "index_user_favorites_on_recipe_id"
    t.index ["user_id", "recipe_id"], name: "index_user_favorites_on_user_id_and_recipe_id", unique: true
    t.index ["user_id"], name: "index_user_favorites_on_user_id"
  end

  create_table "users", force: :cascade do |t|
    t.boolean "app_admin", default: false, null: false
    t.boolean "awaiting_first_password", default: false, null: false
    t.boolean "compact_meals_view", default: false, null: false
    t.datetime "created_at", null: false
    t.string "email", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.datetime "marketing_opted_in_at"
    t.datetime "remember_created_at"
    t.datetime "reset_password_sent_at"
    t.string "reset_password_token"
    t.string "theme", default: "light", null: false
    t.datetime "updated_at", null: false
    t.index ["email"], name: "index_users_on_email", unique: true
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
  end

  create_table "weekly_chores", force: :cascade do |t|
    t.integer "assignee_id"
    t.integer "chore_id", null: false
    t.boolean "completed", default: false, null: false
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.integer "household_id", null: false
    t.integer "position", default: 0, null: false
    t.date "scheduled_date"
    t.boolean "skipped", default: false, null: false
    t.datetime "updated_at", null: false
    t.date "week_start", null: false
    t.index ["assignee_id"], name: "index_weekly_chores_on_assignee_id"
    t.index ["chore_id", "week_start", "scheduled_date"], name: "index_weekly_chores_on_chore_week_and_date", unique: true
    t.index ["chore_id"], name: "index_weekly_chores_on_chore_id"
    t.index ["household_id", "week_start", "scheduled_date"], name: "idx_on_household_id_week_start_scheduled_date_a8aa11feb7"
    t.index ["household_id", "week_start"], name: "index_weekly_chores_on_household_id_and_week_start"
    t.index ["household_id"], name: "index_weekly_chores_on_household_id"
  end

  create_table "weekly_plan_sections", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "key", null: false
    t.string "status", default: "not_started", null: false
    t.datetime "status_changed_at"
    t.datetime "updated_at", null: false
    t.integer "updated_by_id"
    t.integer "weekly_plan_id", null: false
    t.index ["updated_by_id"], name: "index_weekly_plan_sections_on_updated_by_id"
    t.index ["weekly_plan_id", "key"], name: "index_weekly_plan_sections_on_weekly_plan_id_and_key", unique: true
    t.index ["weekly_plan_id"], name: "index_weekly_plan_sections_on_weekly_plan_id"
  end

  create_table "weekly_plans", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.boolean "currently_planning", default: false, null: false
    t.integer "household_id", null: false
    t.datetime "planning_completed_at"
    t.datetime "planning_last_active_at"
    t.integer "planning_seconds", default: 0, null: false
    t.datetime "planning_started_at"
    t.datetime "updated_at", null: false
    t.date "week_start", null: false
    t.index ["household_id", "week_start"], name: "index_weekly_plans_on_household_id_and_week_start", unique: true
    t.index ["household_id"], name: "index_weekly_plans_on_household_id"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "admin_actions", "households", on_delete: :nullify
  add_foreign_key "admin_actions", "users", column: "admin_id"
  add_foreign_key "ai_usages", "households", on_delete: :nullify
  add_foreign_key "ai_usages", "users", on_delete: :nullify
  add_foreign_key "beta_invites", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "beta_invites", "users", column: "redeemed_by_id", on_delete: :nullify
  add_foreign_key "calendar_events", "calendar_sources"
  add_foreign_key "calendar_events", "households"
  add_foreign_key "calendar_events", "users"
  add_foreign_key "calendar_sources", "households"
  add_foreign_key "calendar_sources", "users"
  add_foreign_key "chore_categories", "households"
  add_foreign_key "chore_imports", "households"
  add_foreign_key "chore_imports", "users"
  add_foreign_key "chore_tasks", "chores"
  add_foreign_key "chore_template_items", "chore_templates", on_delete: :cascade
  add_foreign_key "chores", "chore_categories"
  add_foreign_key "chores", "household_members", column: "assignee_id"
  add_foreign_key "chores", "households"
  add_foreign_key "collection_recipes", "collections"
  add_foreign_key "collection_recipes", "recipes"
  add_foreign_key "collections", "users"
  add_foreign_key "grocery_lists", "households"
  add_foreign_key "grocery_lists", "ingredients"
  add_foreign_key "grocery_lists", "users"
  add_foreign_key "household_members", "households"
  add_foreign_key "household_members", "users"
  add_foreign_key "households", "users", column: "owner_id"
  add_foreign_key "identities", "users", on_delete: :cascade
  add_foreign_key "ingredient_tags", "ingredients"
  add_foreign_key "ingredient_tags", "tags"
  add_foreign_key "ingredients", "households"
  add_foreign_key "ingredients", "ingredients", column: "source_ingredient_id"
  add_foreign_key "ingredients", "users", column: "created_by_id"
  add_foreign_key "meal_assignments", "household_members"
  add_foreign_key "meal_assignments", "meals"
  add_foreign_key "meals", "households"
  add_foreign_key "meals", "recipes"
  add_foreign_key "meals", "recurring_meals"
  add_foreign_key "meals", "users"
  add_foreign_key "nutrition_facts", "ingredients"
  add_foreign_key "receipt_scans", "households"
  add_foreign_key "receipt_scans", "users"
  add_foreign_key "recipe_components", "recipes", column: "component_recipe_id"
  add_foreign_key "recipe_components", "recipes", column: "parent_recipe_id"
  add_foreign_key "recipe_import_jobs", "users"
  add_foreign_key "recipe_ingredients", "ingredients"
  add_foreign_key "recipe_ingredients", "recipes"
  add_foreign_key "recipe_tags", "recipes"
  add_foreign_key "recipe_tags", "tags"
  add_foreign_key "recipes", "recipes", column: "source_recipe_id"
  add_foreign_key "recipes", "users"
  add_foreign_key "recurring_meal_assignments", "household_members"
  add_foreign_key "recurring_meal_assignments", "recurring_meals"
  add_foreign_key "recurring_meal_occurrences", "meals"
  add_foreign_key "recurring_meal_occurrences", "recurring_meals"
  add_foreign_key "recurring_meals", "households"
  add_foreign_key "recurring_meals", "recipes"
  add_foreign_key "recurring_meals", "users"
  add_foreign_key "referrals", "households", column: "referred_id"
  add_foreign_key "referrals", "households", column: "referrer_id"
  add_foreign_key "restock_categories", "households"
  add_foreign_key "restock_item_ingredients", "ingredients"
  add_foreign_key "restock_item_ingredients", "restock_items"
  add_foreign_key "restock_item_stores", "restock_items"
  add_foreign_key "restock_item_stores", "stores"
  add_foreign_key "restock_items", "households"
  add_foreign_key "restock_items", "restock_categories"
  add_foreign_key "restock_items", "users"
  add_foreign_key "steps", "recipes"
  add_foreign_key "stores", "households"
  add_foreign_key "support_requests", "households", on_delete: :nullify
  add_foreign_key "support_requests", "users", column: "resolved_by_id", on_delete: :nullify
  add_foreign_key "support_requests", "users", on_delete: :nullify
  add_foreign_key "tags", "households"
  add_foreign_key "tags", "users"
  add_foreign_key "todo_taggings", "todo_tags"
  add_foreign_key "todo_taggings", "todos"
  add_foreign_key "todo_tags", "households"
  add_foreign_key "todos", "household_members", column: "assignee_id"
  add_foreign_key "todos", "households"
  add_foreign_key "todos", "users"
  add_foreign_key "user_favorites", "recipes"
  add_foreign_key "user_favorites", "users"
  add_foreign_key "weekly_chores", "chores"
  add_foreign_key "weekly_chores", "household_members", column: "assignee_id"
  add_foreign_key "weekly_chores", "households"
  add_foreign_key "weekly_plan_sections", "users", column: "updated_by_id"
  add_foreign_key "weekly_plan_sections", "weekly_plans"
  add_foreign_key "weekly_plans", "households"
end
