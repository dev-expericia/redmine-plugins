# frozen_string_literal: true

require File.expand_path('../../../../test/test_helper', __dir__)
require File.expand_path('../project_overview_test_data', __dir__)

class ProjectOverviewContributionReportTest < ActiveSupport::TestCase
  include ProjectOverviewTestData

  setup { setup_overview_data }
  teardown { User.current = nil }

  def test_plugin_is_registered
    assert Redmine::Plugin.installed?(:project_overview)
  end

  def test_open_now_counts_what_the_person_holds_in_any_open_status
    ticket(assigned_to: @asha)
    %w[Assigned Feedback Resolved Closed Rejected].each { |to| move(ticket(assigned_to: @asha), to, @asha) }
    ticket(author: @asha)

    assert_equal 4, row(@asha).open_now
  end

  def test_open_now_is_the_same_in_every_period
    at('2026-10-05 12:00') { ticket(assigned_to: @asha) }
    at('2026-11-05 12:00') { ticket(assigned_to: @asha) }
    ticket(assigned_to: @asha)

    assert_equal [3, 3, 3], [row(@asha), this_month(@asha), last_month(@asha)].map(&:open_now)
  end

  def test_raised_counts_tickets_raised_in_any_status
    ticket(author: @asha)
    move(ticket(author: @asha), 'Rejected', @cara)

    assert_equal 2, row(@asha).raised
    assert_zero row(@cara)
  end

  def test_resolver_is_who_moved_it_to_resolved_and_not_the_assignee
    issue = ticket(assigned_to: @ben)
    move(issue, 'Resolved', @asha, assigned_to: @quinn)

    assert_equal [1, 0, 0], done(row(@asha))
    assert_zero row(@ben)
  end

  def test_closed_credits_the_resolver_and_verified_the_closer
    issue = ticket
    move(issue, 'Resolved', @asha)
    move(issue, 'Closed', @ben)

    assert_equal [1, 1, 0], done(row(@asha))
    assert_equal [0, 0, 1], done(row(@ben))
  end

  def test_never_resolved_is_credited_to_who_closed_it
    move(ticket(assigned_to: @asha), 'Closed', @ben)

    assert_zero row(@asha).tap { |r| r.open_now = 0 }
    assert_equal [1, 1, 1], done(row(@ben))
  end

  def test_the_latest_resolver_counts
    issue = ticket
    move(issue, 'Resolved', @asha)
    move(issue, 'Feedback', @quinn)
    move(issue, 'Resolved', @ben)

    assert_zero row(@asha)
    assert_equal [1, 0, 0], done(row(@ben))
  end

  def test_moving_between_two_resolved_statuses_does_not_move_the_credit
    configure(resolved_status_ids: [status('Resolved').id.to_s, status('Feedback').id.to_s])
    issue = ticket
    move(issue, 'Resolved', @asha)
    move(issue, 'Feedback', @ben)

    assert_equal [1, 0, 0], done(row(@asha))
    assert_zero row(@ben)
  end

  def test_uncounted_closed_statuses_count_only_as_raised
    move(ticket(author: @asha, assigned_to: @ben), 'Rejected', @cara)

    assert_equal 1, row(@asha).raised
    assert_zero row(@ben)
    assert_zero row(@cara)
  end

  def test_an_empty_saved_choice_means_none
    configure(uncounted_status_ids: [''])
    move(ticket, 'Rejected', @cara)
    assert_equal [1, 1, 1], done(row(@cara))

    configure(resolved_status_ids: [''])
    move(ticket, 'Resolved', @asha)
    assert_zero row(@asha)
  end

  def test_a_reopened_ticket_is_neither_resolved_nor_closed
    %w[New Assigned Feedback].each do |open|
      issue = ticket
      move(issue, 'Resolved', @asha)
      move(issue, 'Closed', @ben)
      move(issue, open, @quinn)
    end

    assert_zero row(@asha)
    assert_zero row(@ben)
  end

  def test_the_resolver_field_wins_over_the_journal
    field = resolver_field
    issue = ticket
    move(issue, 'Resolved', @ben, custom_field_values: { field.id.to_s => @asha.id.to_s })

    assert_equal [1, 0, 0], done(row(@asha))
    assert_zero row(@ben)
  end

  def test_with_a_resolver_field_the_closer_is_never_taken_as_resolver
    resolver_field
    move(ticket, 'Closed', @ben)

    assert_equal [0, 0, 1], done(row(@ben))
  end

  def test_an_empty_resolver_field_falls_back_to_who_resolved_it
    resolver_field
    move(ticket, 'Resolved', @asha)

    assert_equal 1, row(@asha).resolved
  end

  def test_a_resolver_field_hidden_from_the_viewer_is_not_used
    field = resolver_field(visible: false, role_ids: [2])
    move(ticket, 'Resolved', @ben, custom_field_values: { field.id.to_s => @asha.id.to_s })

    assert_equal [1, 0], [row(@ben).resolved, row(@asha).resolved], 'the viewer is a Manager: field hidden'
    User.current = @ben
    assert_equal [0, 1], [row(@ben).resolved, row(@asha).resolved]
  end

  def test_a_status_change_in_a_private_comment_is_not_read_by_others
    move(ticket, 'Resolved', @asha)
    Journal.order(:id).last.update_columns(private_notes: true)

    Role.find(1).add_permission!(:view_private_notes)
    Role.find(2).remove_permission!(:view_private_notes)
    User.current = User.find(@viewer.id)
    assert_equal 1, row(@asha).resolved
    User.current = @ben # may not view private comments
    assert_equal 0, row(@asha).resolved
  end

  def test_month_uses_the_date_of_each_action
    issue = at('2026-10-05 12:00') { ticket(author: @asha) }
    move(issue, 'Resolved', @ben)
    move(issue, 'Closed', @cara)

    assert_zero this_month(@asha), 'raised in October'
    assert_equal [1, 1, 0], done(this_month(@ben))
    assert_equal 1, this_month(@cara).verified
  end

  def test_closed_this_month_but_resolved_last_month
    issue = at('2026-11-10 12:00') { ticket.tap { |t| move(t, 'Resolved', @asha) } }
    move(issue, 'Closed', @ben)

    assert_equal [0, 1, 0], done(this_month(@asha))
    assert_equal [1, 0, 0], done(last_month(@asha))
    assert_equal 0, last_month(@ben).verified
  end

  def test_month_boundaries_follow_the_chosen_time_zone
    { '2026-10-31 23:59' => @cara, '2026-11-01 00:00' => @asha, '2026-11-30 23:59' => @asha,
      '2026-12-01 00:00' => @ben }.each do |time, user|
      at(time) { move(ticket(author: user), 'Resolved', user) }
    end

    assert_equal [2, 2], [last_month(@asha).raised, last_month(@asha).resolved]
    assert_zero last_month(@ben)
    assert_zero last_month(@cara)
    assert_zero this_month(@asha)
    assert_equal [1, 1], [this_month(@ben).raised, this_month(@ben).resolved]
  end

  def test_the_month_starts_at_local_midnight_across_a_clock_change
    configure(time_zone: 'America/New_York')
    travel_to Time.utc(2027, 4, 1, 4, 0) do # 1 April 00:00 in New York, summer time
      since, before = ProjectOverview::ContributionReport.last_month

      assert_equal [Time.utc(2027, 3, 1, 5, 0), Time.utc(2027, 4, 1, 4, 0)], [since, before]
      assert_equal before, ProjectOverview::ContributionReport.month_start
    end
    travel_to Time.utc(2027, 4, 1, 3, 59) do
      assert_equal Time.utc(2027, 3, 1, 5, 0), ProjectOverview::ContributionReport.month_start
    end
  end

  def test_last_month_in_january_is_december
    travel_to local('2027-01-01 00:00') do
      assert_equal [local('2026-12-01 00:00'), local('2027-01-01 00:00')],
                   ProjectOverview::ContributionReport.last_month
    end
  end

  def test_private_tickets_of_others_are_not_counted
    ticket(author: @asha, is_private: true)
    ticket(author: @asha)
    User.current = @ben

    assert_equal 1, row(@asha).raised
  end

  def test_a_subproject_counts_only_when_visible_and_included
    sub = join(new_project(parent: @project, is_public: false), @asha)
    ticket(author: @asha, project: sub)

    with_settings display_subprojects_issues: '1' do
      assert_zero row(@asha), 'the viewer is not a member of the subproject'
      join(sub, @viewer)
      User.current = User.find(@viewer.id)
      assert_equal 1, row(@asha).raised
    end
    with_settings display_subprojects_issues: '0' do
      assert_zero row(@asha)
    end
  end

  def test_only_members_of_the_project_or_its_subprojects_get_a_row
    child = new_project(parent: @project)
    module_member = person('Module', project: child)
    outsider = person('Outsider', project: new_project)
    ticket(assigned_to: @ben)
    Member.where(project_id: @project.id, user_id: @ben.id).destroy_all

    assert_nil row(module_member), 'only in a subproject, with nothing to count'
    assert_nil row(outsider)
    assert_nil row(@ben), 'a ticket kept after leaving the project'
  end

  def test_someone_only_in_a_subproject_has_a_row_once_something_counts
    child = new_project(parent: @project)
    module_member = person('Module', project: child)
    assert_nil row(module_member)

    ticket(project: child, assigned_to: module_member)
    assert_equal 1, row(module_member).open_now
  end

  def test_members_of_the_project_itself_are_listed_with_nothing_to_count
    new_project(parent: @project)

    assert_zero row(@ben)
  end

  def test_groups_and_non_users_get_no_row_but_group_members_do
    group = Group.generate!
    grouped = User.generate!(firstname: 'Grouped', lastname: 'Example')
    group.users << grouped
    join(@project, group)
    field = resolver_field
    with_settings issue_group_assignment: '1' do
      ticket(assigned_to: group)
    end
    ['', 'someone', User.anonymous.id.to_s, group.id.to_s].each do |value|
      issue = ticket
      move(issue, 'Closed', @quinn)
      CustomValue.where(custom_field: field, customized: issue).delete_all
      CustomValue.insert_all([{ custom_field_id: field.id, customized_type: 'Issue', customized_id: issue.id,
                                value: value }])
    end
    ticket(author: User.anonymous)

    ids = report.rows.map { |r| r.user.id }
    assert_includes ids, grouped.id
    assert_not_includes ids, group.id
    assert_not_includes ids, User.anonymous.id
    assert_equal 0, report.rows.sum(&:closed)
  end

  def test_a_locked_member_has_a_row_only_when_something_counts
    at('2026-11-10 12:00') { move(ticket, 'Resolved', @asha) }
    [@asha, @ben].each { |user| user.update!(status: User::STATUS_LOCKED) }

    assert_equal 1, row(@asha).resolved
    assert_equal 1, last_month(@asha).resolved
    assert_nil this_month(@asha)
    assert_nil row(@ben)
  end

  def test_zero_rows_do_not_reveal_members_of_a_hidden_subproject
    secret = person('Secret', project: new_project(parent: @project, is_public: false))

    assert_nil row(secret)
  end

  def test_a_subproject_member_is_not_revealed_once_the_subproject_is_hidden
    child = new_project(parent: @project, is_public: true)
    stranger = person('Stranger', project: child)
    ticket(project: child, assigned_to: stranger)
    Role.non_member.add_permission!(:view_issues)
    User.current = User.find(@viewer.id)
    assert_not_nil row(stranger), 'a public subproject is visible'

    child.update!(is_public: false)
    User.current = User.find(@viewer.id)
    assert_nil row(stranger)
  end

  def test_rows_are_ordered_by_resolved_closed_open_now_then_name
    2.times { move(ticket, 'Resolved', @viewer) }
    closed = ticket
    move(closed, 'Resolved', @quinn)
    move(closed, 'Closed', @quinn)
    move(ticket, 'Resolved', @cara)
    ticket(assigned_to: @ben)

    assert_equal [@viewer, @quinn, @cara, @ben, @asha], report.rows.map(&:user)
  end

  def test_no_support_column_unless_support_projects_are_chosen
    assert_not report.support_column?
    assert_equal 0, row(@asha).support_new
  end

  def test_support_new_counts_untouched_tickets_held_in_support_projects
    support = support_project
    child = support_project(parent: support)
    ticket(assigned_to: @asha, project: support)
    ticket(assigned_to: @asha, project: child)
    move(ticket(assigned_to: @asha, project: support), 'Assigned', @asha)
    ticket(assigned_to: @asha)

    assert report.support_column?
    assert_equal [2, 1], [row(@asha).support_new, row(@asha).open_now]
  end

  def test_new_means_the_default_status_of_the_tickets_tracker
    support = support_project
    Tracker.find(1).update!(default_status: status('Feedback'))
    ticket(assigned_to: @asha, project: support)
    ticket(assigned_to: @asha, project: support, status: status('Feedback'))

    assert_equal 1, row(@asha).support_new
  end

  def test_support_new_ignores_dates_and_does_not_decide_the_order
    support = support_project
    at('2026-10-05 12:00') { ticket(assigned_to: @cara, project: support) }
    ticket(assigned_to: @cara, project: support)
    ticket(assigned_to: @ben)

    assert_equal [2, 2, 2], [row(@cara), this_month(@cara), last_month(@cara)].map(&:support_new)
    assert_equal [@ben, @asha], report.rows.map(&:user).first(2)
  end

  def test_support_new_counts_only_what_the_viewer_may_see
    support = support_project
    Member.where(project_id: support.id, user_id: @ben.id).destroy_all
    join(support, @ben, role: Role.find(2))
    ticket(assigned_to: @asha, project: support, is_private: true)
    ticket(assigned_to: @asha, project: support)
    User.current = @ben

    assert_equal 1, row(@asha).support_new
  end

  def test_no_support_column_inside_a_support_project
    support = support_project
    child = support_project(parent: support)

    [support, child].each { |p| assert_not ProjectOverview::ContributionReport.new(p).support_column? }
  end

  def test_the_support_column_can_be_limited_to_chosen_projects_and_their_subprojects
    support_project
    other = new_project
    child = new_project(parent: @project)
    assert ProjectOverview::ContributionReport.new(other).support_column?

    configure(support_page_project_ids: ['', @project.id.to_s])

    assert report.support_column?
    assert ProjectOverview::ContributionReport.new(child.reload).support_column?
    assert_not ProjectOverview::ContributionReport.new(other).support_column?
  end

  def test_query_count_does_not_grow_with_tickets_or_members
    support = support_project
    resolver_field
    [Role.find(1), Role.non_member].each { |r| r.update!(users_visibility: 'members_of_visible_projects') }
    add = lambda do
      issue = ticket(author: @asha, assigned_to: @ben)
      move(issue, 'Resolved', @asha)
      move(issue, 'Closed', @cara)
      extra = person('Extra')
      ticket(author: extra, assigned_to: extra)
      ticket(assigned_to: @asha, project: support)
    end
    add.call
    run = lambda do
      User.current = User.find(@viewer.id)
      User.current.roles_for_project(@project)
      count_queries { ProjectOverview::ContributionReport.new(Project.find(@project.id)).rows }
    end
    run.call
    baseline = run.call
    3.times { add.call }

    assert_equal baseline, run.call
  end

  private

  def assert_zero(row, message = nil)
    assert_not_nil row, message
    assert_equal [0] * 6, row.to_a.drop(1), message
  end

  def done(row) = [row.resolved, row.closed, row.verified]

  def report = ProjectOverview::ContributionReport.new(@project)

  def row(user, **period) = ProjectOverview::ContributionReport.new(@project, **period).rows.detect { |r| r.user == user }

  def this_month(user) = row(user, since: ProjectOverview::ContributionReport.month_start)

  def last_month(user)
    since, before = ProjectOverview::ContributionReport.last_month
    row(user, since: since, before: before)
  end
end
