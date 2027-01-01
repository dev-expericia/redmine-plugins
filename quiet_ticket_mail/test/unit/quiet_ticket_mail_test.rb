# frozen_string_literal: true

require File.expand_path('../../../../test/test_helper', __dir__)
require File.expand_path('../quiet_ticket_mail_test_data', __dir__)

# Who really gets a mail when a ticket is created or updated. Everything goes through Redmine's own callbacks.
class QuietTicketMailTest < ActiveSupport::TestCase
  include QuietTicketMailTestData

  ON = {}.freeze # never saved: on by default
  OFF = { 'enabled' => '0' }.freeze

  # Stands for another plugin that prepends the same two methods on top of this one and passes the call on.
  module OtherPlugin
    class << self
      attr_accessor :calls
    end

    def deliver_issue_add(issue)
      OtherPlugin.calls&.push(:add)
      super
    end

    def deliver_issue_edit(journal)
      OtherPlugin.calls&.push(:edit)
      super
    end
  end

  setup do
    setup_quiet_data
    Setting.stubs(:notified_events).returns(%w[issue_added issue_updated])
    # holder has tickets, taker takes them over, watcher watches, follower wants every event, writer writes them.
    [@holder, @taker, @watcher, @writer].each { |user| prefer(user, 'only_assigned') }
    prefer(@follower, 'all')
    ActionMailer::Base.deliveries.clear
  end
  teardown do
    OtherPlugin.calls = nil
    User.current = nil
  end

  # --- created

  def test_a_new_ticket_mails_only_the_assignee
    assert_mailed([@holder]) { create(assigned_to: @holder, watchers: [@watcher]) }
  end

  def test_a_new_ticket_also_mails_people_mentioned_in_it
    assert_mailed([@holder, @taker]) { create(assigned_to: @holder, description: "For @#{@taker.login} to know") }
  end

  def test_someone_both_assigned_and_mentioned_gets_one_mail
    assert_mailed([@holder]) { create(assigned_to: @holder, description: "Hello @#{@holder.login}") }
  end

  def test_a_new_ticket_without_assignee_or_mention_mails_nobody
    assert_mailed([]) { create(watchers: [@watcher]) }
  end

  def test_a_high_priority_ticket_does_not_mail_those_who_asked_for_high_priority
    @watcher.pref.update!(notify_about_high_priority_issues: '1')

    assert_mailed([@holder]) { create(assigned_to: @holder, priority: IssuePriority.active.sorted.last) }
  end

  # --- assigned

  def test_reassigning_mails_the_new_assignee_and_not_the_previous_one
    issue = existing(assigned_to: @holder)

    assert_mailed([@taker]) { update(issue, assigned_to: @taker) }
  end

  def test_reassigning_with_a_comment_also_mails_people_mentioned_in_it
    issue = existing(assigned_to: @holder)

    assert_mailed([@taker, @watcher]) { update(issue, "See @#{@watcher.login}", assigned_to: @taker) }
  end

  def test_assigning_an_unassigned_ticket_mails_the_assignee
    issue = existing

    assert_mailed([@taker]) { update(issue, assigned_to: @taker) }
  end

  def test_removing_the_assignee_mails_nobody
    issue = existing(assigned_to: @holder)

    assert_mailed([]) { update(issue, assigned_to: nil) }
  end

  def test_assigning_to_oneself_follows_the_accounts_own_setting
    assert_mailed([@taker]) { update(existing, by: @taker, assigned_to: @taker) }

    @taker.pref.update!(no_self_notified: '1')
    assert_mailed([]) { update(existing, by: @taker, assigned_to: @taker) }
  end

  def test_an_assigned_group_means_its_active_members
    with_settings issue_group_assignment: '1' do
      locked = person('Locked')
      prefer(locked, 'all')
      prefer(@watcher, 'none')
      group = Group.generate!
      group.users << [@holder, @taker, @watcher, locked]
      User.add_to_project(group, @project, @full_role)
      locked.update_columns(status: User::STATUS_LOCKED)

      assert_mailed([@holder, @taker]) { create(assigned_to: group) }
      assert_mailed([@holder, @taker]) { update(existing, assigned_to: group) }
      assert_mailed([]) { update(existing(assigned_to: group), 'Any news?') }
    end
  end

  def test_an_assignee_with_no_events_gets_nothing
    prefer(@holder, 'none')

    assert_mailed([]) { create(assigned_to: @holder, description: "@#{@holder.login}") }
    assert_mailed([]) { update(existing, "@#{@holder.login}", assigned_to: @holder) }
  end

  def test_an_assignee_who_wants_all_events_is_mailed_when_assigned_only
    issue = existing(assigned_to: @holder, watchers: [@follower])

    assert_mailed([@follower]) { update(issue, assigned_to: @follower) }
    assert_mailed([]) { update(issue, 'Working on it') }
  end

  # --- any other update

  def test_a_comment_without_a_mention_mails_nobody
    issue = existing(assigned_to: @holder, watchers: [@watcher])

    assert_mailed([]) { update(issue, 'Any news?', by: @taker) }
  end

  def test_a_status_change_mails_nobody
    issue = existing(assigned_to: @holder, watchers: [@watcher])

    assert_mailed([]) { update(issue, by: @taker, status: other_status) }
  end

  def test_a_comment_mails_only_the_people_mentioned_in_it
    issue = existing(assigned_to: @holder, watchers: [@watcher])

    assert_mailed([@taker]) { update(issue, "Can you look, @#{@taker.login}?") }
  end

  def test_a_mention_added_to_the_description_mails_that_person_once
    issue = existing(assigned_to: @holder, description: "Ask @#{@watcher.login}")

    assert_mailed([@taker]) { update(issue, description: "Ask @#{@watcher.login} and @#{@taker.login}") }
    assert_mailed([]) { update(issue, 'Thanks') }
  end

  # The same object saved again, as a plugin or a script may do.
  def test_a_mention_in_the_description_is_not_mailed_again_by_a_later_update
    issue = nil
    assert_mailed([@taker]) { issue = create(description: "Ask @#{@taker.login}") }

    assert_mailed([]) do
      issue.init_journal(@writer, 'Any news?')
      issue.save!
    end
  end

  def test_adding_a_subtask_or_a_relation_mails_nobody_about_the_other_ticket
    parent = existing(assigned_to: @holder)
    other = existing(assigned_to: @holder)

    assert_mailed([@taker]) { create(assigned_to: @taker, parent_issue_id: parent.id) }
    assert_mailed([]) do
      relation = IssueRelation.new(issue_from: parent, issue_to: other, relation_type: 'relates')
      relation.init_journals(@writer)
      relation.save!
    end
    assert_equal 1, Issue.find(other.id).journals.count
  end

  def test_closing_a_duplicate_along_with_its_original_mails_nobody
    original = existing(assigned_to: @holder)
    duplicate = existing(assigned_to: @taker)
    IssueRelation.create!(issue_from: duplicate, issue_to: original, relation_type: 'duplicates')

    assert_mailed([]) { update(original, 'Done', status: closed_status) }
    assert Issue.find(duplicate.id).closed?
  end

  # --- private

  def test_nobody_is_mailed_about_a_private_ticket_they_may_not_see
    limit_visibility(@taker)

    assert_mailed([@holder]) { create(assigned_to: @holder, is_private: true, description: "@#{@taker.login}") }
    assert_mailed([]) { update(existing(assigned_to: @holder, is_private: true), "@#{@taker.login}") }
    assert_mailed([@taker]) { update(existing(assigned_to: @holder, is_private: true), assigned_to: @taker) }
  end

  def test_an_assignee_outside_the_project_is_not_mailed
    outsider = User.generate!
    prefer(outsider, 'all')
    @project.update!(is_public: false)
    issue = existing
    issue.init_journal(@writer)
    issue.assigned_to = outsider

    assert_mailed([]) { issue.save!(validate: false) }
  end

  def test_a_private_comment_mails_only_mentioned_people_who_may_see_it
    limit_visibility(@taker)
    issue = existing(assigned_to: @holder)

    assert_mailed([@watcher]) { update(issue, "@#{@taker.login} @#{@watcher.login}", private_notes: true) }
  end

  def test_assigning_with_a_private_comment_mails_the_assignee_without_the_comment
    limit_visibility(@taker)
    issue = existing(assigned_to: @holder)

    assert_mailed([@taker]) { update(issue, 'Secret words', private_notes: true, assigned_to: @taker) }
    assert_mail_body_no_match 'Secret words', ActionMailer::Base.deliveries.last
  end

  # Redmine itself sends the private comment to people mentioned in the description.
  def test_a_private_comment_is_not_sent_to_people_mentioned_in_the_description
    limit_visibility(@taker)
    issue = existing(assigned_to: @holder)

    assert_mailed([@taker]) { update(issue, 'Secret words', private_notes: true, description: "Ask @#{@taker.login}") }
    assert_mail_body_no_match 'Secret words', ActionMailer::Base.deliveries.last
  end

  # --- the setting, other mail and other plugins

  def test_watcher_lists_are_not_changed
    issue = existing(assigned_to: @holder, watchers: [@watcher])
    update(issue, 'Any news?', assigned_to: @taker)

    assert_includes Issue.find(issue.id).watcher_users, @watcher
  end

  def test_switched_off_restores_redmines_own_recipients
    issue = existing(assigned_to: @holder, watchers: [@watcher])
    prefer(@writer, 'only_my_events')

    assert_mailed([@holder, @watcher, @follower, @writer], OFF) { create(assigned_to: @holder, watchers: [@watcher]) }
    assert_mailed([@holder, @taker, @watcher, @follower, @writer], OFF) { update(issue, assigned_to: @taker) }
    assert_mailed([@taker, @watcher, @follower, @writer], OFF) { update(issue, 'Any news?') }
  end

  def test_an_event_switched_off_in_redmine_stays_off
    Setting.stubs(:notified_events).returns(%w[issue_added])

    assert_mailed([]) { update(existing, "@#{@taker.login}", assigned_to: @holder) }
  end

  def test_news_still_goes_to_watchers_and_members
    Setting.stubs(:notified_events).returns(%w[news_added news_comment_added])
    @project.enable_module!(:news)
    news = nil
    assert_mailed([@holder, @taker, @watcher, @follower, @writer]) do
      news = News.create!(project: @project, author: @writer, title: 'Hello', description: 'World')
    end
    outsider = User.generate!
    prefer(outsider, 'only_assigned')
    news.add_watcher(outsider)

    assert_mailed([@holder, @taker, @watcher, @follower, @writer, outsider]) do
      News.find(news.id).comments.create!(author: @writer, content: 'First')
    end
  end

  def test_the_recipients_are_chosen_when_the_mail_is_queued
    issue = existing(assigned_to: @holder, watchers: [@watcher])
    adapter = ActiveJob::QueueAdapters::TestAdapter.new
    was = Mailer::DeliveryJob.queue_adapter
    Mailer::DeliveryJob.queue_adapter = adapter
    assert_mailed([]) { update(issue, assigned_to: @taker) }
    assert_equal 1, adapter.enqueued_jobs.size

    assert_mailed([@taker]) { adapter.enqueued_jobs.each { |job| ActiveJob::Base.execute(job.stringify_keys) } }
  ensure
    Mailer::DeliveryJob.queue_adapter = was
  end

  def test_the_override_is_installed_once
    2.times { QuietTicketMail.install }

    assert_equal 1, Mailer.singleton_class.ancestors.count(QuietTicketMail::Delivery)
  end

  def test_another_plugin_on_top_that_passes_the_call_on_keeps_both_working
    Mailer.singleton_class.prepend(OtherPlugin)
    QuietTicketMail.install
    OtherPlugin.calls = []
    issue = nil

    assert_mailed([@holder]) { issue = create(assigned_to: @holder, watchers: [@watcher]) }
    assert_mailed([@taker]) { update(Issue.find(issue.id), assigned_to: @taker) }
    assert_equal %i[add edit], OtherPlugin.calls
    assert_equal 1, Mailer.singleton_class.ancestors.count(QuietTicketMail::Delivery)
  end

  private

  def prefer(user, events)
    user.update!(mail_notification: events)
    user.pref.update!(no_self_notified: '0')
  end

  # Issue.generate! sends no mail unless told to, and Issue.new drops watchers given to it.
  def create(watchers: [], notify: true, **attributes)
    issue = ticket(notify: notify, **attributes) { |new_issue| new_issue.watcher_user_ids = watchers.map(&:id) }
    assert_empty watchers - issue.watcher_users.to_a
    issue
  end

  # A ticket whose own creation mail is out of the way, read back as a new request would.
  def existing(**attributes) = Issue.find(create(notify: false, **attributes).id)

  def update(issue, notes = '', by: @writer, private_notes: false, **attributes)
    User.current = by
    issue = Issue.find(issue.id)
    issue.init_journal(by, notes)
    issue.private_notes = private_notes
    issue.attributes = attributes
    issue.save!
  end

  # One mail to each of +users+ and none to anybody else.
  def assert_mailed(users, settings = ON, &block)
    ActionMailer::Base.deliveries.clear
    with_settings(plugin_quiet_ticket_mail: settings, &block)
    assert_equal users.map(&:mail).sort, ActionMailer::Base.deliveries.flat_map(&:to).sort
  end
end
