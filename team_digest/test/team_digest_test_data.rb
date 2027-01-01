# frozen_string_literal: true

# A made-up project with made-up people. "Today" is 10 March 2027, 18:00 in Tokyo (09:00 UTC).
module TeamDigestTestData
  ZONE = 'Tokyo'
  NOW = '2027-03-10 18:00'
  PERMISSIONS = %i[view_issues add_issues edit_issues add_issue_notes].freeze

  # Fails for one address the way a mail server does; everything else is delivered as usual.
  class RefusingDelivery < Mail::TestMailer
    class << self
      attr_accessor :refused
    end

    def deliver!(mail)
      raise Net::SMTPFatalError, "550 refused #{mail.to.join(', ')}" if mail.to.include?(self.class.refused)

      super
    end
  end

  def setup_digest_data
    travel_to local(NOW)
    Setting.stubs(:notified_events).returns([]) # Redmine's own ticket mails would mix with the digest
    @full_role = Role.generate!(permissions: PERMISSIONS + [:view_private_notes], issues_visibility: 'all')
    # Sees neither other people's private tickets nor private comments.
    @limited_role = Role.generate!(permissions: PERMISSIONS, issues_visibility: 'default')
    @project = new_project('Alpha')
    @child = new_project('Alpha child', parent: @project)
    @outside = new_project('Beta')
    @author = person('Author')
    @asha = person('Asha')
    @ben = person('Ben')
    @reader = person('Reader')
    User.current = @author
    ActionMailer::Base.deliveries.clear
  end

  def new_project(name, parent: nil)
    project = parent ? Project.generate_with_parent!(parent, name: name) : Project.generate!(name: name)
    project.update!(enabled_module_names: ['issue_tracking'])
    project
  end

  def person(firstname, role: @full_role)
    user = User.generate!(firstname: firstname, lastname: 'Example')
    [@project, @child, @outside].each { |project| User.add_to_project(user, project, role) }
    user
  end

  def limit_visibility(user)
    Member.where(user_id: user.id).find_each { |member| member.update!(role_ids: [@limited_role.id]) }
    user.reload
  end

  def digest_settings(**overrides)
    { 'project_ids' => [@project.id.to_s], 'user_ids' => [@reader.id.to_s], 'time_zone' => ZONE }
      .merge(overrides.stringify_keys)
  end

  def with_digest_settings(**overrides, &block)
    with_settings(plugin_team_digest: digest_settings(**overrides), &block)
  end

  def local(time) = ActiveSupport::TimeZone[ZONE].parse(time)

  # Runs the block at another local time, then returns to "today".
  def at(time)
    travel_to local(time)
    yield
  ensure
    travel_to local(NOW)
  end

  def status(name) = IssueStatus.find_by!(name: name)

  def ticket(subject = 'A ticket', project: @project, opened: '2027-03-01 12:00', **attributes)
    at(opened) do
      Issue.generate!(project: project, tracker: project.trackers.first, author: @author, subject: subject,
                      status: status('New'), **attributes)
    end
  end

  def move(issue, to, by:, on: '2027-03-10 10:00')
    at(on) do
      fresh = Issue.find(issue.id)
      fresh.init_journal(by)
      fresh.status = status(to)
      fresh.save!
      fresh.journals.reorder(:id).last
    end
  end

  def deliveries = ActionMailer::Base.deliveries

  def bodies(mail) = [mail.text_part.decoded, mail.html_part.decoded]

  # Delivery settings as in production: errors are swallowed unless the plugin asks for them.
  def refusing(address)
    method_was = ActionMailer::Base.delivery_method
    raise_was = ActionMailer::Base.raise_delivery_errors
    ActionMailer::Base.add_delivery_method(:refusing, RefusingDelivery)
    RefusingDelivery.refused = address
    ActionMailer::Base.delivery_method = :refusing
    ActionMailer::Base.raise_delivery_errors = false
    yield
  ensure
    ActionMailer::Base.delivery_method = method_was
    ActionMailer::Base.raise_delivery_errors = raise_was
  end

  # Everything logged at the most talkative level.
  def capture_log
    io = StringIO.new
    logger = ActiveSupport::Logger.new(io)
    logger.level = Logger::DEBUG
    rails_was = Rails.logger
    mailer_was = ActionMailer::Base.logger
    Rails.logger = ActionMailer::Base.logger = logger
    yield
    io.string
  ensure
    Rails.logger = rails_was
    ActionMailer::Base.logger = mailer_was
  end
end
