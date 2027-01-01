# frozen_string_literal: true

require File.expand_path('../../../../test/test_helper', __dir__)

class TeamDigestReportWindowTest < ActiveSupport::TestCase
  def window(now, zone: 'Tokyo', since: nil)
    TeamDigest::ReportWindow.for(now: Time.iso8601(now), zone: ActiveSupport::TimeZone[zone], since: since)
  end

  def test_it_runs_from_local_midnight_to_now
    result = window('2027-03-10T09:00:00Z')

    assert_equal Time.iso8601('2027-03-09T15:00:00Z'), result.since
    assert_equal Time.iso8601('2027-03-10T09:00:00Z'), result.until
    assert_equal Date.new(2027, 3, 10), result.date
  end

  def test_the_local_day_can_be_ahead_of_or_behind_the_utc_day
    assert_equal Date.new(2027, 3, 11), window('2027-03-10T16:00:00Z').date
    assert_equal Date.new(2027, 3, 9), window('2027-03-10T03:00:00Z', zone: 'Eastern Time (US & Canada)').date
  end

  def test_since_takes_a_local_date_or_a_local_date_and_time
    assert_equal Time.iso8601('2027-03-07T15:00:00Z'), window('2027-03-10T09:00:00Z', since: '2027-03-08').since
    assert_equal Time.iso8601('2027-03-08T08:30:00Z'), window('2027-03-10T09:00:00Z', since: '2027-03-08 17:30').since
  end

  def test_since_must_be_a_real_date_in_that_form
    ['yesterday', '2027-02-30', '2027-03-08 25:00', '08.03.2027', "2027-03-08\nx"].each do |text|
      error = assert_raises(ArgumentError, text) { window('2027-03-10T09:00:00Z', since: text) }
      assert_match(/SINCE/, error.message)
    end
  end

  def test_since_only_widens_the_window
    error = assert_raises(ArgumentError) { window('2027-03-10T09:00:00Z', since: '2027-03-10 12:00') }
    assert_match(/SINCE/, error.message)
    assert_raises(ArgumentError) { window('2027-03-10T09:00:00Z', since: '2027-03-12') }
  end
end
