# frozen_string_literal: true

require File.expand_path('../../../../test/test_helper', __dir__)
require File.expand_path('../team_digest_test_data', __dir__)

class TeamDigestRunTest < ActiveSupport::TestCase
  include TeamDigestTestData

  setup do
    setup_digest_data
    @open = ticket('Still open', assigned_to: @asha)
    @done = ticket('Done today', assigned_to: @asha)
    move(@done, 'Closed', by: @ben)
  end
  teardown { User.current = nil }

  def run_digest(settings: {}, out: StringIO.new, **options)
    with_digest_settings(**settings) do
      run = TeamDigest::Run.new(now: Time.current, out: out, **options)
      run.call
      run
    end
  end

  def test_each_recipient_gets_one_mail_with_both_parts
    run = run_digest

    assert_equal [@reader.id], run.sent
    assert_empty run.failed
    mail = deliveries.sole
    assert_equal [@reader.mail], mail.to
    assert_includes mail.subject, '1 completed'
    assert_includes mail.subject, '1 open'
    bodies(mail).each do |body|
      ['Still open', 'Done today', 'Asha Example', 'Ben Example', '9 days'].each { |text| assert_includes body, text }
      assert_not_includes body, 'translation missing'
      assert_not_includes body, 'translation_missing'
    end
  end

  def test_links_use_the_host_settings_including_a_path_prefix
    with_settings host_name: 'tickets.example.test:8443/redmine', protocol: 'https' do
      run_digest
    end

    bodies(deliveries.sole).each do |body|
      assert_includes body, "https://tickets.example.test:8443/redmine/issues/#{@open.id}"
    end
  end

  def test_everything_from_a_ticket_is_escaped_in_the_html_part
    @open.update_columns(subject: '<script>alert("x")</script> & more')
    @asha.update_columns(firstname: '<b>Asha')

    run_digest

    text, html = bodies(deliveries.sole)
    assert_includes html, '&lt;script&gt;'
    assert_includes html, '&lt;b&gt;Asha'
    assert_not_includes html, '<script>'
    assert_not_includes html, '<b>Asha'
    assert_includes text, '<script>alert("x")</script> & more'
  end

  def test_what_is_over_the_cap_is_announced
    ticket('Second', assigned_to: @asha)

    run_digest(settings: { per_person_cap: '1' })

    bodies(deliveries.sole).each { |body| assert_includes body, 'and 1 more' }
  end

  def test_a_recipient_with_another_language_gets_no_missing_translations
    @reader.update!(language: 'de')

    run_digest

    bodies(deliveries.sole).each { |body| assert_no_match(/translation[ _]missing/i, body) }
  end

  def test_each_recipient_sees_only_their_own_view
    secret = ticket('Secret plan', assigned_to: @asha, is_private: true)
    other = person('Other')
    limit_visibility(other)

    run_digest(settings: { user_ids: [@reader.id.to_s, other.id.to_s] })

    by_address = deliveries.index_by { |mail| mail.to.sole }
    bodies(by_address[@reader.mail]).each { |body| assert_includes body, 'Secret plan' }
    bodies(by_address[other.mail]).each do |body|
      assert_not_includes body, 'Secret plan'
      assert_not_includes body, "/issues/#{secret.id}"
    end
    assert_includes by_address[other.mail].subject, '1 open'
  end

  def test_a_locked_recipient_gets_nothing
    locked = person('Locked')
    locked.update!(status: User::STATUS_LOCKED)

    run = run_digest(settings: { user_ids: [locked.id.to_s, @reader.id.to_s] })

    assert_equal [@reader.id], run.sent
    assert_equal [[@reader.mail]], deliveries.map(&:to)
  end

  def test_a_recipient_with_nothing_to_see_gets_no_mail_and_the_run_says_so
    stranger = User.generate!
    [@project, @child].each { |project| project.update!(is_public: false) }
    out = StringIO.new

    run = run_digest(settings: { user_ids: [stranger.id.to_s] }, out: out)

    assert_empty run.sent
    assert_empty run.failed
    assert_empty deliveries
    assert_includes out.string, "nothing to report for user #{stranger.id}"
  end

  def test_without_a_project_nothing_is_sent_and_the_reason_is_given
    [[], [''], ['999999']].each do |ids|
      run = run_digest(settings: { project_ids: ids })

      assert_match(/no project/i, run.problem, ids.inspect)
    end
    assert_empty deliveries
  end

  def test_without_a_recipient_nothing_is_sent_and_the_reason_is_given
    @reader.update!(status: User::STATUS_LOCKED)

    [[], [''], [@reader.id.to_s]].each do |ids|
      run = run_digest(settings: { user_ids: ids })

      assert_match(/no active recipient/i, run.problem, ids.inspect)
    end
    assert_empty deliveries
  end

  def test_an_unknown_time_zone_sends_nothing
    run = run_digest(settings: { time_zone: 'Nowhere/Here' })

    assert_match(/time zone/i, run.problem)
    assert_empty deliveries
  end

  def test_the_time_zone_is_utc_until_one_is_chosen
    with_digest_settings(time_zone: '') { assert_equal 'UTC', TeamDigest::Settings.new.time_zone.name }
  end

  def test_unassigned_tickets_and_an_empty_completed_list_are_labelled
    Journal.delete_all
    ticket('Nobody has it')

    run_digest

    bodies(deliveries.sole).each do |body|
      assert_includes body, 'Unassigned'
      assert_includes body, 'Nothing was completed.'
    end
  end

  def test_redmines_plain_text_only_setting_is_followed
    with_settings(plain_text_mail: '1') { run_digest }

    mail = deliveries.sole
    assert_not mail.multipart?
    assert_includes mail.decoded, 'Still open'
  end

  # --- the period

  def last_run(user) = TeamDigest::LastRun.read(User.find(user.id))

  def run_at(time, **options) = at(time) { run_digest(**options) }

  def assert_listed(mail, subject, listed: true)
    bodies(mail).each { |body| assert_equal listed, body.include?(subject), "#{subject} listed: #{!listed}" }
  end

  def test_what_is_completed_after_a_run_is_in_the_next_one
    with_settings(date_format: '%Y-%m-%d') do
      run_at('2027-03-10 18:00')
      move(ticket('Late work'), 'Closed', by: @ben, on: '2027-03-10 20:00')
      run_at('2027-03-11 18:00')
    end

    first, second = deliveries
    assert_listed first, 'Late work', listed: false
    assert_listed second, 'Late work'
    assert_listed second, 'Done today', listed: false
    bodies(second).each { |body| assert_includes body, 'from 2027-03-10 18:00 to 2027-03-11 18:00 (Tokyo)' }
  end

  def test_a_ticket_completed_exactly_when_a_run_starts_is_in_one_digest_only
    move(ticket('On the boundary'), 'Closed', by: @ben, on: '2027-03-10 18:00')

    run_at('2027-03-10 18:00')
    run_at('2027-03-11 18:00')
    run_at('2027-03-12 18:00')

    assert_equal [false, true, false], deliveries.map { |mail| mail.text_part.decoded.include?('On the boundary') }
  end

  def test_the_first_run_starts_at_local_midnight
    move(ticket('Last evening'), 'Closed', by: @ben, on: '2027-03-09 23:59')
    move(ticket('At midnight'), 'Closed', by: @ben, on: '2027-03-10 00:00')

    run_digest

    assert_listed deliveries.sole, 'Last evening', listed: false
    assert_listed deliveries.sole, 'At midnight'
  end

  def test_each_recipient_has_their_own_period
    second = person('Second')
    both = { user_ids: [@reader.id.to_s, second.id.to_s] }

    run_at('2027-03-10 09:00', settings: both)
    refusing(@reader.mail) { run_at('2027-03-10 18:00', settings: both) }
    assert_equal local('2027-03-10 09:00'), last_run(@reader)
    assert_equal local('2027-03-10 18:00'), last_run(second)
    deliveries.clear
    run_at('2027-03-11 18:00', settings: both)

    by_address = deliveries.index_by { |mail| mail.to.sole }
    assert_listed by_address[@reader.mail], 'Done today'
    assert_listed by_address[second.mail], 'Done today', listed: false
  end

  def test_a_failed_first_delivery_does_not_lose_that_day_either
    refusing(@reader.mail) { run_at('2027-03-10 18:00') }

    run_at('2027-03-11 18:00')

    assert_listed deliveries.sole, 'Done today'
  end

  def test_mail_that_cannot_go_out_does_not_move_the_period
    ActionMailer::Base.stubs(:perform_deliveries).returns(false)

    run_digest

    # Still owed everything since the first digest would have started.
    assert_equal local('2027-03-10 00:00'), last_run(@reader)
  end

  def test_a_dry_run_and_a_test_address_do_not_move_the_period
    run_digest(dry_run: true)
    run_digest(test_to: @reader.mail)
    assert_nil last_run(@reader)

    run_at('2027-03-10 12:00')
    run_digest(dry_run: true)
    run_digest(test_to: @reader.mail)
    assert_equal local('2027-03-10 12:00'), last_run(@reader)
  end

  def test_a_run_with_nothing_to_report_counts_as_a_run
    stranger = User.generate!
    [@project, @child].each { |project| project.update!(is_public: false) }

    run_digest(settings: { user_ids: [stranger.id.to_s] })

    assert_equal local(NOW), last_run(stranger)
  end

  def test_since_widens_past_the_previous_run
    run_at('2027-03-10 18:00')

    run_at('2027-03-11 18:00', since: '2027-03-10')

    assert_listed deliveries.last, 'Done today'
  end

  def test_a_long_pause_looks_back_fourteen_days_only
    run_at('2027-02-01 18:00')
    move(ticket('Twenty days old'), 'Closed', by: @ben, on: '2027-02-18 12:00')
    move(ticket('Thirteen days old'), 'Closed', by: @ben, on: '2027-02-25 12:00')

    run_digest

    assert_listed deliveries.last, 'Twenty days old', listed: false
    assert_listed deliveries.last, 'Thirteen days old'
  end

  def test_saving_their_own_account_preferences_keeps_the_period
    run_digest
    preference = User.find(@reader.id).pref

    preference.safe_attributes = { 'hide_mail' => '0', 'time_zone' => 'Tokyo' }
    preference.save!

    assert_equal local(NOW), last_run(@reader)
  end

  def test_an_unreadable_stored_time_is_treated_as_a_first_run
    preference = User.find(@reader.id).pref
    preference[TeamDigest::LastRun::KEY] = 'not a time'
    preference.save!

    run = run_digest

    assert_empty run.failed
    assert_listed deliveries.sole, 'Done today'
  end

  def test_a_period_that_cannot_be_stored_is_a_failure_and_the_others_still_go_out
    second = person('Second')
    both = { user_ids: [@reader.id.to_s, second.id.to_s] }
    run_at('2027-03-10 09:00', settings: both)
    deliveries.clear
    TeamDigest::LastRun.stubs(:record).raises(RuntimeError).then.returns(true)

    run = run_digest(settings: both)

    assert_equal [@reader.id], run.failed
    assert_equal 2, deliveries.size
  end

  # --- delivery

  def test_a_successful_send_leaves_no_ticket_text_or_address_in_the_log_even_at_debug_level
    log = capture_log { run_digest }

    assert_equal 1, deliveries.size
    ['Still open', 'Done today', @reader.mail].each { |text| assert_not_includes log, text }
  end

  def test_an_error_while_building_one_digest_does_not_stop_the_others
    second = person('Second')
    # Recipients are taken in id order, so the first digest is the reader's.
    TeamDigest::Report.any_instance.stubs(:empty?).raises(RuntimeError, 'Still open').then.returns(false)
    run = nil

    log = capture_log { run = run_digest(settings: { user_ids: [@reader.id.to_s, second.id.to_s] }) }

    assert_equal [@reader.id], run.failed
    assert_equal [second.id], run.sent
    assert_not_includes log, 'Still open'
  end


  def test_one_failed_delivery_does_not_stop_the_others_and_is_reported_without_details
    second = person('Second')
    log = nil
    run = nil

    refusing(@reader.mail) do
      log = capture_log { run = run_digest(settings: { user_ids: [@reader.id.to_s, second.id.to_s] }) }
      assert_not ActionMailer::Base.raise_delivery_errors, 'the setting is put back'
    end

    assert_equal [@reader.id], run.failed
    assert_equal [second.id], run.sent
    assert_equal [[second.mail]], deliveries.map(&:to)
    assert_includes log, "user #{@reader.id} failed: Net::SMTPFatalError"
    ['550 refused', @reader.mail, second.mail, 'Still open', 'Done today'].each { |text| assert_not_includes log, text }
  end

  def test_a_recipient_without_an_address_is_a_failure
    EmailAddress.where(user_id: @reader.id).delete_all

    run = run_digest

    assert_equal [@reader.id], run.failed
    assert_empty deliveries
  end

  def test_mail_switched_off_in_the_server_configuration_is_a_failure
    ActionMailer::Base.stubs(:perform_deliveries).returns(false)

    run = run_digest

    assert_equal [@reader.id], run.failed
    assert_empty run.sent
  end

  # --- dry run and test address

  def test_a_dry_run_prints_and_sends_nothing
    out = StringIO.new

    run = run_digest(dry_run: true, out: out)

    assert_empty deliveries
    assert_empty run.failed
    ["would send to #{@reader.mail}", 'Still open', 'Done today'].each { |text| assert_includes out.string, text }
  end

  def test_a_dry_run_says_when_the_mail_could_not_go_out
    ActionMailer::Base.stubs(:perform_deliveries).returns(false)
    out = StringIO.new

    run = run_digest(dry_run: true, out: out)

    assert_empty run.sent
    assert_empty run.failed
    assert_includes out.string, "would NOT send to user #{@reader.id} (email delivery is not configured)"
  end

  def test_a_test_address_mails_only_that_user_with_that_users_view
    ticket('Secret plan', assigned_to: @asha, is_private: true)
    tester = person('Tester')
    limit_visibility(tester)

    run = run_digest(test_to: tester.mail.upcase)

    assert_equal [tester.id], run.sent
    mail = deliveries.sole
    assert_equal [tester.mail], mail.to
    assert mail.subject.start_with?('[TEST] ')
    bodies(mail).each { |body| assert_not_includes body, 'Secret plan' }
  end

  def test_a_test_address_works_before_any_recipient_is_chosen
    run = run_digest(settings: { user_ids: [] }, test_to: @asha.mail)

    assert_equal [@asha.id], run.sent
  end

  def test_a_test_address_that_is_no_active_user_sends_nothing
    locked = person('Locked')
    locked.update!(status: User::STATUS_LOCKED)

    ['stranger@example.test', locked.mail].each do |address|
      run = run_digest(test_to: address)

      assert_match(/TEST_TO/, run.problem)
      assert_not_includes run.problem, address
    end
    assert_empty deliveries
  end

  # --- personal copies

  ONLY_OWN = 'Only your own tickets.'

  def run_with_copies(**options)
    extra = options.delete(:settings) || {}
    run_digest(settings: { personal_copies: '1' }.merge(extra), **options)
  end

  def copy_for(user) = deliveries.find { |mail| mail.to == [user.mail] }

  def test_involved_people_get_their_own_tickets_only
    ticket('Ben has it', assigned_to: @ben)
    other = person('Other')
    move(ticket('Somebody else', assigned_to: other, project: Project.find(@project.id)), 'Closed', by: other)

    run = run_with_copies

    assert_equal [@reader.id, @asha.id, @ben.id, other.id].sort, run.sent.sort
    assert_equal 4, deliveries.size
    assert_listed copy_for(@asha), 'Done today'
    assert_listed copy_for(@asha), 'Still open'
    assert_listed copy_for(@asha), 'Somebody else', listed: false
    assert_listed copy_for(@asha), 'Ben has it', listed: false
    assert_listed copy_for(@ben), 'Done today'
    assert_listed copy_for(@ben), 'Ben has it'
    assert_listed copy_for(@ben), 'Still open', listed: false
    assert_listed copy_for(@ben), 'Somebody else', listed: false
    [@asha, @ben, other].each { |user| assert_listed copy_for(user), ONLY_OWN }
    assert_listed copy_for(@reader), ONLY_OWN, listed: false
  end

  def test_the_resolver_field_user_gets_a_copy
    field = IssueCustomField.generate!(field_format: 'user', is_for_all: true, trackers: Tracker.all)
    resolver = person('Resolver')
    @done.reload.custom_field_values = { field.id.to_s => resolver.id.to_s }
    @done.save!

    run_with_copies(settings: { resolver_field_id: field.id.to_s })

    assert_listed copy_for(resolver), 'Done today'
    assert_nil copy_for(@ben), 'the credit went to the resolver'
  end

  def test_no_personal_copies_by_default
    run = run_digest

    assert_equal [@reader.id], run.sent
    assert_equal [[@reader.mail]], deliveries.map(&:to)
    assert_listed deliveries.sole, ONLY_OWN, listed: false
    assert_nil last_run(@ben)
  end

  def test_a_chosen_recipient_gets_one_mail
    run_with_copies(settings: { user_ids: [@ben.id.to_s] })

    assert_equal [[@ben.mail], [@asha.mail]], deliveries.map(&:to)
    assert_listed copy_for(@ben), ONLY_OWN, listed: false
    assert_listed copy_for(@ben), 'Still open'
  end

  def test_no_events_and_locked_users_get_no_copy
    @asha.update!(mail_notification: 'none')
    @ben.update!(status: User::STATUS_LOCKED)

    run = run_with_copies

    assert_equal [@reader.id], run.sent
    assert_empty run.failed
    assert_equal [[@reader.mail]], deliveries.map(&:to)
  end

  def test_a_person_with_nothing_listed_gets_no_mail_and_it_counts_as_a_run
    other = person('Other')
    move(ticket('Only started', assigned_to: other, project: Project.find(@project.id)), 'Assigned', by: @reader)

    run = run_with_copies

    assert_nil copy_for(other)
    assert_not_includes run.failed, other.id
    assert_equal local(NOW), last_run(other)
  end

  def test_someone_without_an_address_gets_no_copy_and_no_failure
    EmailAddress.where(user_id: @asha.id).delete_all
    EmailAddress.where(user_id: @ben.id).update_all(address: '')

    run = run_with_copies

    assert_empty run.failed
    assert_equal [@reader.id], run.sent
    assert_nil last_run(@asha)
    assert_nil last_run(@ben)
  end

  def test_a_chosen_recipient_without_an_address_stays_a_failure_with_copies_on
    EmailAddress.where(user_id: @reader.id).delete_all

    run = run_with_copies

    assert_equal [@reader.id], run.failed
    assert_equal [@asha.id, @ben.id].sort, run.sent.sort
    assert_not_nil last_run(@reader)
  end

  def test_first_personal_copy_covers_since_the_last_team_run
    run_at('2027-03-10 18:00')
    move(ticket('Late work'), 'Closed', by: @ben, on: '2027-03-10 20:00')
    deliveries.clear

    at('2027-03-11 18:00') { run_with_copies }

    assert_listed copy_for(@ben), 'Late work'
    assert_listed copy_for(@ben), 'Done today', listed: false
    assert_equal local('2027-03-11 18:00'), last_run(@ben)

    deliveries.clear
    move(ticket('Next day'), 'Closed', by: @ben, on: '2027-03-11 20:00')
    at('2027-03-12 18:00') { run_with_copies }

    assert_listed copy_for(@ben), 'Next day'
    assert_listed copy_for(@ben), 'Late work', listed: false
  end

  def test_a_failed_first_copy_does_not_lose_the_period
    run_at('2027-03-10 18:00')
    move(ticket('Late work'), 'Closed', by: @ben, on: '2027-03-10 20:00')
    refusing(@ben.mail) { at('2027-03-11 18:00') { run_with_copies } }
    deliveries.clear

    at('2027-03-12 18:00') { run_with_copies }

    assert_listed copy_for(@ben), 'Late work'
  end

  def test_since_reaches_people_whose_work_is_older_than_fourteen_days
    older = person('Older')
    move(ticket('Long ago'), 'Closed', by: older, on: '2027-02-01 12:00')

    run_with_copies
    assert_nil copy_for(older)
    run_with_copies(since: '2027-02-01')

    assert_listed copy_for(older), 'Long ago'
  end

  def test_dry_run_moves_no_period
    out = StringIO.new

    run = run_with_copies(dry_run: true, out: out)

    assert_empty deliveries
    assert_equal [@reader.id, @asha.id, @ben.id].sort, run.sent.sort
    [@asha, @ben].each { |user| assert_includes out.string, "would send to #{user.mail}" }
    assert_includes out.string, ONLY_OWN
    [@reader, @asha, @ben].each { |user| assert_nil last_run(user) }
  end

  def test_test_to_sends_one_mail
    run = run_with_copies(test_to: @asha.mail)

    assert_equal [@asha.id], run.sent
    assert_equal [@asha.mail], deliveries.sole.to
    assert_nil last_run(@asha)
    assert_nil last_run(@ben)
  end

  def test_one_failed_copy_does_not_stop_the_rest
    run = nil
    log = nil

    refusing(@asha.mail) { log = capture_log { run = run_with_copies } }

    assert_equal [@asha.id], run.failed
    assert_equal [@reader.id, @ben.id].sort, run.sent.sort
    assert_equal [@reader.mail, @ben.mail].sort, deliveries.flat_map(&:to).sort
    [@asha.mail, 'Still open', 'Done today'].each { |text| assert_not_includes log, text }
  end

  def test_copy_follows_the_persons_permissions
    secret = ticket('Secret plan', assigned_to: @asha, is_private: true)
    move(secret, 'Closed', by: @ben)
    limit_visibility(@ben)

    run_with_copies

    assert_listed copy_for(@ben), 'Done today'
    assert_listed copy_for(@ben), 'Secret plan', listed: false
    bodies(copy_for(@ben)).each { |body| assert_not_includes body, "/issues/#{secret.id}" }
    assert_includes copy_for(@ben).subject, '1 completed'
    assert_listed copy_for(@asha), 'Secret plan'
  end
end
