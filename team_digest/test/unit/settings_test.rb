# frozen_string_literal: true

require File.expand_path('../../../../test/test_helper', __dir__)
require File.expand_path('../team_digest_test_data', __dir__)

class TeamDigestSettingsTest < ActiveSupport::TestCase
  include TeamDigestTestData

  setup { setup_digest_data }
  teardown { User.current = nil }

  def settings(**overrides)
    with_digest_settings(**overrides) do
      config = TeamDigest::Settings.new
      yield config
    end
  end

  def test_the_new_choices_are_empty_or_off_by_default
    settings do |config|
      assert_equal [], config.awaiting_status_ids
      assert_equal [], config.rejected_status_ids
      assert_equal IssueStatus.where(is_closed: true).ids.sort, config.completed_status_ids.sort
      assert_not config.show_reopened?
      assert_not config.personal_copies?
      assert_nil config.resolver_field
    end
  end

  def test_switches_are_on_only_for_one
    settings(show_reopened: '1', personal_copies: '1') do |config|
      assert config.show_reopened?
      assert config.personal_copies?
    end
    settings(show_reopened: '0', personal_copies: '') do |config|
      assert_not config.show_reopened?
      assert_not config.personal_copies?
    end
  end

  def test_the_three_status_lists_are_disjoint_with_rejected_first
    closed = status('Closed').id
    rejected = status('Rejected').id
    resolved = status('Resolved').id

    settings(awaiting_status_ids: ['', resolved.to_s, rejected.to_s], rejected_status_ids: [rejected.to_s, '999999']) do |config|
      assert_equal [rejected], config.rejected_status_ids
      assert_equal [resolved], config.awaiting_status_ids
      assert_equal [closed], config.completed_status_ids
    end
  end

  def test_a_chosen_completed_list_emptied_by_the_others_stays_empty
    closed = status('Closed').id.to_s

    settings(status_ids: [closed], rejected_status_ids: [closed]) do |config|
      assert_equal [], config.completed_status_ids
    end
  end

  def test_the_resolver_field_is_a_single_user_field
    field = IssueCustomField.generate!(field_format: 'user')

    settings(resolver_field_id: field.id.to_s) { |config| assert_equal field, config.resolver_field }
  end
end
