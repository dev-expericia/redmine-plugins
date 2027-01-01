# frozen_string_literal: true

require File.expand_path('../../../../test/test_helper', __dir__)
require File.expand_path('../team_digest_test_data', __dir__)

class TeamDigestSettingsPageTest < Redmine::ControllerTest
  tests SettingsController
  include TeamDigestTestData

  setup do
    setup_digest_data
    admin = User.generate!
    admin.update!(admin: true)
    @request.session[:user_id] = admin.id
  end
  teardown { User.current = nil }

  def select_for(key) = "select[multiple][name='settings[#{key}][]']"

  def test_a_new_install_shows_the_defaults
    with_settings plugin_team_digest: {} do
      get :plugin, params: { id: 'team_digest' }

      assert_response :success
      assert_select "#{select_for('project_ids')} option[value=?]", @project.id.to_s
      assert_select "#{select_for('user_ids')} option[value=?]", @reader.id.to_s
      assert_select "#{select_for('status_ids')} option[value=?]", status('Closed').id.to_s
      assert_select 'select option[selected]', text: /UTC/
      assert_select "input[name='settings[per_person_cap]'][value='20']"
      %w[project_ids user_ids status_ids].each { |key| assert_select "#{select_for(key)} option[selected]", 0 }
      assert_select '.translation_missing', 0
    end
  end

  def test_what_is_saved_is_shown_again_and_used
    with_settings plugin_team_digest: {} do
      post :plugin, params: { id: 'team_digest', settings: {
        project_ids: ['', @project.id.to_s], user_ids: ['', @reader.id.to_s],
        status_ids: ['', status('Resolved').id.to_s], time_zone: 'Tokyo', per_person_cap: '5'
      } }

      settings = TeamDigest::Settings.new
      assert_equal [@project.id, @child.id].sort, settings.project_ids.sort
      assert_equal [@reader], settings.recipients
      assert_equal [status('Resolved').id], settings.completed_status_ids
      assert_equal 'Tokyo', settings.time_zone.name
      assert_equal 5, settings.cap

      get :plugin, params: { id: 'team_digest' }
      assert_select "#{select_for('project_ids')} option[selected][value=?]", @project.id.to_s
      assert_select "#{select_for('user_ids')} option[selected][value=?]", @reader.id.to_s
      assert_select "#{select_for('status_ids')} option[selected][value=?]", status('Resolved').id.to_s
      assert_select "select[name='settings[time_zone]'] option[selected][value='Tokyo']"
    end
  end

  def test_saving_the_settings_keeps_when_each_recipient_was_last_sent_to
    TeamDigest::LastRun.record(@reader, local(NOW))

    with_digest_settings do
      post :plugin, params: { id: 'team_digest', settings: { per_person_cap: '5' } }
    end

    assert_equal local(NOW), TeamDigest::LastRun.read(User.find(@reader.id))
  end

  def test_the_lists_can_be_emptied_again
    with_digest_settings do
      %w[project_ids user_ids status_ids].each do |key|
        get :plugin, params: { id: 'team_digest' }
        assert_select "input[type=hidden][name='settings[#{key}][]'][value='']"
      end
    end
  end

  def test_locked_users_are_not_offered
    @ben.update!(status: User::STATUS_LOCKED)

    get :plugin, params: { id: 'team_digest' }

    assert_select "#{select_for('user_ids')} option[value=?]", @ben.id.to_s, 0
  end

  def test_only_an_administrator_may_see_or_save_the_settings
    @request.session[:user_id] = @reader.id

    with_settings plugin_team_digest: {} do
      get :plugin, params: { id: 'team_digest' }
      assert_response :forbidden

      post :plugin, params: { id: 'team_digest', settings: { per_person_cap: '1' } }
      assert_response :forbidden
      assert_equal 20, TeamDigest::Settings.new.cap
    end
  end
end
