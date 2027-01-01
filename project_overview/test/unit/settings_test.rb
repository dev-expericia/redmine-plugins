# frozen_string_literal: true

require File.expand_path('../../../../test/test_helper', __dir__)
require File.expand_path('../project_overview_test_data', __dir__)

class ProjectOverviewSettingsTest < ActiveSupport::TestCase
  include ProjectOverviewTestData

  setup { Setting.plugin_project_overview = {} }

  def settings = ProjectOverview::Settings.new

  def test_defaults_when_never_saved
    assert_equal 'UTC', settings.time_zone.name
    assert_equal [status('Resolved').id], settings.resolved_status_ids
    assert_equal [status('Closed').id], settings.closed_status_ids
    assert_equal [status('Rejected').id], settings.uncounted_status_ids
    assert_nil settings.resolver_field
    assert_equal [], settings.support_project_ids
    assert_equal [], settings.support_page_project_ids
    assert_equal [], settings.release_project_ids
    assert_equal [], settings.in_progress_status_ids
  end

  def test_in_progress_is_the_status_of_that_name_if_there_is_one
    added = IssueStatus.generate!(name: 'In Progress')

    assert_equal [added.id], settings.in_progress_status_ids
  end

  def test_settings_saved_by_0_1_0_have_the_new_defaults
    added = IssueStatus.generate!(name: 'In Progress')
    Setting.plugin_project_overview = { 'time_zone' => 'Tokyo', 'resolved_status_ids' => [''],
                                        'uncounted_status_ids' => [''], 'resolver_field_id' => '',
                                        'support_project_ids' => [''], 'support_page_project_ids' => [''] }

    assert_equal [added.id], settings.in_progress_status_ids
    assert_equal [], settings.release_project_ids
  end

  def test_a_saved_empty_choice_means_none
    IssueStatus.generate!(name: 'In Progress')
    configure(in_progress_status_ids: [''], release_project_ids: [''])

    assert_equal [], settings.in_progress_status_ids
    assert_equal [], settings.release_project_ids
  end

  def test_defaults_without_statuses_of_those_names
    status('Resolved').update_columns(name: 'Done')
    status('Rejected').update_columns(name: 'Declined')

    assert_equal [], settings.resolved_status_ids
    assert_equal IssueStatus.where(is_closed: true).ids.sort, settings.closed_status_ids.sort
  end

  def test_an_unknown_time_zone_means_utc
    configure(time_zone: 'Nowhere')

    assert_equal 'UTC', settings.time_zone.name
  end

  def test_only_a_single_value_user_field_can_be_the_resolver
    text = IssueCustomField.generate!(field_format: 'string')
    many = IssueCustomField.generate!(field_format: 'user', multiple: true)
    [text.id, many.id, 0].each do |id|
      configure(resolver_field_id: id.to_s)
      assert_nil settings.resolver_field
    end
  end

  def test_deleted_projects_drop_out
    configure(support_project_ids: ['', '999999'], support_page_project_ids: ['999999'],
              release_project_ids: ['999999'])

    assert_equal [], settings.support_project_ids
    assert_equal [], settings.release_project_ids
  end
end
