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

    def initialize(window:, viewer:, settings:)
      @window = window
      @viewer = viewer
      @settings = settings
    end

    # Tickets that moved into a completed status in the window and are still in one, by who moved them.
    def completed
      @completed ||= begin
        # A later move of the same ticket replaces an earlier one.
        last_moves = completing_journals.to_a.index_by(&:journalized_id).values
        last_moves.group_by(&:user).map do |user, journals|
          Group.new(user&.name, journals.map { |journal| item(journal.issue) }.sort_by(&:id), 0)
        end.sort_by { |group| group.name.to_s.downcase }
      end
    end

    # Open tickets by assignee: the person with the oldest ticket first, unassigned tickets last.
    def open_groups
      @open_groups ||= open_issues.group_by(&:assigned_to)
                                  .sort_by { |owner, issues| [owner ? 0 : 1, issues.first.created_on, owner.to_s.downcase] }
                                  .map { |owner, issues| capped(owner, issues) }
    end

    def completed_count = completed.sum(&:total)
    def open_count = open_groups.sum(&:total)
    def empty? = completed.empty? && open_groups.empty?

    private

    def completing_journals
      done = @settings.completed_status_ids
      values = done.map(&:to_s)
      Journal.visible(@viewer)
             .joins(:details)
             .where(issues: { project_id: @settings.project_ids, status_id: done })
             .where(journal_details: { property: 'attr', prop_key: 'status_id', value: values })
             .where.not(journal_details: { old_value: values })
             .where(journals: { created_on: window.since...window.until })
             .reorder('journals.created_on', 'journals.id')
             .preload(:user, issue: :project)
    end

    # Oldest first. A closed project's tickets cannot be worked on, so they are not listed as open.
    def open_issues
      Issue.visible(@viewer)
           .open
           .where(project_id: @settings.project_ids, projects: { status: Project::STATUS_ACTIVE })
           .reorder(:created_on, :id)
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
