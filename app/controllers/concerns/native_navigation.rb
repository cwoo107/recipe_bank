# How a controller finishes a flow in the iOS / Android app (Ruby Native,
# Advanced Mode, which is Hotwire Native underneath). On the website each of
# these is a plain redirect_to, so web behaviour doesn't change.
#
#   # A form in a native modal (any /new or /edit page): close the modal and
#   # reload the screen under it, where the notice shows as a toast.
#   native_refresh_or_redirect_to meals_path, notice: "Meal added."
#
#   # Deleting the record whose screen you're on: pop back to the list.
#   native_recede_or_redirect_to meals_path, notice: "Meal removed."
#
# Controllers that answer create/update with a turbo_stream (for an in-page
# web dialog) should not offer that format to the app — a stream can't close
# a native modal. Declare `format.turbo_stream unless native_app?` and let the
# app take the format.html branch.
module NativeNavigation
  extend ActiveSupport::Concern

  # turbo-rails' recede/refresh/resume_or_redirect_to look for "Hotwire
  # Native" in the user agent; Ruby Native's says "Ruby Native".
  def hotwire_native_app?
    super || native_app?
  end

  def turbo_native_app?
    hotwire_native_app?
  end

  private

  # The notice rides the flash (not the historical-location URL, which the app
  # never renders), so the reloaded screen underneath shows it as a toast.
  def native_refresh_or_redirect_to(url, notice: nil, **options)
    native_historical_redirect(:refresh, url, notice:, **options)
  end

  def native_recede_or_redirect_to(url, notice: nil, **options)
    native_historical_redirect(:recede, url, notice:, **options)
  end

  def native_historical_redirect(action, url, notice:, **options)
    if native_app?
      flash[:notice] = notice if notice
      redirect_to(action == :recede ? turbo_recede_historical_location_url : turbo_refresh_historical_location_url)
    else
      redirect_to url, **options, **{ notice: }.compact
    end
  end
end
