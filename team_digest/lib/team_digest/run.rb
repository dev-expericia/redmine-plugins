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
      @starts = []
      recipients.each { |user| send_to(user, settings) }
      send_copies(settings, recipients) if settings.personal_copies? && !@test_to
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

    # One mail of their own tickets to each involved person who did not just get the full one.
    def send_copies(settings, recipients)
      # Read from before the chosen recipients' runs were recorded: a first copy starts where the team's mail did.
      team_start = @starts.min
      people = User.active.where(type: 'User', id: involved_ids(settings) - recipients.map(&:id))
      people.where.not(mail_notification: 'none').order(:id).each do |user|
        # Nobody chose them, so a missing address is not a failure of the run.
        next if user.mail.blank?

        send_to(user, settings, personal: true, first_start: team_start)
      end
    end

    # Who moved, is assigned or is credited with a ticket whose status changed lately. What each of them may see of
    # it is for their report to decide.
    def involved_ids(settings)
      asked = ReportWindow.parse_since(@since, now: @now, zone: settings.time_zone)
      from = [@now - ReportWindow::MAX_DAYS.days, asked].compact.min
      changes = Journal.joins(:details)
                       .where(journal_details: { property: 'attr', prop_key: 'status_id' })
                       .where(journals: { journalized_type: 'Issue', created_on: from.. })
                       .where(journalized_id: Issue.where(project_id: settings.project_ids).select(:id))
      issues = Issue.where(id: changes.select(:journalized_id))
      (changes.distinct.pluck(:user_id) + issues.distinct.pluck(:assigned_to_id) + resolver_ids(settings, issues))
        .compact.uniq
    end

    def resolver_ids(settings, issues)
      return [] unless settings.resolver_field

      CustomValue.where(custom_field_id: settings.resolver_field.id, customized_type: 'Issue',
                        customized_id: issues.select(:id))
                 .pluck(:value).compact_blank.map(&:to_i)
    end

    # +first_start+ is where the period of someone without a previous run begins; local midnight without it.
    def send_to(user, settings, personal: false, first_start: nil)
      done = -> { LastRun.record(user, @now) } unless @trial
      @delivery.deliver(user, done: done) do
        previous = LastRun.read(user)
        window = ReportWindow.for(now: @now, zone: settings.time_zone, since: @since, previous: previous || first_start)
        @starts << window.since unless personal
        # On a first run, note where it starts before sending, so that a failure does not lose the period.
        LastRun.record(user, window.since) unless previous || @trial
        report = Report.new(window: window, viewer: user, settings: settings, personal: personal)
        # A copy with only open tickets is not worth a mail.
        unless personal ? report.nothing_listed? : report.empty?
          next DigestMailer.digest(user, report, test: @test_to.present?, personal: personal)
        end

        @out.puts("nothing to report for user #{user.id}")
      end
    end
  end
end
