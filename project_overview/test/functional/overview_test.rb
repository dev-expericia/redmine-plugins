# frozen_string_literal: true

require File.expand_path('../../../../test/test_helper', __dir__)
require File.expand_path('../project_overview_test_data', __dir__)

class ProjectOverviewPageTest < Redmine::ControllerTest
  include ProjectOverviewTestData

  tests ProjectsController

  # Stands in for another plugin that adds its own box.
  class BoxListener < Redmine::Hook::ViewListener
    class << self
      attr_accessor :on
    end

    def view_project_overview_above_issue_tracking(context)
      return '' unless self.class.on

      context[:hook_caller].content_tag(:div, "Box of #{context[:project].identifier}", class: 'box other-plugin')
    end
  end

  ZEROS = %w[0 0 0 0 0].freeze

  setup do
    setup_overview_data
    User.current = nil
    @request.session[:user_id] = @viewer.id
  end
  teardown { BoxListener.on = false }

  def test_team_tables_render_with_headings_columns_and_a_row_per_member
    at('2026-10-05 12:00') { ticket(author: @ben) }
    move(ticket(author: @asha), 'Resolved', @asha)

    show

    assert_select 'div.project-overview-team h3' do |headings|
      assert_equal ['Team: this month (from 12/01/2026)', 'Team: overall'], headings.map { |h| h.text.strip }
    end
    assert_select 'div.project-overview-month thead th' do |headers|
      assert_equal ['User', 'Open now', 'Resolved', 'Closed', 'Verified', 'Raised'], headers.map { |th| th.text.strip }
    end
    assert_equal [[@asha.name, '0', '1', '0', '0', '1'], [@quinn.name, '0', '0', '0', '0', '0'],
                  [@ben.name, *ZEROS], [@cara.name, *ZEROS], [@viewer.name, *ZEROS]].sort,
                 table_rows('div.project-overview-month').sort
    assert_equal [@asha.name, '0', '1', '0', '0', '1'], table_rows('div.project-overview-overall').first
    assert_select 'link[href*=?]', 'plugin_assets/project_overview/project_overview'
    assert_select '.translation_missing', 0
  end

  def test_last_month_is_chosen_by_the_link
    at('2026-11-01 00:00') { move(ticket, 'Resolved', @asha) }
    at('2026-10-31 23:59') { move(ticket, 'Resolved', @ben) }
    move(ticket, 'Resolved', @cara)

    show(team: 'last')

    assert_select 'div.project-overview-month h3', 'Team: last month (11/01/2026 – 11/30/2026)'
    resolved = table_rows('div.project-overview-month').to_h { |row| [row[0], row[2]] }
    assert_equal %w[1 0 0], resolved.values_at(@asha.name, @ben.name, @cara.name)
    assert_equal %w[1 1 1], table_rows('div.project-overview-overall').first(3).map { |row| row[2] }
    assert_select 'div.project-overview-month nav a[aria-current]', 'Last month'
  end

  def test_month_links_keep_the_other_parameters
    show(box: 'board', team: 'last')

    links = css_select('div.project-overview-month nav a').to_h { |a| [a.text.strip, a['href']] }
    assert_equal({ 'box' => 'board' }, query_of(links['This month']))
    assert_equal({ 'box' => 'board', 'team' => 'last' }, query_of(links['Last month']))
    links.each_value { |href| assert_equal project_path(@project), URI.parse(href).path }
    assert_select 'div.project-overview-overall nav', 0
  end

  def test_an_unreadable_team_value_means_this_month
    ['nonsense', '', ['last'], { 'a' => 'last' }].each do |bad|
      show(team: bad)

      assert_select 'div.project-overview-month nav a[aria-current]', 'This month'
    end
  end

  def test_the_total_row_sums_every_column
    support = support_project
    ticket(author: @asha, assigned_to: @asha)
    ticket(author: @ben, assigned_to: @asha)
    ticket(assigned_to: @ben, project: support)
    move(ticket(author: @asha), 'Closed', @asha)

    show

    assert_select 'div.project-overview-overall thead th', 'Support (new)'
    # Open now, Support (new), Resolved, Closed, Verified, Raised
    assert_equal [%w[Total 2 1 1 1 1 3]], footer_row('div.project-overview-overall')
    assert_select 'div.project-overview-overall td.support_new', text: '1', count: 1
  end

  def test_the_viewers_own_row_is_marked
    show

    assert_select 'tr.project-overview-me', count: 2, text: /#{@viewer.name}/
  end

  def test_an_empty_team_says_so
    empty = new_project
    @request.session[:user_id] = User.find_by!(login: 'admin').id

    get :show, params: { id: empty.id }

    assert_select 'div.project-overview-team p.nodata', count: 2, text: 'No members yet.'
    assert_select 'div.project-overview-team table', 0
  end

  def test_linked_counts_match_the_issue_list
    # Either side of the month boundaries, read by a viewer in another time zone.
    @viewer.pref.update!(time_zone: 'Hawaii')
    ['2026-10-31 23:59', '2026-11-01 00:00', '2026-11-30 23:59', '2026-12-01 00:00'].each do |time|
      at(time) { ticket(author: @asha) }
    end
    ticket(assigned_to: @asha)
    move(ticket(assigned_to: @asha), 'Assigned', @asha)
    move(ticket(assigned_to: @asha), 'Closed', @quinn)

    show

    assert_listed_count 'div.project-overview-month', 'open_now', 2
    assert_listed_count 'div.project-overview-month', 'raised', 1
    assert_listed_count 'div.project-overview-overall', 'raised', 4
    assert_select 'td.resolved a, td.closed a, td.verified a', 0

    show(team: 'last')

    assert_listed_count 'div.project-overview-month', 'raised', 2
    assert_listed_count 'div.project-overview-month', 'open_now', 2
  end

  def test_no_team_tables_without_view_issues
    Role.find(1).remove_permission!(:view_issues)

    show

    assert_select 'div.project-overview-team', 0
    assert_select 'div.issues.box', 0
    assert_select 'div.members.box'
  end

  def test_a_hidden_project_is_not_shown
    @project.update!(is_public: false)
    @request.session[:user_id] = User.generate!.id

    get :show, params: { id: @project.id }

    assert_response :forbidden
    assert_select 'div.project-overview-team', 0
  end

  def test_an_anonymous_visitor_does_not_see_members_of_a_hidden_subproject
    secret = person('Secret', project: new_project(parent: @project, is_public: false))
    @request.session[:user_id] = nil

    show

    assert_not_includes response.body, secret.name
  end

  def test_another_plugin_can_add_a_box_above_issue_tracking
    BoxListener.on = true
    @project.update!(description: 'A made-up project')

    show

    assert_select 'div.box.other-plugin', "Box of #{@project.identifier}"
    assert_order 'A made-up project', 'other-plugin', 'issues box'
  end

  def test_the_boxes_are_in_order
    @project.update!(description: 'A made-up project')
    new_project(parent: @project)
    News.create!(project: @project, title: 'Made-up news', description: 'Made up', author: @viewer)
    @project.enable_module!(:news)
    @project.enable_module!(:time_tracking)

    show

    assert_order 'A made-up project', 'issues box', 'project-overview-month', 'project-overview-overall',
                 'spent_time box', 'news box', 'members box', 'projects box'
  end

  def test_issue_tracking_has_a_column_per_status_of_the_installation
    status('Resolved').update!(name: 'Awaiting check')
    move(ticket(author: @asha), 'Awaiting check', @asha)
    2.times { ticket(author: @asha) }

    show

    statuses = IssueStatus.sorted.to_a
    assert_select 'div.issues.box thead th' do |headers|
      assert_equal ['', *statuses.map(&:name), 'Total'], headers.map { |th| th.text.strip }
    end
    assert_select 'div.issues.box tbody tr', text: /#{Tracker.find(1).name}/ do
      assert_select 'td', statuses.size + 2
      assert_select 'a[href=?]', tracker_path(status_id: status('Awaiting check').id), text: '1'
      assert_select 'a[href=?]', tracker_path(status_id: status('New').id), text: '2'
      assert_select 'a[href=?]', tracker_path(status_id: status('Closed').id), text: '0'
      assert_select 'td.total a[href=?]', tracker_path(status_id: '*'), text: '3'
    end
    assert_select 'div.issues.box a[href=?]', project_issues_report_path(@project)
  end

  def test_status_counts_match_the_issue_list_for_what_the_viewer_may_see
    sub = join(new_project(parent: @project, is_public: false), @asha)
    ticket(author: @asha)
    ticket(author: @asha, is_private: true)
    ticket(author: @asha, project: sub)
    Member.where(project_id: @project.id, user_id: @viewer.id).destroy_all
    join(@project, @viewer, role: Role.find(2)) # does not see other people's private tickets

    with_settings display_subprojects_issues: '1' do
      show

      link = css_select('div.issues.box tbody a').find { |a| a['href'] == tracker_path(status_id: status('New').id) }
      assert_equal '1', link.text.strip
      User.current = User.find(@viewer.id)
      query = IssueQuery.new(name: '_', project: @project)
      query.build_from_params(ActionController::Parameters.new(query_of(link['href'])))
      assert_equal 1, query.issue_count
    end
  end

  def test_query_count_does_not_grow_with_statuses_or_trackers
    ticket
    show
    few = count_queries { show }
    3.times do |n|
      tracker = Tracker.generate!(default_status: status('New'))
      @project.trackers << tracker
      extra = IssueStatus.generate!(name: "Extra #{n}")
      Issue.generate!(project: @project, tracker: tracker, author: @quinn, status: extra)
    end

    assert_equal few, count_queries { show }
    assert_select 'div.issues.box thead th', IssueStatus.count + 2
  end

  # Fails after a Redmine upgrade that changes the view: merge the change into the override.
  def test_the_override_is_redmines_view_with_only_the_known_changes
    added = [
      "<%# Override of Redmine 6.1.7 app/views/projects/show.html.erb, by the project_overview plugin. %>",
      "<%= render :partial => 'project_overview_releases' %>",
      "<%= call_hook(:view_project_overview_above_issue_tracking, :project => @project) %>",
      "<%= render :partial => 'project_overview_status_counts' %>",
      "<%= render :partial => 'project_overview_teams' %>",
      "<%= stylesheet_link_tag 'project_overview', :plugin => 'project_overview' %>"
    ]
    lines = ->(path) { File.readlines(path).map(&:strip).reject(&:empty?) }
    ours = lines.call(File.expand_path('../../app/views/projects/show.html.erb', __dir__))
    added.each { |line| assert_equal 1, ours.count(line), line }
    redmine = lines.call(Rails.root.join('app/views/projects/show.html.erb'))
    # Redmine's open and closed table, replaced by the status columns.
    first = redmine.index('<table class="list issue-report">')
    redmine.slice!(first..redmine.index('</table>'))

    assert_equal redmine.tally, (ours - added).tally
  end

  def test_query_count_does_not_grow_with_members_or_tickets
    move(ticket(assigned_to: @asha), 'Resolved', @asha) # so that the history is read both times
    show
    few = count_queries { show }
    5.times do
      extra = person('Extra')
      move(ticket(author: extra, assigned_to: extra), 'Resolved', extra)
    end

    assert_equal few, count_queries { show }
  end

  private

  def show(params = {})
    get :show, params: { id: @project.id }.merge(params)
    assert_response :success
  end

  def tracker_path(filters) = project_issues_path(@project, { set_filter: 1, tracker_id: 1 }.merge(filters))

  def query_of(href) = Rack::Utils.parse_nested_query(URI.parse(href).query)

  def assert_order(*markers)
    positions = markers.map { |marker| response.body.index(marker) }
    assert_not_includes positions, nil, markers.zip(positions).inspect
    assert_equal positions.sort, positions, markers.zip(positions).inspect
  end

  def footer_row(box)
    css_select("#{box} tfoot tr").map { |tr| tr.css('th, td').map { |cell| cell.text.strip } }
  end

  def table_rows(box)
    css_select("#{box} tbody tr").map { |tr| tr.css('td').map { |td| td.text.strip } }
  end

  # Follows the number's link the way the issue list would and counts the result.
  def assert_listed_count(box, column, expected)
    links = css_select("#{box} tbody tr")
              .select { |tr| tr.css('td').first.text.strip == @asha.name }
              .flat_map { |tr| tr.css("td.#{column} a").to_a }
    assert_equal 1, links.size, "#{box} #{column}"
    assert_equal expected.to_s, links.first.text.strip

    params = query_of(links.first['href'])
    User.current = User.find(@viewer.id)
    query = IssueQuery.new(name: '_', project: @project)
    query.build_from_params(ActionController::Parameters.new(params))
    assert query.valid?, query.errors.full_messages.join(', ')
    assert_equal expected, query.issue_count, "#{box} #{column}"
  ensure
    User.current = nil
  end
end
