# frozen_string_literal: true

# A made-up project with made-up people. Roles are made here so that who sees what does not depend on fixtures.
module QuietTicketMailTestData
  PERMISSIONS = %i[view_issues add_issues edit_issues add_issue_notes set_notes_private manage_issue_relations
                   manage_subtasks add_issue_watchers view_news comment_news].freeze

  def setup_quiet_data
    @full_role = Role.generate!(permissions: PERMISSIONS + [:view_private_notes], issues_visibility: 'all')
    # Sees neither other people's private tickets nor private notes.
    @limited_role = Role.generate!(permissions: PERMISSIONS, issues_visibility: 'default')
    @project = Project.generate!
    @project.update!(enabled_module_names: ['issue_tracking'])
    @holder = person('Holder')
    @taker = person('Taker')
    @watcher = person('Watcher')
    @follower = person('Follower')
    @writer = person('Writer')
    User.current = @writer
  end

  def person(firstname)
    user = User.generate!(firstname: firstname, lastname: 'Example')
    User.add_to_project(user, @project, @full_role)
    user
  end

  def limit_visibility(user)
    Member.find_by!(project_id: @project.id, user_id: user.id).update!(role_ids: [@limited_role.id])
  end

  def open_status = IssueStatus.where(is_closed: false).sorted.first

  def other_status = IssueStatus.where(is_closed: false).sorted.second

  def closed_status = IssueStatus.where(is_closed: true).sorted.first

  def ticket(**attributes, &block)
    Issue.generate!(project: @project, tracker: @project.trackers.first, author: @writer,
                    status: open_status, **attributes, &block)
  end
end
