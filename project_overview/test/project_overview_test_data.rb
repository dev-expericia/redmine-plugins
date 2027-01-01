# frozen_string_literal: true

# A made-up project with made-up people. "Today" is 15 December 2026, 12:00 in Tokyo (03:00 UTC).
module ProjectOverviewTestData
  ZONE = 'Tokyo'
  NOW = '2026-12-15 12:00'

  def setup_overview_data
    travel_to local(NOW)
    Setting.stubs(:notified_events).returns([])
    Setting.plugin_project_overview = { 'time_zone' => ZONE }
    @project = new_project
    @asha = person('Asha')
    @ben = person('Ben', Role.find(2)) # Developer: does not see other people's private tickets
    @cara = person('Cara')
    @quinn = person('Quinn')
    @viewer = person('Viewer')
    User.current = @viewer
  end

  # Changes single settings and keeps the rest.
  def configure(**values)
    Setting.plugin_project_overview = Setting.plugin_project_overview.to_h.merge(values.stringify_keys)
  end

  def new_project(parent: nil, **attributes)
    project = parent ? Project.generate_with_parent!(parent, **attributes) : Project.generate!(**attributes)
    project.update!(enabled_module_names: ['issue_tracking'])
    project
  end

  def person(firstname, role = Role.find(1), project: @project)
    user = User.generate!(firstname: firstname, lastname: 'Example')
    User.add_to_project(user, project, role)
    user
  end

  def join(project, *users, role: Role.find(1))
    users.each { |user| User.add_to_project(user, project, role) }
    project
  end

  def support_project(parent: nil, **attributes)
    project = join(new_project(parent: parent, **attributes), @asha, @ben, @cara, @quinn, @viewer)
    chosen = Array(Setting.plugin_project_overview['support_project_ids'])
    configure(support_project_ids: chosen + [(parent ? parent.id : project.id).to_s])
    project
  end

  def resolver_field(**attributes)
    field = IssueCustomField.generate!(field_format: 'user', is_for_all: true, trackers: Tracker.all.to_a,
                                       **attributes)
    configure(resolver_field_id: field.id.to_s)
    field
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

  def ticket(author: @quinn, project: @project, **attributes)
    Issue.generate!(project: project, tracker_id: 1, author: author, status: status('New'), **attributes)
  end

  def move(issue, to, by, **attributes)
    fresh = Issue.find(issue.id) # so that each move gets its own journal
    fresh.init_journal(by)
    fresh.status = status(to)
    attributes.each { |name, value| fresh.public_send("#{name}=", value) }
    fresh.save!
  end

  def count_queries(&block)
    count = 0
    counter = lambda do |*, payload|
      count += 1 unless payload[:cached] || %w[SCHEMA TRANSACTION CACHE].include?(payload[:name])
    end
    ActiveSupport::Notifications.subscribed(counter, 'sql.active_record', &block)
    count
  end
end
