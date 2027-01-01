# frozen_string_literal: true

# Ticket mail only to the assignee, when the ticket is created or assigned to them, and to the people @mentioned in
# that ticket or update. Redmine sends every ticket mail through the two methods in Delivery, so nothing else is
# touched: not the watchers, people's preferences, or the recipients of news, wiki, documents and forums.
module QuietTicketMail
  # While switched on, Redmine's own method (super) is not called: this list replaces its list.
  module Delivery
    def deliver_issue_add(issue)
      return super unless QuietTicketMail.enabled?

      QuietTicketMail.added(issue).each { |user| issue_add(user, issue).deliver_later }
    end

    def deliver_issue_edit(journal)
      return super unless QuietTicketMail.enabled?

      QuietTicketMail.edited(journal).each { |user| issue_edit(user, journal).deliver_later }
    end
  end

  module_function

  def install = Mailer.singleton_class.prepend(Delivery)

  # On until it is saved unticked.
  def enabled? = Setting.plugin_quiet_ticket_mail.to_h.stringify_keys.fetch('enabled', '1').to_s == '1'

  def added(issue)
    assignees(issue.assigned_to, issue) | issue.notified_mentions
  end

  def edited(journal)
    issue = journal.journalized
    users = assignees(Principal.find_by(id: journal.new_value_for('assigned_to_id')), issue) | journal.notified_mentions
    # The issue keeps the people mentioned in its description, also when this update did not change it: a later
    # save of the same object, or the private comment that Redmine splits off an update.
    users |= issue.notified_mentions if journal.detail_for_attribute('description')
    users.select { |user| journal.visible?(user) }
  end

  # The person, or the group's members, without those who are locked, chose "no events" or may not see the ticket.
  def assignees(principal, issue)
    users = principal.is_a?(Group) ? principal.users.to_a : [principal].compact
    users.select do |user|
      user.active? && user.mail_notification.present? && user.mail_notification != 'none' && issue.visible?(user)
    end
  end
end
