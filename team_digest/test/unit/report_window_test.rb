# frozen_string_literal: true

require File.expand_path('../../../../test/test_helper', __dir__)

class TeamDigestReportWindowTest < ActiveSupport::TestCase
  def window(now, zone: 'Tokyo', since: nil, previous: nil)
    TeamDigest::ReportWindow.for(now: Time.iso8601(now), zone: ActiveSupport::TimeZone[zone], since: since,
                                 previous: previous && Time.iso8601(previous))
  end

  def test_it_starts_where_the_previous_run_ended
    result = window('2027-03-10T09:00:00Z', previous: '2027-03-09T09:00:00Z')

    assert_equal Time.iso8601('2027-03-09T09:00:00Z'), result.since
    assert_equal 'Tokyo', result.since.time_zone.name
  end

  def test_it_looks_back_fourteen_days_at_most
    result = window('2027-03-20T09:00:00Z', previous: '2027-01-01T00:00:00Z')

    assert_equal Time.iso8601('2027-03-06T09:00:00Z'), result.since
  end

  def test_since_widens_a_previous_run_but_never_narrows_it
    recent = '2027-03-09T09:00:00Z'
    old = '2027-03-05T09:00:00Z'

    assert_equal Time.iso8601('2027-03-07T15:00:00Z'),
                 window('2027-03-10T09:00:00Z', previous: recent, since: '2027-03-08').since
    assert_equal Time.iso8601(old), window('2027-03-10T09:00:00Z', previous: old, since: '2027-03-08').since
  end

  def test_since_is_not_limited_to_fourteen_days
    assert_equal Time.iso8601('2026-12-31T15:00:00Z'), window('2027-03-10T09:00:00Z', since: '2027-01-01').since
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
