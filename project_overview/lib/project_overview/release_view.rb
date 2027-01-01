# frozen_string_literal: true

module ProjectOverview
  # The "Sprints and releases" box: where each of the project's versions that is not closed stands, counted from the
  # tickets of the project and its subprojects that +viewer+ may see. A version with a due date is a sprint, one
  # without is a release. Read-only.
  class ReleaseView
    # +percent+ is nil without tickets. +holders+ is [name, open tickets], most first; the unassigned ones come last,
    # with a nil name. Only a sprint can be current or overdue.
    Row = Struct.new(:version, :tickets, :todo, :progress, :resolved, :done, :percent, :holders, :current?, :overdue?)

    def initialize(project, viewer:)
      @project = project
      @viewer = viewer
      @settings = Settings.new
    end

    def empty? = versions.empty?

    # Earliest due date first. Current are those due on the first date that is not past.
    def sprints
      dated = versions.select(&:effective_date).sort_by { |v| [v.effective_date, natural(v.name), v.id] }
      current = dated.map(&:effective_date).find { |date| date >= today }
      dated.map do |version|
        row(version).tap do |row|
          row[:current?] = version.effective_date == current
          row[:overdue?] = version.effective_date < today && row.tickets > row.done
        end
      end
    end

    # In natural name order.
    def releases
      versions.reject(&:effective_date).sort_by { |v| [natural(v.name), v.id] }.map { |version| row(version) }
    end

    def unversioned_count
      visible.where(fixed_version_id: nil, status_id: open_status_ids).count
    end

    # The issue list's filter for exactly those tickets.
    def unversioned_filter
      uncounted_is_open = statuses.any? { |_, (group, closed)| group == :uncounted && !closed }
      { set_filter: 1, status_id: (uncounted_is_open ? open_status_ids.join('|') : 'o'),
        fixed_version_id: '!*', subproject_id: '*' }
    end

    private

    def today
      @today ||= Time.current.in_time_zone(@settings.time_zone).to_date
    end

    # Digit runs compare as numbers, so that R10 follows R9.
    def natural(name)
      name.scan(/\d+|\D+/).map { |part| part.match?(/\A\d/) ? [0, part.to_i, ''] : [1, 0, part.downcase] }
    end

    def versions
      @versions ||= Version.where(project_id: @project.id).where.not(status: 'closed').to_a
    end

    def visible = Issue.visible(@viewer).where(@project.project_condition(true))

    # status id => [group, closed]
    def statuses
      @statuses ||= begin
        uncounted = @settings.uncounted_status_ids
        resolved = @settings.resolved_status_ids
        progress = @settings.in_progress_status_ids
        IssueStatus.pluck(:id, :is_closed).to_h do |id, closed|
          group = if uncounted.include?(id) then :uncounted
                  elsif closed then :done
                  elsif resolved.include?(id) then :resolved
                  elsif progress.include?(id) then :progress
                  else :todo
                  end
          [id, [group, closed]]
        end
      end
    end

    def open_status_ids = statuses.select { |_, (group, closed)| !closed && group != :uncounted }.keys

    # version id => { [status id, assignee id] => tickets }, from one query for all versions.
    def counts
      @counts ||= visible.where(fixed_version_id: versions.map(&:id))
                         .group(:fixed_version_id, :status_id, :assigned_to_id).count
                         .each_with_object(Hash.new { |hash, id| hash[id] = {} }) do |((version_id, *key), tickets), all|
        all[version_id][key] = tickets
      end
    end

    # Users and groups.
    def owners
      @owners ||= Principal.where(id: counts.values.flat_map { |rows| rows.keys.map(&:last) }.compact.uniq)
                           .index_by(&:id)
    end

    def row(version)
      totals = Hash.new(0)
      held = Hash.new(0)
      counts.fetch(version.id, {}).each do |(status_id, owner_id), tickets|
        group = statuses.fetch(status_id).first
        next if group == :uncounted

        totals[group] += tickets
        held[owner_id] += tickets unless group == :done
      end
      tickets = totals.values.sum
      # Rounded down: 100% only when every ticket is done.
      percent = totals[:done] * 100 / tickets if tickets.positive?
      Row.new(version, tickets, totals[:todo], totals[:progress], totals[:resolved], totals[:done], percent,
              holders(held), false, false)
    end

    def holders(held)
      held.map { |id, tickets| [id && owners.fetch(id).name, tickets] }
          .sort_by { |name, tickets| [name ? 0 : 1, -tickets, name.to_s.downcase] }
    end
  end
end
