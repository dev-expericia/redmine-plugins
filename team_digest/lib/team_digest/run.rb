# frozen_string_literal: true

module TeamDigest
  # One digest run: who gets it, what stops it, and how far each recipient has been told.
  class Run
    # Why nothing at all was sent, or nil.
    attr_reader :problem

    # +test_to+ is the address of an active user: only that user gets a mail, their own digest.
    def initialize(now:, since: nil, test_to: nil, dry_run: false, out: $stdout)
      @now = now
      # A trial must not move anybody's period.
      @trial = dry_run || test_to.present?
      @since = since
      @test_to = test_to
      @out = out
      @delivery = Delivery.new(dry_run: dry_run, out: out)
    end

    def call
      settings = Settings.new
      recipients = @test_to ? [User.active.find_by_mail(@test_to)].compact : settings.recipients
      @problem = problem_with(settings, recipients)
      return if @problem

      # A bad SINCE stops the run here, not once per recipient.
      ReportWindow.parse_since(@since, now: @now, zone: settings.time_zone)
      recipients.each { |user| send_to(user, settings) }
    end

    # Ids of the users who got a mail (or would have), and of those whose mail failed.
    def sent = @delivery.sent
    def failed = @delivery.failed

    private

    def problem_with(settings, recipients)
      if settings.project_ids.empty?
        'no project is chosen in the plugin settings'
      elsif recipients.empty?
        @test_to ? 'TEST_TO is not the address of an active user' : 'no active recipient is chosen in the plugin settings'
      elsif settings.time_zone.nil?
        'the time zone in the plugin settings is unknown'
      end
    end

    def send_to(user, settings)
      done = -> { LastRun.record(user, @now) } unless @trial
      @delivery.deliver(user, done: done) do
        previous = LastRun.read(user)
        window = ReportWindow.for(now: @now, zone: settings.time_zone, since: @since, previous: previous)
        # On a first run, note where it starts before sending, so that a failure does not lose the period.
        LastRun.record(user, window.since) unless previous || @trial
        report = Report.new(window: window, viewer: user, settings: settings)
        next DigestMailer.digest(user, report, test: @test_to.present?) unless report.empty?

        @out.puts("nothing to report for user #{user.id}")
      end
    end
  end
end
