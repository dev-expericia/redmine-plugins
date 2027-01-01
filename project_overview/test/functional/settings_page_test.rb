# frozen_string_literal: true

require File.expand_path('../../../../test/test_helper', __dir__)
require File.expand_path('../project_overview_test_data', __dir__)

class ProjectOverviewSettingsPageTest < Redmine::ControllerTest
  tests SettingsController
  include ProjectOverviewTestData

  setup do
    setup_overview_data
    Setting.plugin_project_overview = {}
    User.current = nil
    @request.session[:user_id] = User.find_by!(login: 'admin').id
  end
  teardown { User.current = nil }

  def show = get(:plugin, params: { id: 'project_overview' })
  def option(key, value) = "select[name^='settings[#{key}]'] option[selected][value='#{value}']"

  def test_a_new_install_shows_the_defaults
    show

    assert_response :success
    assert_select option('time_zone', 'UTC')
    assert_select option('resolved_status_ids', status('Resolved').id)
    assert_select option('uncounted_status_ids', status('Rejected').id)
    assert_select "select[name='settings[uncounted_status_ids][]'] option[value='#{status('New').id}']", 0
    assert_select "select[name='settings[resolver_field_id]'] option[selected]", 0
    assert_select "select[name='settings[support_project_ids][]'] option[selected]", 0
    assert_select "select[name='settings[release_project_ids][]'] option[selected]", 0
    assert_select "select[name='settings[in_progress_status_ids][]'] option[value='#{status('Closed').id}']", 0
    assert_select '.translation_missing', 0
  end

  def test_the_release_view_settings_are_saved_and_shown_again
    post :plugin, params: { id: 'project_overview', settings: {
      release_project_ids: ['', @project.id.to_s], in_progress_status_ids: ['', status('Feedback').id.to_s]
    } }

    settings = ProjectOverview::Settings.new
    assert_equal [@project.id], settings.release_project_ids
    assert_equal [status('Feedback').id], settings.in_progress_status_ids

    show
    assert_select option('release_project_ids', @project.id)
    assert_select option('in_progress_status_ids', status('Feedback').id)
  end

  def test_every_list_can_be_emptied
    show

    %w[resolved_status_ids in_progress_status_ids uncounted_status_ids support_project_ids support_page_project_ids
       release_project_ids].each do |key|
      assert_select "input[type=hidden][name='settings[#{key}][]'][value='']"
    end
  end

  def test_what_is_saved_is_shown_again_and_used
    field = resolver_field
    post :plugin, params: { id: 'project_overview', settings: {
      time_zone: 'Tokyo', resolved_status_ids: [''], uncounted_status_ids: [''], resolver_field_id: field.id.to_s,
      support_project_ids: ['', @project.id.to_s], support_page_project_ids: ['']
    } }

    settings = ProjectOverview::Settings.new
    assert_equal ['Tokyo', [], field], [settings.time_zone.name, settings.resolved_status_ids, settings.resolver_field]
    assert_equal [@project.id], settings.support_project_ids

    show
    assert_select option('time_zone', 'Tokyo')
    assert_select option('resolver_field_id', field.id)
    assert_select option('support_project_ids', @project.id)
    assert_select "select[name='settings[resolved_status_ids][]'] option[selected]", 0
  end

  def test_a_chosen_project_that_was_archived_stays_chosen
    configure(support_project_ids: [@project.id.to_s])
    @project.update_columns(status: Project::STATUS_ARCHIVED)

    show

    assert_select option('support_project_ids', @project.id)
  end

  def test_only_an_administrator_may_see_or_save_the_settings
    @request.session[:user_id] = @asha.id

    show
    assert_response :forbidden

    post :plugin, params: { id: 'project_overview', settings: { time_zone: 'Tokyo' } }
    assert_response :forbidden
    assert_equal 'UTC', ProjectOverview::Settings.new.time_zone.name
  end
end
