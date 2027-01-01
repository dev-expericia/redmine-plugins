# frozen_string_literal: true

module TeamDigest
  # The plugin's configuration page, read with defaults. Deleted projects, users and statuses drop out.
  class Settings
    DEFAULT_ZONE = 'UTC'
    DEFAULT_CAP = 20

    def initialize
      @values = Setting.plugin_team_digest.to_h.stringify_keys
    end

    # The chosen projects and all their subprojects.
    def project_ids
      @project_ids ||= Project.where(id: ids('project_ids')).flat_map { |project| project.self_and_descendants.ids }.uniq
    end

    # Active users only, so a locked user gets nothing.
    def recipients = User.active.where(id: ids('user_ids'), type: 'User').order(:id).to_a

    # The chosen statuses; every closed status when none is chosen.
    def completed_status_ids
      @completed_status_ids ||= IssueStatus.where(id: ids('status_ids')).ids.presence ||
                                IssueStatus.where(is_closed: true).ids
    end

    # nil when the stored name is not a time zone.
    def time_zone = ActiveSupport::TimeZone[@values['time_zone'].presence || DEFAULT_ZONE]

    # Open tickets listed per person.
    def cap
      number = @values['per_person_cap'].to_i
      number.positive? ? number : DEFAULT_CAP
    end

    private

    def ids(key) = Array(@values[key]).compact_blank.map(&:to_i)
  end
end
