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

    # The three status lists never share a status: rejected wins, then awaiting check, then completed.
    def rejected_status_ids = @rejected_status_ids ||= status_ids('rejected_status_ids')

    def awaiting_status_ids
      @awaiting_status_ids ||= status_ids('awaiting_status_ids') - rejected_status_ids
    end

    # The chosen statuses, or every closed status when none is chosen, less those in the other two lists.
    def completed_status_ids
      @completed_status_ids ||= (status_ids('status_ids').presence || IssueStatus.where(is_closed: true).ids) -
                                rejected_status_ids - awaiting_status_ids
    end

    def show_reopened? = @values['show_reopened'].to_s == '1'

    def personal_copies? = @values['personal_copies'].to_s == '1'

    # The user field that names who gets the credit; nil unless it is a single-value user field of tickets.
    def resolver_field
      return @resolver_field if defined?(@resolver_field)

      @resolver_field = IssueCustomField.where(id: ids('resolver_field_id'), field_format: 'user', multiple: false).first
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

    def status_ids(key) = IssueStatus.where(id: ids(key)).ids
  end
end
