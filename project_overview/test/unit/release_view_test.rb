# frozen_string_literal: true

require File.expand_path('../../../../test/test_helper', __dir__)
require File.expand_path('../project_overview_test_data', __dir__)
require File.expand_path('../project_overview_release_data', __dir__)

class ProjectOverviewReleaseViewTest < ActiveSupport::TestCase
  include ProjectOverviewTestData
  include ProjectOverviewReleaseData

  setup { setup_release_data }
  teardown { User.current = nil }

  def view(viewer: @viewer) = ProjectOverview::ReleaseView.new(@shop.reload, viewer: User.find(viewer.id))

  def names(rows) = rows.map { |row| row.version.name }

  def figures(row) = [row.tickets, row.todo, row.progress, row.resolved, row.done, row.percent]

  def test_statuses_are_grouped_and_uncounted_ones_are_left_out_of_every_number
    sprint = version('Sprint 1', '2026-12-18')
    ['New', 'Feedback', 'In Progress', 'Resolved', 'Closed', 'Rejected'].each do |name|
      in_version(sprint, status: name)
    end
    in_version(sprint, status: 'Rejected', assigned_to: @ben)

    row = view.sprints.sole

    assert_equal [5, 2, 1, 1, 1, 20], figures(row)
    assert_equal [[@asha.name, 4]], row.holders
  end

  def test_the_chosen_statuses_decide_the_groups
    configure(in_progress_status_ids: [status('Feedback').id.to_s], resolved_status_ids: [''],
              uncounted_status_ids: [''])
    sprint = version('Sprint 1', '2026-12-18')
    ['Feedback', 'In Progress', 'Resolved', 'Rejected'].each { |name| in_version(sprint, status: name) }

    assert_equal [4, 2, 1, 0, 1, 25], figures(view.sprints.sole)
  end

  def test_a_status_chosen_as_resolved_and_in_progress_is_resolved
    configure(in_progress_status_ids: [status('Resolved').id.to_s])
    sprint = version('Sprint 1', '2026-12-18')
    in_version(sprint, status: 'Resolved')

    assert_equal [1, 0, 0, 1, 0, 0], figures(view.sprints.sole)
  end

  def test_any_counted_closed_status_is_done
    sprint = version('Sprint 1', '2026-12-18')
    in_version(sprint, status: IssueStatus.generate!(name: 'Duplicate', is_closed: true).name)

    assert_equal [1, 0, 0, 0, 1, 100], figures(view.sprints.sole)
  end

  def test_percent_is_rounded_down_and_absent_without_tickets
    sprint = version('Sprint 1', '2026-12-18')
    version('Sprint 2', '2026-12-25')
    2.times { in_version(sprint, status: 'Closed') }
    in_version(sprint)

    first, second = view.sprints

    assert_equal 66, first.percent
    assert_equal [0, 0, 0, 0, 0, nil], figures(second)
  end

  def test_holders_are_the_open_tickets_by_count_then_name_with_unassigned_last
    sprint = version('Sprint 1', '2026-12-18')
    2.times { in_version(sprint, assigned_to: nil) }
    in_version(sprint, assigned_to: @cara)
    in_version(sprint, assigned_to: @ben)
    2.times { in_version(sprint, status: 'Resolved') }
    in_version(sprint, assigned_to: @quinn, status: 'Closed')

    assert_equal [[@asha.name, 2], [@ben.name, 1], [@cara.name, 1], [nil, 2]], view.sprints.sole.holders
  end

  def test_sprints_go_by_due_date_and_releases_by_natural_name
    version('Sprint 10', '2027-01-08')
    version('Sprint 2', '2026-12-18')
    ['R10 Checkout', 'R2 Cart', 'R9 Search'].each { |name| version(name) }

    assert_equal ['Sprint 2', 'Sprint 10'], names(view.sprints)
    assert_equal ['R2 Cart', 'R9 Search', 'R10 Checkout'], names(view.releases)
  end

  def test_only_the_projects_own_versions_that_are_not_closed
    version('Done with', '2026-12-04', status: 'closed')
    version('Locked', '2026-12-11', status: 'locked')
    version('In the till', '2026-12-18', project: @till)
    version('Elsewhere', project: @project)

    assert_equal ['Locked'], names(view.sprints)
    assert_empty view.releases
    assert_not view.empty?
  end

  def test_no_versions_at_all
    assert view.empty?
  end

  def test_counts_tickets_of_the_project_and_its_subprojects_only
    sprint = version('Sprint 1', '2026-12-18')
    sprint.update!(sharing: 'system')
    in_version(sprint)
    in_version(sprint, project: @till)
    in_version(sprint, project: @project)

    with_settings display_subprojects_issues: '0' do
      assert_equal 2, view.sprints.sole.tickets
    end
  end

  def test_the_current_sprint_is_the_first_due_date_not_past
    version('Sprint 1', '2026-12-11')
    version('Sprint 2', '2026-12-18')
    version('Sprint 3', '2026-12-25')

    assert_equal [false, true, false], view.sprints.map(&:current?)
  end

  def test_current_and_overdue_follow_the_date_in_the_configured_time_zone
    sprint = version('Sprint 1', '2026-12-18')
    version('Sprint 2', '2026-12-25')
    in_version(sprint)

    travel_to local('2026-12-18 23:30')
    assert_equal [[true, false], [false, false]], view.sprints.map { |row| [row.current?, row.overdue?] }

    travel_to local('2026-12-19 00:30') # still 18 December in UTC
    assert_equal [[false, true], [true, false]], view.sprints.map { |row| [row.current?, row.overdue?] }
  end

  def test_a_past_sprint_is_overdue_only_with_unfinished_tickets
    finished = version('Sprint 1', '2026-12-04')
    waiting = version('Sprint 2', '2026-12-11')
    version('Sprint 3', '2026-12-14')
    in_version(finished, status: 'Closed')
    in_version(finished, status: 'Rejected')
    in_version(waiting, status: 'Resolved')

    assert_equal [false, true, false], view.sprints.map(&:overdue?)
    assert_equal [false, false, false], view.sprints.map(&:current?)
  end

  def test_open_tickets_in_no_version
    in_version(nil)
    in_version(nil, project: @till, status: 'Resolved')
    in_version(nil, status: 'Closed')
    in_version(nil, status: 'Rejected')
    in_version(nil, project: @project)
    in_version(version('Sprint 1', '2026-12-18'))

    assert_equal 2, view.unversioned_count
    assert_equal 'o', view.unversioned_filter[:status_id]
  end

  def test_an_uncounted_status_that_is_open_is_not_in_the_filter_either
    configure(uncounted_status_ids: [status('Feedback').id.to_s])
    in_version(nil)
    in_version(nil, status: 'Feedback')

    assert_equal 1, view.unversioned_count
    ids = view.unversioned_filter[:status_id].split('|').map(&:to_i)
    assert_includes ids, status('New').id
    assert_not_includes ids, status('Feedback').id
    assert_not_includes ids, status('Closed').id
  end

  def test_tickets_the_viewer_may_not_see_are_counted_nowhere
    sprint = version('Sprint 1', '2026-12-18')
    in_version(sprint, is_private: true)
    in_version(nil, is_private: true)
    in_version(sprint, assigned_to: @ben)
    limit_visibility(@viewer, @shop)

    assert_equal [1, [[@ben.name, 1]]], view.sprints.sole.then { |row| [row.tickets, row.holders] }
    assert_equal 0, view.unversioned_count
  end

  def test_no_query_per_ticket_or_version
    fill = lambda do |number, user|
      in_version(version("Sprint #{number}", '2026-12-18'), assigned_to: user)
      in_version(version("R#{number}"), assigned_to: user, project: @till)
    end
    fill.(1, @asha)
    read = lambda do
      current = view
      count_queries { [current.sprints, current.releases, current.unversioned_count, current.empty?] }
    end
    read.() # warms the schema cache
    few = read.()
    [@ben, @cara, @quinn].each_with_index { |user, index| fill.(index + 2, user) }

    assert_equal few, read.()
  end
end
