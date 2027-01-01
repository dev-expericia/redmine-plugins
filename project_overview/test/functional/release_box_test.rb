# frozen_string_literal: true

require File.expand_path('../../../../test/test_helper', __dir__)
require File.expand_path('../project_overview_test_data', __dir__)
require File.expand_path('../project_overview_release_data', __dir__)

# The "Sprints and releases" box.
class ProjectOverviewReleaseBoxTest < Redmine::ControllerTest
  include ProjectOverviewTestData
  include ProjectOverviewReleaseData

  tests ProjectsController

  # Stands in for another plugin that adds its own box.
  class BoxListener < Redmine::Hook::ViewListener
    class << self
      attr_accessor :on
    end

    def view_project_overview_above_issue_tracking(context)
      return '' unless self.class.on

      context[:hook_caller].content_tag(:div, 'Another box', class: 'box another-plugin')
    end
  end

  BOX = 'div.project-overview-releases'

  setup do
    setup_release_data
    User.current = nil
    @request.session[:user_id] = @viewer.id
  end
  teardown { BoxListener.on = false }

  def show(project = @shop)
    get :show, params: { id: project.identifier }
    assert_response :success
  end

  def cells(table) = css_select("#{table} tbody tr").map { |row| row.css('th, td').map { |cell| cell.text.squish } }

  def headers(table) = css_select("#{table} thead th").map { |cell| cell.text.squish }

  def test_shows_sprints_and_releases_with_their_figures
    sprint = version('Sprint 1', '2026-12-18')
    release = version('R1 Launch')
    in_version(sprint)
    in_version(sprint, status: 'Closed')
    in_version(sprint, assigned_to: nil)

    show

    assert_select "#{BOX} h3", 'Sprints and releases'
    columns = ['Tickets', 'To do', 'In progress', 'Resolved (awaiting check)', 'Done', '% done', 'Open tickets held by']
    assert_equal ['Sprint', 'Due', *columns], headers('table.project-overview-sprints')
    assert_equal ['Release', *columns], headers('table.project-overview-release-list')
    assert_equal [['Sprint 1 Current', '12/18/2026', '3', '2', '0', '0', '1', '33%', "#{@asha.name} 1 Unassigned 1"]],
                 cells('table.project-overview-sprints')
    assert_equal [['R1 Launch', '0', '0', '0', '0', '0', '', '']], cells('table.project-overview-release-list')
    [sprint, release].each { |one| assert_select "#{BOX} a[href=?]", "/versions/#{one.id}", one.name }
    assert_select 'tr.project-overview-current', 1
    assert_select '.translation_missing', 0
  end

  def test_marks_an_overdue_sprint
    in_version(version('Sprint 1', '2026-12-11'))

    show

    assert_select "#{BOX} tr .project-overview-urgent", 'Overdue'
  end

  def test_an_empty_group_is_left_out
    version('R1 Launch')

    show

    assert_select 'table.project-overview-sprints', 0
    assert_select 'table.project-overview-release-list', 1
  end

  def test_says_when_there_are_no_versions_and_links_to_the_unversioned_tickets
    in_version(nil)
    in_version(nil, project: @till)

    show

    assert_select BOX, /No sprints or releases yet/
    assert_select "#{BOX} table", 0
    link = css_select("#{BOX} a.project-overview-unversioned").sole
    assert_equal '2 open tickets in no version', link.text.squish
    assert_equal "/projects/#{@shop.identifier}/issues", URI.parse(link['href']).path
    params = Rack::Utils.parse_nested_query(URI.parse(link['href']).query)
    assert_equal({ 'set_filter' => '1', 'status_id' => 'o', 'fixed_version_id' => '!*', 'subproject_id' => '*' }, params)
    User.current = User.find(@viewer.id)
    query = IssueQuery.new(name: '_', project: @shop)
    query.build_from_params(ActionController::Parameters.new(params))
    assert_equal 2, query.issue_count
  end

  def test_one_unversioned_ticket_is_singular
    in_version(nil)

    show

    assert_select "#{BOX} a.project-overview-unversioned", '1 open ticket in no version'
  end

  def test_names_are_escaped
    @asha.update!(firstname: '<i>x</i>')
    in_version(version('<b>Sprint</b>', '2026-12-18'))

    show

    assert_select "#{BOX} b", 0
    assert_select "#{BOX} i", 0
    assert_select "#{BOX} a", '<b>Sprint</b>'
    assert_includes response.body, '&lt;i&gt;x&lt;/i&gt;'
  end

  def test_off_unless_the_project_is_chosen
    Setting.plugin_project_overview = { 'time_zone' => 'Tokyo' } # as saved by 0.1.0
    show
    assert_select BOX, 0

    configure(release_project_ids: [''])
    show
    assert_select BOX, 0
  end

  def test_only_the_chosen_project_itself
    show(@till)
    assert_select BOX, 0

    show(@project)
    assert_select BOX, 0
  end

  def test_a_closed_project_shows_no_box
    @shop.reload.close

    show

    assert_select BOX, 0
  end

  def test_not_shown_without_the_right_to_view_tickets
    Role.find(1).remove_permission!(:view_issues)

    show

    assert_select BOX, 0
  end

  def test_sits_above_other_plugins_boxes_and_issue_tracking
    BoxListener.on = true
    @shop.update!(description: 'A made-up shop')

    show

    positions = ['A made-up shop', 'project-overview-releases', 'another-plugin', 'issues box']
                .map { |marker| response.body.index(marker) }
    assert_not_includes positions, nil
    assert_equal positions.sort, positions
  end
end
