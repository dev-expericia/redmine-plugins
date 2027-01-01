# frozen_string_literal: true

# A made-up shop project with one subproject, planning in its own versions. "Today" is 15 December 2026.
# Needs ProjectOverviewTestData.
module ProjectOverviewReleaseData
  def setup_release_data
    setup_overview_data
    IssueStatus.generate!(name: 'In Progress')
    @shop = release_project(new_project(name: 'Made-up shop'))
    @till = release_project(new_project(parent: @shop, name: 'Till'))
    configure(release_project_ids: [@shop.id.to_s])
  end

  def version(name, due = nil, project: @shop, **attributes)
    Version.generate!(project: project, name: name, effective_date: due, sharing: 'descendants', **attributes)
  end

  def in_version(version, status: 'New', project: @shop, assigned_to: @asha, **attributes)
    ticket(author: @quinn, project: project, fixed_version: version, assigned_to: assigned_to,
           status: status(status), **attributes)
  end

  # Gives +user+ a role in +project+ that sees public tickets and their own, not other people's private ones.
  def limit_visibility(user, project)
    Member.where(project_id: project.self_and_descendants.ids, user_id: user.id).destroy_all
    project.self_and_descendants.each { |one| User.add_to_project(user, one, Role.find(2)) }
  end

  private

  def release_project(project) = join(project, @asha, @ben, @cara, @quinn, @viewer)
end
