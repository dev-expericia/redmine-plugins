# frozen_string_literal: true

require File.expand_path('../../../../test/test_helper', __dir__)
require File.expand_path('../team_digest_test_data', __dir__)

class TeamDigestReportTest < ActiveSupport::TestCase
  include TeamDigestTestData

  setup { setup_digest_data }
  teardown { User.current = nil }

  def report(viewer: @reader, since: nil, **settings)
    with_digest_settings(**settings) do
      config = TeamDigest::Settings.new
      window = TeamDigest::ReportWindow.for(now: Time.current, zone: config.time_zone, since: since)
      TeamDigest::Report.new(window: window, viewer: viewer, settings: config)
    end
  end

  # { who moved them => ticket subjects }
  def completed(**options)
    report(**options).completed.to_h { |group| [group.name, group.items.map(&:subject)] }
  end

  def open_work(**options)
    report(**options).open_groups.to_h { |group| [group.name, group.items.map(&:subject)] }
  end

  # --- completed today

  def test_completed_tickets_are_grouped_by_who_moved_them
    move(ticket('One'), 'Closed', by: @asha)
    move(ticket('Two'), 'Rejected', by: @ben)
    move(ticket('Three'), 'Closed', by: @asha)

    assert_equal({ 'Asha Example' => %w[One Three], 'Ben Example' => %w[Two] }, completed)
  end

  def test_the_day_starts_at_midnight_in_the_chosen_zone
    # 23:59 and 00:01 in Tokyo are both 9 March in UTC.
    move(ticket('Yesterday'), 'Closed', by: @asha, on: '2027-03-09 23:59')
    move(ticket('Today'), 'Closed', by: @asha, on: '2027-03-10 00:01')

    assert_equal({ 'Asha Example' => ['Today'] }, completed)
    assert_equal({ 'Asha Example' => ['Yesterday', 'Today'] }, completed(time_zone: 'UTC', since: '2027-03-09'))
    assert_equal({}, completed(time_zone: 'UTC'))
  end

  def test_since_widens_the_window
    move(ticket('Yesterday'), 'Closed', by: @asha, on: '2027-03-09 23:59')

    assert_equal({ 'Asha Example' => ['Yesterday'] }, completed(since: '2027-03-09'))
  end

  def test_by_default_every_closed_status_counts_and_open_ones_do_not
    move(ticket('Resolved only'), 'Resolved', by: @asha)

    assert_equal({}, completed)
  end

  def test_chosen_statuses_replace_the_default
    move(ticket('Resolved'), 'Resolved', by: @asha)
    move(ticket('Closed'), 'Closed', by: @ben)

    assert_equal({ 'Asha Example' => ['Resolved'] }, completed(status_ids: ['', status('Resolved').id.to_s]))
  end

  def test_chosen_statuses_that_no_longer_exist_fall_back_to_the_default
    move(ticket('Closed'), 'Closed', by: @ben)

    assert_equal({ 'Ben Example' => ['Closed'] }, completed(status_ids: ['999999']))
  end

  def test_a_move_between_two_completed_statuses_is_not_a_new_completion
    issue = ticket('Done before')
    move(issue, 'Closed', by: @asha, on: '2027-03-09 10:00')
    move(issue, 'Rejected', by: @ben)

    assert_equal({}, completed)
  end

  def test_a_ticket_reopened_again_is_not_completed
    issue = ticket('Back again')
    move(issue, 'Closed', by: @asha, on: '2027-03-10 10:00')
    move(issue, 'Feedback', by: @ben, on: '2027-03-10 11:00')

    assert_equal({}, completed)
  end

  def test_a_ticket_completed_twice_appears_once_under_the_last_mover
    issue = ticket('Twice')
    move(issue, 'Closed', by: @asha, on: '2027-03-10 09:00')
    move(issue, 'Feedback', by: @asha, on: '2027-03-10 10:00')
    move(issue, 'Closed', by: @ben, on: '2027-03-10 11:00')

    assert_equal({ 'Ben Example' => ['Twice'] }, completed)
  end

  # --- open

  def test_open_tickets_are_listed_per_assignee_oldest_first_with_unassigned_last
    ticket('Nobody has it', opened: '2027-01-01 12:00')
    ticket('Newer', assigned_to: @asha, opened: '2027-03-09 12:00')
    ticket('Older', assigned_to: @asha, opened: '2027-02-08 12:00')
    ticket('Ben has it', assigned_to: @ben, opened: '2027-03-02 12:00')
    move(ticket('Finished', assigned_to: @ben), 'Closed', by: @ben)

    groups = report.open_groups

    assert_equal ['Asha Example', 'Ben Example', nil], groups.map(&:name) # nil: unassigned
    assert_equal %w[Older Newer], groups.first.items.map(&:subject)
    assert_equal [30, 1], groups.first.items.map(&:age_days)
  end

  def test_age_counts_calendar_days_in_the_chosen_zone
    ticket('Late last night', assigned_to: @asha, opened: '2027-03-09 23:59')

    assert_equal [1], report.open_groups.first.items.map(&:age_days)
    assert_equal [1], report(time_zone: 'UTC').open_groups.first.items.map(&:age_days)
    ticket('Just after midnight', assigned_to: @ben, opened: '2027-03-10 00:01')
    assert_equal({ 'Late last night' => 1, 'Just after midnight' => 0 },
                 report.open_groups.flat_map(&:items).to_h { |item| [item.subject, item.age_days] })
  end

  def test_each_person_is_capped_and_the_rest_counted
    3.times { |n| ticket("Asha #{n}", assigned_to: @asha, opened: "2027-03-0#{n + 1} 12:00") }

    group = report(per_person_cap: '2').open_groups.first

    assert_equal ['Asha 0', 'Asha 1'], group.items.map(&:subject)
    assert_equal 1, group.more
    assert_equal 3, group.total
  end

  def test_the_cap_is_twenty_when_unset_or_not_a_positive_number
    [nil, '', '0', '-3', 'many'].each do |value|
      with_digest_settings(per_person_cap: value) { assert_equal 20, TeamDigest::Settings.new.cap, value.inspect }
    end
  end

  def test_a_group_assignee_is_listed_under_the_group_name
    with_settings issue_group_assignment: '1' do
      group = Group.generate!(name: 'Night shift')
      User.add_to_project(group, @project, @full_role)
      ticket('Shared', assigned_to: group)

      assert_equal({ 'Night shift' => ['Shared'] }, open_work)
    end
  end

  # --- which projects

  def test_a_chosen_project_includes_its_subprojects_and_nothing_else
    ticket('In it', assigned_to: @asha)
    ticket('In the child', project: @child, assigned_to: @asha)
    ticket('Outside', project: @outside, assigned_to: @asha)
    move(ticket('Outside done', project: @outside), 'Closed', by: @ben)
    move(ticket('Child done', project: @child), 'Closed', by: @ben)

    assert_equal ['In it', 'In the child'], open_work['Asha Example'].sort
    assert_equal({ 'Ben Example' => ['Child done'] }, completed)
  end

  def test_a_closed_subproject_has_no_open_work_but_its_completions_count
    ticket('Frozen', project: @child, assigned_to: @asha)
    move(ticket('Last one', project: @child), 'Closed', by: @ben)
    @child.close

    assert_equal({}, open_work)
    assert_equal({ 'Ben Example' => ['Last one'] }, completed)
  end

  def test_an_archived_subproject_is_left_out_entirely
    ticket('Shelved', project: @child, assigned_to: @asha)
    move(ticket('Shelved done', project: @child), 'Closed', by: @ben)
    @child.archive
    admin = User.generate!.tap { |user| user.update!(admin: true) }

    assert_equal({}, open_work(viewer: admin))
    assert_equal({}, completed(viewer: admin))
  end

  # --- who may see what

  def test_trackers_the_role_may_not_view_are_left_out
    ticket('Wrong tracker', assigned_to: @asha)
    move(ticket('Wrong tracker done'), 'Closed', by: @ben)
    @limited_role.set_permission_trackers(:view_issues, [@project.trackers.second.id])
    @limited_role.save!
    limit_visibility(@reader)

    assert_equal({}, open_work)
    assert_equal({}, completed)
  end

  def test_private_tickets_are_left_out_for_someone_who_may_not_see_them
    ticket('Open secret', assigned_to: @asha, is_private: true)
    move(ticket('Done secret', is_private: true), 'Closed', by: @ben)
    limit_visibility(@reader)

    assert_equal({}, open_work)
    assert_equal({}, completed)
    assert_equal({ 'Asha Example' => ['Open secret'] }, open_work(viewer: @asha))
    assert_equal({ 'Ben Example' => ['Done secret'] }, completed(viewer: @asha))
  end

  def test_the_cap_counts_only_what_the_recipient_may_see
    ticket('Hidden', assigned_to: @asha, is_private: true)
    ticket('Shown', assigned_to: @asha)
    limit_visibility(@reader)

    group = report(per_person_cap: '1').open_groups.sole
    assert_equal ['Shown'], group.items.map(&:subject)
    assert_equal 0, group.more
  end

  def test_someone_outside_the_project_sees_nothing_of_a_private_project
    [@project, @child].each { |project| project.update!(is_public: false) }
    ticket('Members only', assigned_to: @asha)
    move(ticket('Also members only'), 'Closed', by: @ben)
    stranger = User.generate!

    assert_equal({}, open_work(viewer: stranger))
    assert_equal({}, completed(viewer: stranger))
  end

  def test_a_status_change_carried_by_a_private_comment_is_hidden_from_those_who_may_not_read_it
    journal = move(ticket('Quietly closed'), 'Closed', by: @ben)
    journal.update_columns(private_notes: true, notes: 'Between us')
    limit_visibility(@reader)

    assert_equal({}, completed)
    assert_equal({ 'Ben Example' => ['Quietly closed'] }, completed(viewer: @asha))
  end
end
