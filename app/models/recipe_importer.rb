class RecipeImporter
  # What the user is told when there's neither an ingredient nor a step to
  # show for a page or a file — in their terms, with what to try next.
  NO_RECIPE_ON_PAGE = "We couldn't find a recipe on that page. If the recipe is there, you can still bring it in " \
                      "from a file: save the page as a PDF (in most browsers, Print → Save as PDF) or take a " \
                      "screenshot, then upload it under \"Take a photo or upload a file.\"".freeze
  NO_RECIPE_IN_FILE = "We couldn't find a recipe in that file. A clear photo or PDF showing the ingredients " \
                      "and the steps works best.".freeze

  def initialize(import_job)
    @job = import_job
  end

  def perform
    begin
      # Step 1: Fetch HTML
      @job.update_progress(:fetching_html)
      scraper = RecipeScraper.new(@job.url)
      scraped_data = scraper.scrape

      # A recipe written out in a blog post has nothing to scrape — no
      # schema.org data, no recipe-plugin markup — so the page's text is read
      # by the AI instead.
      if scraped_data[:ingredients].blank? || scraped_data[:steps].blank?
        scraped_data = read_page_with_ai(scraper, scraped_data)
      end

      # Log what we scraped for debugging
      Rails.logger.info "=== SCRAPED DATA ==="
      Rails.logger.info "Title: #{scraped_data[:title]}"
      Rails.logger.info "Description: #{scraped_data[:description]&.truncate(100)}"
      Rails.logger.info "Servings: #{scraped_data[:servings]}"
      Rails.logger.info "Ingredients (#{scraped_data[:ingredients]&.length || 0}): #{scraped_data[:ingredients]&.first(3)&.join(', ')}"
      Rails.logger.info "Steps (#{scraped_data[:steps]&.length || 0}): #{scraped_data[:steps]&.first&.truncate(50)}"

      @job.update!(scraped_data: scraped_data)

      # Step 2: Parse recipe structure
      @job.update_progress(:parsing_recipe)
      validate_scraped_data(scraped_data, not_found: NO_RECIPE_ON_PAGE)

      # Step 3: Match ingredients, then hand over to the user. The rest of
      # the pipeline runs in #resume_after_confirmation once they've
      # confirmed which matches to keep.
      match_ingredients_and_pause(scraped_data)
    rescue => e
      Rails.logger.error "=== IMPORT ERROR ==="
      Rails.logger.error e.message
      Rails.logger.error e.backtrace.join("\n")

      record_failure(e)
      raise
    end
  end

  # The upload waits on the import (source_file) until this runs on the
  # worker; it's cleared once read, whether or not extraction succeeds.
  def perform_from_file
    begin
      # Step 1: Extract recipe from file via Claude
      @job.update_progress(:fetching_html) # reuse status — "Fetching file"

      file_data, content_type = @job.source_file, @job.source_content_type
      raise "The uploaded file is no longer available — please upload it again." if file_data.blank?
      @job.update!(source_file: nil)

      # Build a temporary file-like object from the raw bytes
      file_io = StringIO.new(file_data)
      file_io.define_singleton_method(:content_type) { content_type }
      file_io.define_singleton_method(:rewind) { seek(0) }

      scraped_data = RecipeFileExtractor.new(file_io, budget: ai_budget).extract

      Rails.logger.info "=== FILE EXTRACTED DATA ==="
      Rails.logger.info "Title: #{scraped_data[:title]}"
      Rails.logger.info "Servings: #{scraped_data[:servings]}"
      Rails.logger.info "Ingredients (#{scraped_data[:ingredients]&.length || 0})"
      Rails.logger.info "Steps (#{scraped_data[:steps]&.length || 0})"

      @job.update!(scraped_data: scraped_data)

      # Steps 2–5 are identical to the URL import flow
      @job.update_progress(:parsing_recipe)
      validate_scraped_data(scraped_data, not_found: NO_RECIPE_IN_FILE)

      match_ingredients_and_pause(scraped_data)
    rescue => e
      Rails.logger.error "=== FILE IMPORT ERROR ==="
      Rails.logger.error e.message
      Rails.logger.error e.backtrace.join("\n")

      record_failure(e)
      raise
    end
  end

  # Picks the import back up once the user has confirmed their ingredient
  # matches. Everything needed is on the job already (scraped_data and the
  # confirmed matched_ingredients), so this works from a fresh request —
  # no re-fetch or re-upload.
  def resume_after_confirmation
    # Already saved (a repeat run) — don't make a second copy.
    return @job.saved_recipe if @job.saved_recipe

    scraped_data    = @job.scraped_data.deep_symbolize_keys
    matched_results = self.class.deserialize_results(@job.matched_ingredients)

    # Step 4: Families for everything, nutrition estimates for the new ones.
    # Matching is settled by now — the user decided — so nothing here
    # re-points an ingredient at a different match.
    @job.update_progress(:resolving_with_ai, 0, matched_results.length)
    classify_and_estimate_nutrition(matched_results)

    # Step 5: Create recipe in database
    @job.update_progress(:creating_recipe)
    recipe = create_recipe(scraped_data, matched_results)

    @job.update!(
      status: :completed,
      recipe_id: recipe.id,
      progress: 100,
      current_step: 'Import completed!'
    )

    recipe
  rescue => e
    Rails.logger.error "=== IMPORT RESUME ERROR ==="
    Rails.logger.error e.message
    Rails.logger.error e.backtrace.join("\n")

    # Anything that goes wrong once the recipe is committed (create_recipe
    # sets @recipe inside its transaction) isn't a failed import — the
    # recipe is there. Record the import as completed rather than showing
    # an error for a recipe that was saved anyway.
    if @recipe && Recipe.exists?(@recipe.id)
      Rails.logger.error "Recipe ##{@recipe.id} was already saved — marking import ##{@job.id} completed"
      @job.update!(status: :completed, recipe_id: @recipe.id, progress: 100,
                   current_step: 'Import completed!', error_message: nil)
      return @recipe
    end

    record_failure(e)
    raise
  end

  # The match rows are persisted across the confirmation pause, so they have
  # to survive a JSON round trip. Ingredients are stored by id and re-looked
  # up rather than serialized whole.
  # Whether a parsed line has an ingredient in it. One that's only an amount
  # ("2 cups", "1 (15 oz) can" — a page that puts the ingredient on the next
  # line) parses to a blank name, and one that's only punctuation and
  # descriptors ("2 tbsp. fresh chopped") to a name like "."; neither is an
  # ingredient. Any letter counts, not just a–z, so "味噌" is kept.
  def self.names_an_ingredient?(parsed)
    parsed[:name].to_s.match?(/[[:alpha:]]/)
  end

  # What the user is told when the AI allowance is used up, here or before
  # an import starts (RecipeImportsController).
  def self.limit_message(limit)
    "#{limit.user_message} Recipes can still be added by hand."
  end

  def self.deserialize_results(raw)
    rows = Array(raw).select { |row| row.is_a?(Hash) }
    by_id = Ingredient.where(id: rows.filter_map { |row| row['match_id'] }).index_by(&:id)

    rows.map do |row|
      {
        parsed:     (row['parsed'] || {}).symbolize_keys,
        match:      by_id[row['match_id']],
        confidence: row['confidence'] || 0.0,
        method:     row['method'],
        confirmed:  row['confirmed'],
        family:     row['family'],
        nutrition:  row['nutrition']
      }
    end
  end

  private

  # Marks the import failed on the step it was on (for the progress list).
  # Claude being unavailable is shown as the import being unavailable; the
  # API's own error is kept for admins (error_detail). A used-up AI
  # allowance says so, and when it resets.
  def record_failure(error)
    message =
      case error
      when ClaudeUnavailableError then ClaudeUnavailableError.user_message("Recipe import")
      when AiBudget::LimitReached then self.class.limit_message(error)
      else error.message
      end
    @job.update!(
      failed_step: @job.status,
      status: :failed,
      error_message: message,
      error_detail: (error.message if error.is_a?(ClaudeUnavailableError)),
      current_step: "Error: #{message}"
    )
  end

  # Steps 3a/3b: fuzzy match, then let the AI take a pass at whatever came
  # back weak — so the confirmation screen shows our best proposal rather
  # than one the AI would have quietly overruled afterwards.
  def match_ingredients_and_pause(scraped_data)
    @job.update_progress(:matching_ingredients, 0, scraped_data[:ingredients].length)
    matched_results = match_ingredients(scraped_data[:ingredients])
    resolve_matches_with_ai(matched_results)

    @job.update!(
      matched_ingredients: serialize_results(matched_results),
      status:              :awaiting_confirmation,
      progress:            scraped_data[:ingredients].length,
      current_step:        'Confirm ingredient matches'
    )

    matched_results
  end

  def serialize_results(results)
    results.map do |result|
      {
        'parsed'     => result[:parsed].stringify_keys,
        'match_id'   => result[:match]&.id,
        'match_name' => result[:match]&.ingredient,
        'confidence' => result[:confidence],
        'method'     => result[:method],
        'confirmed'  => result[:confirmed],
        'family'     => result[:family],
        'nutrition'  => result[:nutrition]
      }
    end
  end

  # The page's text (RecipeScraper#page_text) read by Claude, filling in for
  # what scraping didn't find. Whatever was scraped is kept where the AI has
  # nothing better — the image, or a title — and a partial read still counts:
  # the other half may have been scraped. Whatever is missing after that (a
  # page with too little text to hold a recipe, or none the AI can find) is
  # for validate_scraped_data to report.
  def read_page_with_ai(scraper, scraped_data)
    text = scraper.page_text
    return scraped_data unless RecipePageExtractor.readable?(text)

    Rails.logger.info "=== No full recipe to scrape at #{@job.url} — reading the page's text with AI ==="
    read = RecipePageExtractor.new(text, budget: ai_budget).extract

    scraped_data.merge(read) { |_key, scraped, from_page| from_page.presence || scraped }
  end

  def validate_scraped_data(data, not_found:)
    raise not_found if data[:ingredients].blank? && data[:steps].blank?

    errors = []
    errors << "No title found" if data[:title].blank?
    errors << "No ingredients found (#{data[:ingredients]&.length || 0} ingredients)" if data[:ingredients].blank? || data[:ingredients].empty?
    errors << "No steps found (#{data[:steps]&.length || 0} steps)" if data[:steps].blank? || data[:steps].empty?

    if errors.any?
      raise errors.join(". ")
    end
  end

  def match_ingredients(ingredient_strings)
    parser = IngredientParser.new
    own_matcher   = IngredientMatcher.new(household_ingredients)
    other_matcher = IngredientMatcher.new(other_ingredients)

    ingredient_strings.each_with_index.filter_map do |ing_str, index|
      parsed = parser.parse(ing_str)
      @job.update!(progress: index + 1)
      # Nothing to match or create — skipped, rather than shown on the
      # confirmation screen (see .names_an_ingredient?).
      next unless self.class.names_an_ingredient?(parsed)

      # The household's own library first; failing that, anyone's — which
      # create_recipe copies into the household rather than linking to.
      match_result = own_matcher.find_or_suggest(parsed)
      match_result = other_matcher.find_or_suggest(parsed) unless match_result[:match]

      {
        parsed: parsed,
        match: match_result[:match],
        confidence: match_result[:confidence],
        method: match_result[:method],
        family: nil,
        nutrition: nil
      }
    end
  end

  # Gives the AI a shot at the ingredients fuzzy matching couldn't place, so
  # the user confirms the strongest proposal we can make. Runs before the
  # confirmation gate — afterwards the user's decisions are final.
  def resolve_matches_with_ai(matched_results)
    ai = IngredientAssistant.new(budget: ai_budget, feature: :recipe_import)
    own_matcher   = IngredientMatcher.new(household_ingredients)
    other_matcher = IngredientMatcher.new(other_ingredients)

    # Handle unmatched ingredients (low confidence)
    unmatched = matched_results.select { |r| r[:confidence] < 0.7 }
    if unmatched.any?
      Rails.logger.info "=== Resolving #{unmatched.length} unmatched ingredients with AI ==="

      # Give the AI a relevant shortlist per ingredient (via the same
      # fuzzy/Levenshtein ranking IngredientMatcher already uses) instead of
      # one arbitrary sample shared across all of them.
      unmatched_with_candidates = unmatched.map do |r|
        {
          ingredient: r[:parsed],
          candidates: (own_matcher.candidates_for(r[:parsed][:search_name], limit: 10) +
                       other_matcher.candidates_for(r[:parsed][:search_name], limit: 10)).uniq(&:downcase).first(10)
        }
      end

      ai_resolutions = ai.resolve_ingredients(unmatched_with_candidates)

      candidates_by_original = unmatched_with_candidates.each_with_object({}) do |entry, memo|
        memo[entry[:ingredient][:original]] = entry[:candidates]
      end

      # Update matched_results with AI suggestions
      ai_resolutions.each do |resolution|
        result = unmatched.find { |r| r[:parsed][:original] == resolution['original'] }
        next unless result

        if resolution['action'] == 'match' && resolution['match_name']
          allowed_candidates = candidates_by_original[resolution['original']] || []

          if allowed_candidates.any? { |candidate| candidate.casecmp?(resolution['match_name']) }
            by_name = ->(scope) { scope.find_by('LOWER(ingredient) = ?', resolution['match_name'].downcase) }
            ingredient = by_name.(household_ingredients) || by_name.(other_ingredients)
            if ingredient
              result[:match] = ingredient
              result[:confidence] = 0.75
              result[:method] = 'ai_match'
            end
          else
            Rails.logger.warn "AI suggested match_name #{resolution['match_name'].inspect} for #{resolution['original'].inspect} that wasn't in its candidate list — ignoring"
          end
        end

        # Use AI's family suggestion if available
        result[:family] = resolution['family'] if Ingredient::FAMILIES.key?(resolution['family'])
      end
    end
  end

  # Post-confirmation work: every ingredient needs a family, and the ones the
  # user left unconfirmed are about to be created, so they need nutrition too.
  def classify_and_estimate_nutrition(matched_results)
    ai = IngredientAssistant.new(budget: ai_budget, feature: :recipe_import)

    # Get all ingredients that need families (both matched and unmatched)
    all_ingredients = matched_results.map { |r| r[:parsed] }

    # Classify families for ALL ingredients
    Rails.logger.info "=== Classifying families for #{all_ingredients.length} ingredients ==="
    family_classifications = ai.classify_ingredient_families(all_ingredients)

    # Apply family classifications — without clobbering a family the AI
    # resolution step already picked during matching.
    matched_results.each do |result|
      next if result[:family].present?

      classification = family_classifications.find { |c| c['name'] == result[:parsed][:name] }
      if Ingredient::FAMILIES.key?(classification&.dig('family'))
        result[:family] = classification['family']
      else
        # Use programmatic fallback if AI didn't classify
        result[:family] = ai.send(:guess_family_programmatically, result[:parsed][:name])
      end
      Rails.logger.info "Ingredient: #{result[:parsed][:name]} -> Family: #{result[:family]}, Match: #{result[:match]&.ingredient || 'NEW'}"
    end

    # Estimate nutrition facts for NEW ingredients only (ones without a match)
    new_ingredients = matched_results.select { |r| r[:match].nil? }
    Rails.logger.info "=== Found #{new_ingredients.length} NEW ingredients that need nutrition facts ==="

    if new_ingredients.any?
      new_ingredients.each { |r| Rails.logger.info "  - #{r[:parsed][:name]} (family: #{r[:family]})" }

      ingredients_for_nutrition = new_ingredients.map do |r|
        { name: r[:parsed][:name], family: r[:family] }
      end

      nutrition_estimates = ai.estimate_nutrition_facts(ingredients_for_nutrition)
      Rails.logger.info "Got #{nutrition_estimates.length} nutrition estimates back from AI"

      # Apply nutrition estimates
      new_ingredients.each do |result|
        # Match by comparing the parsed name with nutrition estimate name
        # The AI's estimates come back as JSON (string keys) and the offline
        # fallback's as symbol keys — read either, and don't let the AI's
        # capitalisation of the name lose the match.
        ingredient_name = result[:parsed][:name]
        nutrition = nutrition_estimates.find do |n|
          n.is_a?(Hash) && n.with_indifferent_access[:name].to_s.strip.casecmp?(ingredient_name.to_s.strip)
        end

        if nutrition
          Rails.logger.info "Applied nutrition for #{ingredient_name}: #{nutrition.inspect}"
          result[:nutrition] = nutrition
        else
          Rails.logger.warn "No nutrition estimate found for #{ingredient_name}"
          # If no match found, use fallback
          result[:nutrition] = ai.send(:fallback_nutrition_estimate, ingredient_name, result[:family])
        end
      end
    else
      Rails.logger.info "No new ingredients need nutrition facts"
    end
  end

  def create_recipe(scraped_data, matched_results)
    ActiveRecord::Base.transaction do
      # Create recipe (remembered on @recipe so the rescue in
      # #resume_after_confirmation can tell it was committed)
      recipe = @recipe = Recipe.create!(
        title: scraped_data[:title],
        description: scraped_data[:description],
        servings: scraped_data[:servings] || 4,
        user: @job.user,
        visibility: 'private'  # imported recipes start private, like any new one
      )

      # Create recipe ingredients
      matched_results.each do |result|
        # Imports paused before match_ingredients skipped these can still
        # carry one; an unticked match would otherwise create a nameless
        # ingredient.
        next unless self.class.names_an_ingredient?(result[:parsed])

        # Use the matched ingredient (copied into the household if it's
        # someone else's) OR create a new one with nutrition
        ingredient = result[:match]&.copy_for(household, user: @job.user) || create_ingredient_with_nutrition(
          result[:parsed],
          result[:family],
          result[:nutrition]
        )

        RecipeIngredient.create!(
          recipe: recipe,
          ingredient: ingredient,
          quantity: result[:parsed][:quantity],
          unit: result[:parsed][:unit],
          preparation: result[:parsed][:preparation]
        )
      end

      # Create steps. Rich text takes HTML, and this text came from a web page
      # or an uploaded file (by way of Claude), so it's escaped: anything in
      # it that looks like markup — a link someone planted — stays plain text.
      scraped_data[:steps].each_with_index do |step_text, index|
        recipe.steps.create!(
          position: index + 1,
          content: ERB::Util.html_escape(step_text.to_s)
        )
      end

      recipe
    end
  end

  def household
    @household ||= @job.user.household
  end

  # Every AI call an import makes comes out of its household's allowance.
  def ai_budget
    @ai_budget ||= AiBudget.for(household:, user: @job.user)
  end

  def household_ingredients
    Ingredient.for_household(household)
  end

  # Everyone else's ingredients, including the unowned catalog.
  def other_ingredients
    Ingredient.where.not(household_id: household.id).or(Ingredient.where(household_id: nil))
  end

  def create_ingredient_with_nutrition(parsed, family, nutrition)
    # String keys from the AI, symbol keys from the fallback — reading only
    # symbols silently saved every AI estimate as an empty nutrition fact.
    nutrition = nutrition.is_a?(Hash) ? nutrition.with_indifferent_access : nil

    ingredient = Ingredient.create!(
      ingredient: parsed[:name],
      family: family || 'grocery',
      unit_price: estimate(nutrition&.dig(:unit_price)),
      unit_servings: estimate(nutrition&.dig(:unit_servings)),
      created_by: @job.user,
      household: household
    )

    if nutrition
      ingredient.create_nutrition_fact!(
        serving_size: estimate(nutrition[:serving_size]),
        serving_unit: nutrition[:serving_unit],
        calories: estimate(nutrition[:calories]),
        protein: estimate(nutrition[:protein]),
        total_fat: estimate(nutrition[:total_fat]),
        total_carb: estimate(nutrition[:total_carb])
      )
    end

    ingredient
  end

  # An AI estimate as a number, or nil when it isn't a sensible one — the
  # estimates follow a recipe that came from someone else's page or file,
  # which could try to steer them.
  MAX_ESTIMATE = 100_000

  def estimate(value)
    number = Float(value, exception: false)
    number if number&.finite? && number >= 0 && number <= MAX_ESTIMATE
  end
end