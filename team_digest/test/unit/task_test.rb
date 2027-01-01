# frozen_string_literal: true

require File.expand_path('../../../../test/test_helper', __dir__)
require File.expand_path('../team_digest_test_data', __dir__)
require 'rake'

class TeamDigestTaskTest < ActiveSupport::TestCase
  include TeamDigestTestData

  setup do
    setup_digest_data
    ticket('Still open', assigned_to: @asha)
    move(ticket('Done yesterday'), 'Closed', by: @ben, on: '2027-03-09 10:00')
    @rake_was = Rake.application
    Rake.application = Rake::Application.new
    Rake::Task.define_task(:environment)
    load File.expand_path('../../lib/tasks/team_digest.rake', __dir__)
  end

  teardown do
    Rake.application = @rake_was
    User.current = nil
  end

  # Runs the task the way cron does; returns [exit status, stdout, stderr].
  def task(env = {}, **settings)
    was = env.keys.to_h { |key| [key, ENV[key]] }
    env.each { |key, value| ENV[key] = value }
    status = 0
    out, err = capture_io do
      with_digest_settings(**settings) do
        Rake::Task['team_digest:send'].tap(&:reenable).invoke
      rescue SystemExit => e
        status = e.status
      end
    end
    [status, out, err]
  ensure
    was&.each { |key, value| ENV[key] = value }
  end

  def test_it_sends_and_exits_with_success
    status, out, = task

    assert_equal 0, status
    assert_equal 1, deliveries.size
    assert_includes out, '1 sent'
    assert_not_includes out, @reader.mail
  end

  def test_dry_run_and_since_are_read_from_the_environment
    status, out, = task({ 'DRY_RUN' => '1', 'SINCE' => '2027-03-09' })

    assert_equal 0, status
    assert_empty deliveries
    assert_includes out, 'Done yesterday'
    assert_includes out, 'dry run'
  end

  def test_dry_run_0_still_counts_as_a_dry_run
    task({ 'DRY_RUN' => '0' })

    assert_empty deliveries
  end

  def test_test_to_is_read_from_the_environment
    task({ 'TEST_TO' => @asha.mail })

    assert_equal [[@asha.mail]], deliveries.map(&:to)
  end

  def test_a_failed_delivery_exits_with_an_error_naming_only_the_user_id
    status = err = nil
    refusing(@reader.mail) { status, _, err = task }

    assert_equal 1, status
    assert_includes err, "user ids #{@reader.id}"
    assert_not_includes err, @reader.mail
  end

  def test_it_says_why_nothing_was_sent
    status, _, err = task(project_ids: [])

    assert_equal 1, status
    assert_match(/nothing sent: no project/i, err)
    assert_empty deliveries
  end

  def test_a_bad_since_is_reported_without_a_backtrace
    status, _, err = task({ 'SINCE' => 'last week' })

    assert_equal 1, status
    assert_match(/SINCE must/, err)
    assert_empty deliveries
  end
end
