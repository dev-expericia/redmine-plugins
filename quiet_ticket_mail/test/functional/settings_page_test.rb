# frozen_string_literal: true

require File.expand_path('../../../../test/test_helper', __dir__)
require File.expand_path('../quiet_ticket_mail_test_data', __dir__)

class QuietTicketMailSettingsPageTest < Redmine::ControllerTest
  tests SettingsController
  include QuietTicketMailTestData

  BOX = 'input[type=checkbox][name="settings[enabled]"][value="1"]'

  setup do
    setup_quiet_data
    admin = User.generate!
    admin.update!(admin: true)
    @request.session[:user_id] = admin.id
  end
  teardown { User.current = nil }

  def test_the_switch_is_on_until_it_is_saved_unticked
    with_settings plugin_quiet_ticket_mail: {} do
      assert QuietTicketMail.enabled?
      get :plugin, params: { id: 'quiet_ticket_mail' }
      assert_response :success
      assert_select "#{BOX}[checked]"

      # What the browser sends for an unticked box: only the hidden field.
      assert_select 'input[type=hidden][name="settings[enabled]"][value="0"]'
      post :plugin, params: { id: 'quiet_ticket_mail', settings: { enabled: '0' } }
      assert_not QuietTicketMail.enabled?
      get :plugin, params: { id: 'quiet_ticket_mail' }
      assert_select "#{BOX}:not([checked])"

      post :plugin, params: { id: 'quiet_ticket_mail', settings: { enabled: '1' } }
      assert QuietTicketMail.enabled?
      get :plugin, params: { id: 'quiet_ticket_mail' }
      assert_select "#{BOX}[checked]"
    end
  end

  def test_the_page_text_comes_from_the_locale_file
    get :plugin, params: { id: 'quiet_ticket_mail' }

    assert_select 'label', text: I18n.t(:label_quiet_ticket_mail_enabled, locale: :en)
    assert_select 'em.info', text: I18n.t(:text_quiet_ticket_mail_enabled_info, locale: :en)
    assert_select '.translation_missing', 0
  end

  def test_only_an_administrator_may_see_or_save_the_setting
    @request.session[:user_id] = @holder.id

    with_settings plugin_quiet_ticket_mail: {} do
      get :plugin, params: { id: 'quiet_ticket_mail' }
      assert_response :forbidden

      post :plugin, params: { id: 'quiet_ticket_mail', settings: { enabled: '0' } }
      assert_response :forbidden
      assert QuietTicketMail.enabled?
    end
  end
end
