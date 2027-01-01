# frozen_string_literal: true

require File.expand_path('../../../../test/test_helper', __dir__)
require File.expand_path('../project_overview_test_data', __dir__)

class ProjectOverviewAgeColumnTest < ActiveSupport::TestCase
  include ProjectOverviewTestData

  setup { setup_overview_data }
  teardown { User.current = nil }

  def created(time)
    issue = ticket(assigned_to: @asha)
    issue.update_columns(created_on: time)
    Issue.find(issue.id)
  end

  def aged(days) = created(local(NOW) - days.days)

  def test_age_is_whole_days_since_creation
    assert_equal 10, aged(10).age_days
    assert_equal 0, aged(0).age_days
    assert_nil Issue.new.age_days
  end

  def test_days_are_counted_in_the_chosen_time_zone
    issue = created(local('2026-12-15 00:30')) # 14 December in UTC

    assert_equal 0, issue.age_days
    configure(time_zone: 'UTC')
    assert_equal 1, Issue.find(created(Time.utc(2026, 12, 14, 23, 0)).id).age_days
  end

  def test_age_does_not_stop_when_the_ticket_is_closed
    issue = aged(7)
    move(issue, 'Closed', @quinn)

    assert_equal 7, Issue.find(issue.id).age_days
  end

  def test_the_column_is_offered_once_on_issue_lists
    2.times { ProjectOverview::AgeColumn.install }
    columns = IssueQuery.new.available_columns.select { |c| c.name == :age_days }

    assert_equal 1, columns.size
    assert_equal 'Age (days)', columns.first.caption
    assert columns.first.sortable
  end

  def test_sorting_by_age_puts_the_oldest_first_even_within_one_day
    young = aged(2)
    old = aged(40)
    later = created(local('2026-12-06 11:00'))
    earlier = created(local('2026-12-06 08:00'))
    query = IssueQuery.new(name: '_', project: @project)
    query.column_names = %i[subject age_days]
    query.sort_criteria = [['age_days', 'desc']]

    assert_equal [old.id, earlier.id, later.id, young.id], query.issues.map(&:id)
    assert_equal [40, 9, 9, 2], query.issues.map(&:age_days)
  end
end
