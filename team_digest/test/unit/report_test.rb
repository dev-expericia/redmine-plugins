# frozen_string_literal: true

require File.expand_path('../../../../test/test_helper', __dir__)
require File.expand_path('../team_digest_test_data', __dir__)

class TeamDigestReportTest < ActiveSupport::TestCase
  include TeamDigestTestData

  setup { setup_digest_data }
  teardown { User.current = nil }

  def report(viewer: @reader, since: nil, personal: false, **settings)
    with_digest_settings(**settings) do
      config = TeamDigest::Settings.new
      window = TeamDigest::ReportWindow.for(now: Time.current, zone: config.time_zone, since: since)
      built = TeamDigest::Report.new(window: window, viewer: viewer, settings: config, personal: personal)
      # Read everything while the settings are in place.
      built.tap { [_1.completed, _1.awaiting, _1.rejected, _1.reopened, _1.waiting, _1.open_groups] }
    end
  end

  # { credited name => ticket subjects }
  def section(name, **options)
    report(**options).public_send(name).to_h { |group| [group.name, group.items.map(&:subject)] }
  end

  # Awaiting check is "Resolved", rejected is "Rejected", and reopened tickets are shown.
  def split(**overrides)
    { awaiting_status_ids: [status('Resolved').id.to_s], rejected_status_ids: [status('Rejected').id.to_s],
      show_reopened: '1' }.merge(overrides)
  end

  def user_field(**attributes)
    IssueCustomField.generate!(**{ field_format: 'user', is_for_all: true, trackers: Tracker.all }.merge(attributes))
  end

  def resolved_by(field, user) = { custom_field_values: { field.id.to_s => user.id.to_s } }

  # { who moved them => ticket subjects }
  def completed(**options)
    report(**options).completed.to_h { |group| [group.name, group.items.map(&:subject)] }
  end

  def open_work(**options)
    report(**options).open_groups.to_h { |group| [group.name, group.items.map(&:subject)] }
  end

  # A ticket awaiting a check, a rejected one and a reopened one, all assigned to Asha.
  def one_in_each_new_section(project, name, **attributes)
    attributes = { project: project, assigned_to: @asha }.merge(attributes)
    move(ticket(name, **attributes), 'Resolved', by: @ben)
    move(ticket(name, **attributes), 'Rejected', by: @ben)
    back = ticket(name, **attributes)
    move(back, 'Closed', by: @ben, on: '2027-03-09 10:00')
    move(back, 'Feedback', by: @ben)
  end

  # +names+ are the subjects expected in each of the three sections; one ticket per name waits to be checked.
  def assert_new_sections(names, built)
    %i[awaiting rejected reopened].each do |section|
      assert_equal names, built.public_send(section).flat_map(&:items).map(&:subject).sort, section
    end
    assert_equal [names.size] * 3, [built.awaiting_count, built.rejected_count, built.reopened_count]
    assert_equal names.empty? ? [] : [['Asha Example', names.size]], built.waiting
  end

  # The SQL of building one report, with nothing remembered from an earlier one.
  def queries_for(**settings)
    viewer = User.find(@reader.id)
    queries = []
    count = ->(*, payload) { queries << payload[:sql] unless payload[:name] == 'SCHEMA' || payload[:cached] }
    ActiveSupport::Notifications.subscribed(count, 'sql.active_record') { report(viewer: viewer, **settings) }
    queries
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

  # --- awaiting check, rejected, reopened

  def test_awaiting_and_rejected_have_their_own_sections
    move(ticket('Checked'), 'Closed', by: @asha)
    move(ticket('To check'), 'Resolved', by: @ben)
    move(ticket('Turned down'), 'Rejected', by: @asha)

    built = report(**split)

    assert_equal({ 'Asha Example' => ['Checked'] }, section(:completed, **split))
    assert_equal({ 'Ben Example' => ['To check'] }, section(:awaiting, **split))
    assert_equal({ 'Asha Example' => ['Turned down'] }, section(:rejected, **split))
    assert_equal [1, 1, 1, 0], [built.completed_count, built.awaiting_count, built.rejected_count, built.reopened_count]
    assert_not built.nothing_listed?
  end

  def test_awaiting_and_rejected_list_only_tickets_moved_in_the_window_that_are_still_there
    move(ticket('Resolved earlier'), 'Resolved', by: @ben, on: '2027-03-09 10:00')
    back = ticket('Sent back')
    move(back, 'Resolved', by: @ben, on: '2027-03-10 09:00')
    move(back, 'Feedback', by: @asha, on: '2027-03-10 10:00')
    checked = ticket('Checked the same day')
    move(checked, 'Resolved', by: @ben, on: '2027-03-10 09:00')
    move(checked, 'Closed', by: @asha, on: '2027-03-10 10:00')

    assert_equal({}, section(:awaiting, **split))
    assert_equal({ 'Asha Example' => ['Checked the same day'] }, section(:completed, **split))
  end

  def test_a_status_chosen_twice_counts_once
    resolved = status('Resolved').id.to_s
    closed = status('Closed').id.to_s
    move(ticket('Resolved'), 'Resolved', by: @ben)
    move(ticket('Closed'), 'Closed', by: @asha)
    everywhere = { status_ids: [resolved, closed], awaiting_status_ids: [resolved, closed],
                   rejected_status_ids: [closed] }

    assert_equal({}, section(:completed, **everywhere))
    assert_equal({ 'Ben Example' => ['Resolved'] }, section(:awaiting, **everywhere))
    assert_equal({ 'Asha Example' => ['Closed'] }, section(:rejected, **everywhere))
  end

  def test_reopened_only_when_on_and_still_out
    closed = ticket('Closed then back')
    move(closed, 'Closed', by: @asha, on: '2027-03-09 10:00')
    move(closed, 'Feedback', by: @ben, on: '2027-03-10 09:00')
    move(closed, 'Assigned', by: @asha, on: '2027-03-10 10:00')
    checked = ticket('Failed the check')
    move(checked, 'Resolved', by: @asha, on: '2027-03-09 10:00')
    move(checked, 'Feedback', by: @asha)
    again = ticket('Closed again')
    move(again, 'Closed', by: @asha, on: '2027-03-09 10:00')
    move(again, 'Feedback', by: @ben, on: '2027-03-10 09:00')
    move(again, 'Closed', by: @ben, on: '2027-03-10 10:00')
    old = ticket('Reopened yesterday')
    move(old, 'Closed', by: @asha, on: '2027-03-08 10:00')
    move(old, 'Feedback', by: @ben, on: '2027-03-09 10:00')
    turned_down = ticket('Taken up after all')
    move(turned_down, 'Rejected', by: @asha, on: '2027-03-09 10:00')
    move(turned_down, 'Feedback', by: @ben)

    assert_equal({ 'Asha Example' => ['Failed the check'], 'Ben Example' => ['Closed then back'] },
                 section(:reopened, **split))
    assert_equal 2, report(**split).reopened_count
    assert_equal({}, section(:reopened, **split(show_reopened: '0')))
    assert_equal({}, section(:reopened))
  end

  def test_closed_to_awaiting_is_not_reopened
    issue = ticket('Checked twice')
    move(issue, 'Closed', by: @asha, on: '2027-03-09 10:00')
    move(issue, 'Resolved', by: @ben)

    assert_equal({}, section(:reopened, **split))
    assert_equal({ 'Ben Example' => ['Checked twice'] }, section(:awaiting, **split))
  end

  # --- who is credited

  def test_resolver_field_credits_its_user
    field = user_field
    settings = split(resolver_field_id: field.id.to_s)
    move(ticket('Closed', **resolved_by(field, @asha)), 'Closed', by: @ben)
    move(ticket('Resolved', **resolved_by(field, @asha)), 'Resolved', by: @ben)
    move(ticket('Rejected', **resolved_by(field, @asha)), 'Rejected', by: @ben)
    back = ticket('Reopened', **resolved_by(field, @asha))
    move(back, 'Closed', by: @ben, on: '2027-03-09 10:00')
    move(back, 'Feedback', by: @ben)

    %i[completed awaiting rejected reopened].each do |name|
      assert_equal ['Asha Example'], section(name, **settings).keys, name
    end
  end

  def test_resolver_field_empty_hidden_or_wrong_format_falls_back_to_the_mover
    field = user_field
    move(ticket('Empty'), 'Closed', by: @ben)
    assert_equal({ 'Ben Example' => ['Empty'] }, section(:completed, resolver_field_id: field.id.to_s))

    gone = ticket('Gone', **resolved_by(field, @asha))
    move(gone, 'Closed', by: @ben)
    CustomValue.where(customized_type: 'Issue', customized_id: gone.id).update_all(value: '999999')
    assert_equal ['Ben Example'], section(:completed, resolver_field_id: field.id.to_s).keys

    move(ticket('Set', **resolved_by(field, @asha)), 'Closed', by: @ben)
    assert_equal %w[Asha\ Example Ben\ Example], section(:completed, resolver_field_id: field.id.to_s).keys
    field.update!(visible: false, role_ids: [@full_role.id])
    assert_equal %w[Asha\ Example Ben\ Example], section(:completed, resolver_field_id: field.id.to_s).keys
    limit_visibility(@reader)
    assert_equal ['Ben Example'], section(:completed, resolver_field_id: field.id.to_s).keys

    several = user_field(multiple: true)
    text = user_field(field_format: 'string')
    [several.id, text.id, 999_999].each do |id|
      with_digest_settings(resolver_field_id: id.to_s) { assert_nil TeamDigest::Settings.new.resolver_field, id }
    end
  end

  def test_a_locked_resolver_is_still_named
    field = user_field
    move(ticket('Done', **resolved_by(field, @asha)), 'Closed', by: @ben)
    @asha.lock!

    assert_equal({ 'Asha Example' => ['Done'] }, section(:completed, resolver_field_id: field.id.to_s))
  end

  # --- waiting to be checked

  def test_waiting_counts_by_assignee_most_first_unassigned_last
    resolved = status('Resolved')
    3.times { ticket('Nobody', status: resolved) }
    ticket('Ben', assigned_to: @ben, status: resolved, opened: '2027-01-01 12:00')
    2.times { ticket('Reader', assigned_to: @reader, status: resolved) }
    ticket('Asha', assigned_to: @asha, status: resolved, project: @child)
    ticket('Not waiting', assigned_to: @asha)
    ticket('Outside', assigned_to: @asha, status: resolved, project: @outside)

    assert_equal [['Reader Example', 2], ['Asha Example', 1], ['Ben Example', 1], [nil, 3]],
                 report(**split).waiting
    assert_not report(**split).empty?
    assert_equal [], report.waiting
    @child.close
    assert_equal [['Reader Example', 2], ['Ben Example', 1], [nil, 3]], report(**split).waiting
  end

  def test_an_empty_report_stays_empty_with_everything_on
    built = report(**split)

    assert built.empty?
    assert built.nothing_listed?
  end

  # --- who may see what, in every section

  def test_sections_and_counts_respect_private_tickets_and_comments
    %w[Closed Resolved Rejected].each do |to|
      move(ticket("Secret #{to}", assigned_to: @asha, is_private: true), to, by: @ben)
      journal = move(ticket("Quiet #{to}", assigned_to: @asha), to, by: @ben)
      journal.update_columns(private_notes: true, notes: 'Between us')
    end
    back = ticket('Secret back', is_private: true)
    move(back, 'Closed', by: @asha, on: '2027-03-09 10:00')
    move(back, 'Feedback', by: @ben)
    quiet = ticket('Quiet back')
    move(quiet, 'Closed', by: @asha, on: '2027-03-09 10:00')
    move(quiet, 'Feedback', by: @ben).update_columns(private_notes: true, notes: 'Between us')
    limit_visibility(@reader)

    hidden = report(**split)
    assert_equal [0, 0, 0, 0],
                 [hidden.completed_count, hidden.awaiting_count, hidden.rejected_count, hidden.reopened_count]
    assert hidden.nothing_listed?
    # The private comment hides the move, not the ticket's present state.
    assert_equal [['Asha Example', 1]], hidden.waiting

    seen = report(viewer: @asha, **split)
    assert_equal [2, 2, 2, 2],
                 [seen.completed_count, seen.awaiting_count, seen.rejected_count, seen.reopened_count]
    assert_equal [['Asha Example', 2]], seen.waiting
  end

  def test_sections_and_counts_leave_out_a_project_the_viewer_is_not_a_member_of
    hidden = new_project('Hidden')
    hidden.update!(is_public: false)
    [@asha, @ben].each { |user| User.add_to_project(user, hidden, @full_role) }
    one_in_each_new_section(hidden, 'Hidden')
    settings = split(project_ids: [@project.id.to_s, hidden.id.to_s])

    assert_new_sections [], report(**settings)
    assert_new_sections ['Hidden'], report(viewer: @asha, **settings)
  end

  def test_sections_and_counts_leave_out_trackers_the_role_may_not_view
    one_in_each_new_section(@project, 'Wrong tracker', tracker: @project.trackers.first)
    one_in_each_new_section(@project, 'Allowed', tracker: @project.trackers.second)
    @limited_role.set_permission_trackers(:view_issues, [@project.trackers.second.id])
    @limited_role.save!
    limit_visibility(@reader)

    assert_new_sections ['Allowed'], report(**split)
    assert_new_sections ['Allowed', 'Wrong tracker'], report(viewer: @asha, **split)
  end

  # --- queries

  def test_queries_do_not_grow_with_the_number_of_listed_tickets
    field = user_field
    settings = split(resolver_field_id: field.id.to_s)
    one_in_each_new_section(@project, 'First', **resolved_by(field, @asha))
    move(ticket('First done', **resolved_by(field, @asha)), 'Closed', by: @ben)
    queries_for(**settings) # fills the caches that outlive one report
    few = queries_for(**settings)

    %w[Second Third Fourth].each do |name|
      one_in_each_new_section(@project, name, **resolved_by(field, @asha))
      move(ticket("#{name} done", **resolved_by(field, @asha)), 'Closed', by: @ben)
    end

    many = queries_for(**settings)
    assert_equal few.size, many.size
  end

  def test_by_default_no_custom_values_are_loaded
    field = user_field
    move(ticket('Done', **resolved_by(field, @asha)), 'Closed', by: @ben)

    assert_empty queries_for.grep(/FROM "custom_values"/)
  end

  # --- personal copies

  def test_personal_keeps_only_own_tickets
    field = user_field
    settings = split(resolver_field_id: field.id.to_s)
    move(ticket('I moved it'), 'Closed', by: @asha)
    move(ticket('Assigned to me', assigned_to: @asha), 'Resolved', by: @ben)
    move(ticket('Credited to me', **resolved_by(field, @asha)), 'Rejected', by: @ben)
    move(ticket('Credited elsewhere', **resolved_by(field, @ben)), 'Closed', by: @asha)
    back = ticket('Back to me', assigned_to: @asha)
    move(back, 'Closed', by: @ben, on: '2027-03-09 10:00')
    move(back, 'Feedback', by: @ben)
    move(ticket('Not mine', assigned_to: @ben), 'Closed', by: @ben)
    ticket('Open for Ben', assigned_to: @ben)
    ticket('Open for nobody')
    ticket('Open for me', assigned_to: @asha)

    mine = report(viewer: @asha, personal: true, **settings)

    assert_equal ['I moved it'], mine.completed.flat_map(&:items).map(&:subject)
    assert_equal ['Assigned to me'], mine.awaiting.flat_map(&:items).map(&:subject)
    assert_equal ['Credited to me'], mine.rejected.flat_map(&:items).map(&:subject)
    assert_equal ['Back to me'], mine.reopened.flat_map(&:items).map(&:subject)
    assert_equal ['Assigned to me', 'Back to me', 'Open for me'],
                 mine.open_groups.flat_map(&:items).map(&:subject).sort
    assert_equal [], mine.waiting
  end
end
