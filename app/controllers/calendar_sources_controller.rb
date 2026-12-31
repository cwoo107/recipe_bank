class CalendarSourcesController < ApplicationController
  before_action :authenticate_user!
  # Limited members can look but not change these (see ApplicationController).
  before_action :require_household_admin!
  before_action :set_source, only: [:edit, :update, :destroy, :toggle_visible, :sync]

  def new
    # ?manual=google (or apple…) is the calendar-link form, with that
    # provider picked; otherwise people choose how to connect first.
    @manual = params.key?(:manual) || CalendarSignIn.enabled_providers.none?
    @source = current_household.calendar_sources.build(provider: params[:manual].presence_in(CalendarSource::PROVIDERS))
  end

  def create
    @source = current_household.calendar_sources.build(source_params)
    @source.user = current_user
    if @source.save
      # In the app the form is a native modal: close it and reload the
      # calendar underneath.
      native_refresh_or_redirect_to calendars_path, notice: "#{@source.name} connected."
    else
      @manual = true
      render :new, status: :unprocessable_entity
    end
  end

  def edit; end

  def update
    if @source.update(source_params)
      respond_to do |format|
        format.html { native_refresh_or_redirect_to calendars_path, notice: "Calendar updated." }
        # A stream can't close the app's modal (see NativeNavigation).
        format.turbo_stream unless native_app?
      end
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @source.destroy
    native_refresh_or_redirect_to calendars_path, notice: "Calendar removed."
  end

  def toggle_visible
    @source.update!(visible: !@source.visible)
    respond_to do |format|
      format.turbo_stream
      format.html { redirect_back fallback_location: calendars_path }
    end
  end

  def reorder
    params[:order].each_with_index do |id, index|
      current_household.calendar_sources.where(id: id).update_all(position: index)
    end
    head :ok
  end

  def sync
    # Trigger a background job to sync this source
    CalendarSyncJob.perform_later(@source.id)
    respond_to do |format|
      format.turbo_stream { render turbo_stream: turbo_stream.replace("source_#{@source.id}_status", partial: "calendar_sources/sync_status", locals: { source: @source, syncing: true }) }
      format.html { redirect_back fallback_location: calendars_path, notice: "Sync started." }
    end
  end

  # "Sync now" in the calendar header: every linked calendar at once. The page
  # refreshes itself as each finishes (CalendarSyncJob broadcasts).
  def sync_all
    sources = current_household.calendar_sources.select(&:syncable?)
    sources.each { |source| CalendarSyncJob.perform_later(source.id) }

    redirect_back_or_to calendars_path, status: :see_other,
                        notice: sources.any? ? "Syncing #{helpers.pluralize(sources.size, 'calendar')} — new events will appear in a moment." : "No calendars to sync yet."
  end

  private

  def set_source
    @source = current_household.calendar_sources.find(params[:id])
  end

  def source_params
    permitted = params.require(:calendar_source).permit(:name, :provider, :color, :ical_url, :visible)
    # Tied to the account it was signed in with.
    @source&.signed_in? ? permitted.except(:provider, :ical_url) : permitted
  end
end