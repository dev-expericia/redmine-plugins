# frozen_string_literal: true

module TeamDigest
  # The digest in Redmine's mailer layout, through Redmine's own mail settings and in the recipient's language.
  class DigestMailer < ::Mailer
    # Redmine's mailer takes the recipient user first. options[:test] marks a TEST_TO run,
    # options[:personal] a copy with only the recipient's tickets.
    def digest(user, report, options = {})
      @report = report
      @personal = options[:personal]
      key = report.awaiting_chosen? ? :mail_subject_team_digest_awaiting : :mail_subject_team_digest
      subject = l(key, date: format_date(report.window.date), completed: report.completed_count,
                       awaiting: report.awaiting_count, open: report.open_count)
      subject = "#{l(:mail_subject_team_digest_test)} #{subject}" if options[:test]
      mail(to: user.mail, subject: subject)
    end
  end
end
