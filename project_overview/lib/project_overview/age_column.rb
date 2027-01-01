# frozen_string_literal: true

module ProjectOverview
  # An "Age (days)" column for ticket lists: whole days since the ticket was created, up to today, in the
  # configured time zone. It is the same for open and closed tickets.
  module AgeColumn
    NAME = :age_days

    module IssueMethods
      def age_days
        return unless created_on

        zone = Settings.new.time_zone
        (Time.current.in_time_zone(zone).to_date - created_on.in_time_zone(zone).to_date).to_i
      end
    end

    def self.install
      Issue.include(IssueMethods) unless Issue.method_defined?(NAME)
      return if IssueQuery.available_columns.any? { |column| column.name == NAME }

      # The time elapsed, so that "descending" puts the oldest first.
      IssueQuery.add_available_column(
        QueryColumn.new(NAME, caption: :label_project_overview_age, default_order: 'desc',
                              sortable: "(CURRENT_TIMESTAMP - #{Issue.table_name}.created_on)")
      )
    end
  end
end
