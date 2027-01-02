# frozen_string_literal: true

module TeamDigest
  # What one person's digest says. Everything is read through +viewer+'s permissions, so there is no way to build a
  # report without a viewer.
  class Report
    # +more+ is the number of tickets left out by the cap.
    Group = Struct.new(:name, :items, :more) do
      def total = items.size + more
    end
    Item = Struct.new(:id, :subject, :project, :age_days)

    attr_reader :window

    # With +personal+ only the viewer's own tickets are listed: those credited or assigned to them.
    def initialize(window:, viewer:, settings:, personal: false)
      @window = window
      @viewer = viewer
      @settings = settings
      @personal = personal
    end

    # The sections list tickets that moved into their statuses in the window and are still in one of them.
    def completed = @completed ||= moved_into(@settings.completed_status_ids)
    def awaiting = @awaiting ||= moved_into(@settings.awaiting_status_ids)
    def rejected = @rejected ||= moved_into(@settings.rejected_status_ids)

    # Tickets that left a completed or awaiting status for another open one in the window, and are still out.
    def reopened
      @reopened ||= @settings.show_reopened? ? grouped(reopening_moves) : []
    end

    def awaiting_chosen? = @settings.awaiting_status_ids.any?

    # Whether the period also covers sections other than "Completed".
    def other_sections?
      awaiting_chosen? || @settings.rejected_status_ids.any? || @settings.show_reopened?
    end

    # [assignee name, number of tickets now awaiting a check], most first and unassigned (nil) last.
    def waiting
      @waiting ||= @personal ? [] : waiting_by_assignee
    end

    # Open tickets by assignee: the person with the oldest ticket first, unassigned tickets last.
    def open_groups
      @open_groups ||= open_issues.group_by(&:assigned_to)
                                  .sort_by { |owner, issues| [owner ? 0 : 1, issues.first.created_on, owner.to_s.downcase] }
                                  .map { |owner, issues| capped(owner, issues) }
    end

    def completed_count = completed.sum(&:total)
    def awaiting_count = awaiting.sum(&:total)
    def rejected_count = rejected.sum(&:total)
    def reopened_count = reopened.sum(&:total)
    def open_count = open_groups.sum(&:total)
    def nothing_listed? = [completed, awaiting, rejected, reopened].all?(&:empty?)
    def empty? = nothing_listed? && waiting.empty? && open_groups.empty?

    private

    # Moves into one of the statuses +ids+ in the window, of tickets that are in one of them now.
    def moves_to(ids)
      Journal.visible(@viewer)
             .joins(:details)
             .where(issues: { project_id: @settings.project_ids, status_id: ids })
             .where(journal_details: { property: 'attr', prop_key: 'status_id', value: ids.map(&:to_s) })
             .where(journals: { created_on: window.since...window.until })
             .reorder('journals.created_on', 'journals.id')
             .preload(:user, issue: issue_preloads)
    end

    # Reading the resolver field needs the ticket's tracker and values; without these, each ticket would query them.
    def issue_preloads
      return :project unless @settings.resolver_field

      [:project, { tracker: :custom_fields, custom_values: :custom_field }]
    end

    # A move between two statuses of the same list is not a new arrival.
    def moved_into(ids)
      grouped(moves_to(ids).where.not(journal_details: { old_value: ids.map(&:to_s) }))
    end

    def reopening_moves
      done = @settings.completed_status_ids + @settings.awaiting_status_ids
      back = IssueStatus.where(is_closed: false).ids - done - @settings.rejected_status_ids
      moves_to(back).where(journal_details: { old_value: done.map(&:to_s) })
    end

    # One entry per ticket, by who is credited with it.
    def grouped(journals)
      # A later move of the same ticket replaces an earlier one.
      credits = journals.to_a.index_by(&:journalized_id).values.map { |journal| [credited(journal), journal.issue] }
      credits.select! { |user, issue| user == @viewer || issue.assigned_to_id == @viewer.id } if @personal
      groups = credits.group_by(&:first).map do |user, pairs|
        Group.new(user&.name, pairs.map { |_, issue| item(issue) }.sort_by(&:id), 0)
      end
      groups.sort_by { |group| group.name.to_s.downcase }
    end

    # The resolver field's user, or else whoever made the move.
    def credited(journal) = resolver(journal.issue) || journal.user

    def resolver(issue)
      field = @settings.resolver_field
      return unless field&.visible_by?(issue.project, @viewer)

      id = issue.custom_field_value(field)
      # Locked users are found too: they did the work.
      (@resolvers ||= {})[id] ||= User.find_by(id: id) if id.present?
    end

    def waiting_by_assignee
      ids = @settings.awaiting_status_ids
      return [] if ids.empty?

      counts = visible_issues.where(status_id: ids).group(:assigned_to_id).count
      owners = Principal.where(id: counts.keys.compact).index_by(&:id)
      counts.map { |id, count| [owners[id]&.name, count] }
            .sort_by { |name, count| [name ? 0 : 1, -count, name.to_s.downcase] }
    end

    # A closed project's tickets cannot be worked on, so they are neither open nor waiting.
    def visible_issues
      Issue.visible(@viewer)
           .where(project_id: @settings.project_ids, projects: { status: Project::STATUS_ACTIVE })
    end

    # Oldest first.
    def open_issues
      issues = visible_issues.open
      issues = issues.where(assigned_to_id: @viewer.id) if @personal
      issues.reorder(:created_on, :id)
            .preload(:assigned_to, :project)
            .to_a
    end

    def capped(owner, issues)
      shown = issues.first(@settings.cap)
      Group.new(owner&.name, shown.map { |issue| item(issue) }, issues.size - shown.size)
    end

    def item(issue)
      age = (window.date - issue.created_on.in_time_zone(window.zone).to_date).to_i
      Item.new(issue.id, issue.subject, issue.project.name, age)
    end
  end
end
