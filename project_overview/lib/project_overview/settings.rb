# frozen_string_literal: true

module ProjectOverview
  # The plugin's configuration page, read with defaults. Deleted projects, statuses and fields drop out.
  # A choice that was never saved has its default; a saved empty list means none.
  class Settings
    DEFAULT_ZONE = 'UTC'
    DEFAULT_RESOLVED = 'Resolved'
    DEFAULT_UNCOUNTED = 'Rejected'
    DEFAULT_IN_PROGRESS = 'In Progress'

    def initialize
      @values = Setting.plugin_project_overview.to_h.stringify_keys
    end

    def time_zone
      ActiveSupport::TimeZone[@values['time_zone'].presence || DEFAULT_ZONE] || ActiveSupport::TimeZone[DEFAULT_ZONE]
    end

    def resolved_status_ids
      statuses('resolved_status_ids', IssueStatus.where(name: DEFAULT_RESOLVED))
    end

    # Only for the release view.
    def in_progress_status_ids
      statuses('in_progress_status_ids', IssueStatus.where(name: DEFAULT_IN_PROGRESS))
    end

    # Closed statuses that mean the work was not done.
    def uncounted_status_ids
      statuses('uncounted_status_ids', IssueStatus.where(name: DEFAULT_UNCOUNTED, is_closed: true))
    end

    # The statuses that count as closed.
    def closed_status_ids = IssueStatus.where(is_closed: true).ids - uncounted_status_ids

    # nil unless a single-value user field for tickets is chosen.
    def resolver_field
      IssueCustomField.find_by(id: @values['resolver_field_id'].to_i, field_format: 'user', multiple: false)
    end

    # The chosen support projects, without their subprojects.
    def support_project_ids = projects('support_project_ids')

    # The projects whose pages may show the support column; empty means every project.
    def support_page_project_ids = projects('support_page_project_ids')

    # The projects whose overview has the release view, without their subprojects.
    def release_project_ids = projects('release_project_ids')

    private

    def statuses(key, default)
      return IssueStatus.where(id: ids(key)).ids if @values.key?(key)

      default.ids
    end

    def projects(key) = Project.where(id: ids(key)).ids

    def ids(key) = Array(@values[key]).compact_blank.map(&:to_i)
  end
end
