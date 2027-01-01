# frozen_string_literal: true

require File.expand_path('../../../../test/test_helper', __dir__)
require File.expand_path('../quiet_ticket_mail_test_data', __dir__)

# The ticket pages themselves: new, edit and bulk edit.
class QuietTicketMailPagesTest < Redmine::ControllerTest
  tests IssuesController
  include QuietTicketMailTestData

  setup do
    setup_quiet_data
    Setting.stubs(:notified_events).returns(%w[issue_added issue_updated])
    [@holder, @taker, @watcher, @follower].each { |user| user.update!(mail_notification: 'all') }
    @request.session[:user_id] = @writer.id
    ActionMailer::Base.deliveries.clear
  end
  teardown { User.current = nil }

  def test_the_new_ticket_page_mails_the_assignee_and_the_people_mentioned
    with_settings plugin_quiet_ticket_mail: {} do
      assert_difference 'Issue.count' do
        post :create, params: { project_id: @project.id, issue: {
          tracker_id: @project.trackers.first.id, subject: 'Made up', description: "Ask @#{@taker.login}",
          assigned_to_id: @holder.id, priority_id: IssuePriority.active.first.id,
          watcher_user_ids: [@watcher.id.to_s]
        } }
      end
    end

    assert_includes Issue.order(:id).last.watcher_users, @watcher
    assert_mailed [@holder, @taker]
  end

  def test_the_edit_page_mails_the_new_assignee_and_the_people_mentioned
    issue = ticket(assigned_to: @holder)
    with_settings plugin_quiet_ticket_mail: {} do
      put :update, params: { id: issue.id, issue: { assigned_to_id: @taker.id, notes: "See @#{@watcher.login}" } }
    end

    assert_equal @taker, Issue.find(issue.id).assigned_to
    assert_mailed [@taker, @watcher]
  end

  def test_bulk_edit_mails_the_new_assignee_once_per_ticket_that_changed_hands
    issues = [ticket(assigned_to: @holder), ticket(assigned_to: @taker)]
    with_settings plugin_quiet_ticket_mail: {} do
      post :bulk_update, params: { ids: issues.map(&:id),
                                   issue: { assigned_to_id: @taker.id, priority_id: IssuePriority.active.sorted.last.id } }
    end

    assert_equal [@taker, @taker], issues.map { |issue| Issue.find(issue.id).assigned_to }
    assert_mailed [@taker]
  end

  private

  def assert_mailed(users)
    assert_equal users.map(&:mail).sort, ActionMailer::Base.deliveries.flat_map(&:to).sort
  end
end
