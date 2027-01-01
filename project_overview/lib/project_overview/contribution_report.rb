# frozen_string_literal: true

module ProjectOverview
  # What each person holds and contributed in a project, counted from the tickets the current user may see.
  # Read-only. Only members of the project or its subprojects get a row: every active one, and a locked one
  # when something counts for them.
  #
  # With +since+ and +before+, a ticket counts for Resolved, Closed, Verified and Raised only if that column's
  # action happened in that time. Open now and Support are what the person holds now, whatever the dates.
  class ContributionReport
    COUNTS = [:open_now, :support_new, :resolved, :closed, :verified, :raised].freeze
    Row = Struct.new(:user, *COUNTS)

    # Midnight that began the current month in the configured time zone.
    def self.month_start
      Time.current.in_time_zone(Settings.new.time_zone).beginning_of_month
    end

    # [since, before] of the whole previous month.
    def self.last_month
      before = month_start
      [before - 1.month, before]
    end

    def initialize(project, since: nil, before: nil)
      @project = project
      @since = since
      @before = before
      @settings = Settings.new
    end

    def rows
      @rows ||= build_rows
    end

    # Shown when support projects are chosen, never inside one of them, and only on the chosen pages if any are.
    def support_column?
      return @support_column unless @support_column.nil?

      pages = @settings.support_page_project_ids
      @support_column = support_tree_ids.any? && !support_tree_ids.include?(@project.id) &&
                        (pages.empty? || @project.self_and_ancestors.ids.intersect?(pages))
    end

    private

    def build_rows
      @totals = Hash.new { |hash, user_id| hash[user_id] = Hash.new(0) }
      scope.pluck(:id, :author_id, :status_id, :created_on, :closed_on).each { |issue| count(*issue) }
      hold(scope.open, :open_now)
      hold(untouched_support_tickets, :support_new) if support_column?

      listed = active_visible_member_ids
      # type: 'User' leaves out groups and the anonymous user.
      users = User.where(id: member_ids, type: 'User')
                  .select { |user| listed.include?(user.id) || @totals.key?(user.id) }
      users.map { |user| Row.new(user, *COUNTS.map { |column| @totals.dig(user.id, column) || 0 }) }
           .sort_by { |row| [-row.resolved, -row.closed, -row.open_now, row.user.name.downcase, row.user.id] }
    end

    # Adds the tickets of +issues+ each person holds, whatever their dates.
    def hold(issues, column)
      issues.where.not(assigned_to_id: nil).group(:assigned_to_id).count
            .each { |user_id, tickets| @totals[user_id][column] += tickets }
    end

    def count(id, author_id, status_id, created_on, closed_on)
      credit(author_id, :raised, created_on)
      return unless done_status_ids.include?(status_id)

      closed = closed_status_ids.include?(status_id)
      mover_id, resolved_on = moves[[id, :resolved]]
      closer_id, moved_to_closed_on = moves[[id, :closed]]
      # The assignee is never taken as the resolver: resolved tickets are often reassigned for checking.
      resolver_id = resolver(id, mover_id, closed ? closer_id : nil)
      credit(resolver_id, :resolved, resolved_on || moved_to_closed_on || created_on)
      return unless closed

      closed_at = closed_on || moved_to_closed_on || created_on
      credit(resolver_id, :closed, closed_at)
      credit(closer_id, :verified, closed_at)
    end

    # With a resolver field: its value, else who moved the ticket to resolved. Without one: who moved it to
    # resolved, else who closed it.
    def resolver(issue_id, mover_id, closer_id)
      return field_values[issue_id] || mover_id if resolver_field

      mover_id || closer_id
    end

    def credit(user_id, column, time)
      return if user_id.nil?
      return if @since && (time.nil? || time < @since)
      return if @before && (time.nil? || time >= @before)

      @totals[user_id][column] += 1
    end

    # Everybody whose counts may be shown.
    def member_ids
      Member.where(project_id: @project.self_and_descendants.active.select(:id)).distinct.pluck(:user_id)
    end

    # Who is listed even with nothing to count: only people the viewer could find in a members box.
    def active_visible_member_ids
      projects = @project.self_and_descendants.active.visible
      User.active.visible.where(id: Member.where(project_id: projects.select(:id)).select(:user_id)).ids.to_set
    end

    def scope
      Issue.visible.joins(:project)
           .where(@project.project_condition(Setting.display_subprojects_issues?))
    end

    def support_tree_ids
      @support_tree_ids ||= Project.where(id: @settings.support_project_ids)
                                   .flat_map { |project| project.self_and_descendants.ids }.uniq
    end

    # Tickets in the support projects still in their tracker's default status.
    def untouched_support_tickets
      Issue.visible.joins(:tracker)
           .where(project_id: support_tree_ids)
           .where("#{Issue.table_name}.status_id = #{Tracker.table_name}.default_status_id")
    end

    def closed_status_ids
      @closed_status_ids ||= @settings.closed_status_ids
    end

    def resolved_status_ids
      @resolved_status_ids ||= @settings.resolved_status_ids
    end

    def done_status_ids
      @done_status_ids ||= resolved_status_ids | closed_status_ids
    end

    # [issue id, :resolved or :closed] => [user id, time] of the latest move into those statuses from outside them,
    # read from the history the current user may see.
    def moves
      @moves ||= begin
        sets = { resolved: resolved_status_ids.map(&:to_s), closed: closed_status_ids.map(&:to_s) }
        status_changes.each_with_object({}) do |(issue_id, from, to, user_id, time), found|
          sets.each do |key, ids|
            found[[issue_id, key]] = [user_id, time] if ids.include?(to) && !ids.include?(from)
          end
        end
      end
    end

    def status_changes
      Journal.visible
             .joins(:details)
             .where(journal_details: { property: 'attr', prop_key: 'status_id', value: done_status_ids.map(&:to_s) })
             .where(journals: { journalized_id: scope.where(status_id: done_status_ids).select(:id) })
             .reorder('journals.created_on', 'journals.id')
             .pluck('journals.journalized_id', 'journal_details.old_value', 'journal_details.value',
                    'journals.user_id', 'journals.created_on')
    end

    def resolver_field
      return @resolver_field if defined?(@resolver_field)

      @resolver_field = @settings.resolver_field
    end

    # issue id => user id, from the resolver field where the current user may see it.
    def field_values
      @field_values ||= begin
        seen = scope.where(resolver_field.visibility_by_project_condition).select(:id)
        CustomValue.where(custom_field_id: resolver_field.id, customized_type: 'Issue', customized_id: seen)
                   .pluck(:customized_id, :value)
                   .filter_map { |issue_id, value| [issue_id, value.to_i] if value.to_s.match?(/\A\d+\z/) }
                   .to_h
      end
    end
  end
end
