# frozen_string_literal: true

namespace :team_digest do
  desc 'Send the team digest. DRY_RUN=1 prints instead of sending; TEST_TO=address sends only to that user; ' \
       'SINCE="YYYY-MM-DD HH:MM" starts the completed list earlier than the last run.'
  task send: :environment do
    dry_run = ENV['DRY_RUN'].present?
    run = TeamDigest::Run.new(now: Time.current, since: ENV['SINCE'].presence, test_to: ENV['TEST_TO'].presence,
                              dry_run: dry_run, out: $stdout)
    begin
      run.call
    rescue TeamDigest::ReportWindow::BadSince => e
      abort "team_digest: nothing sent: #{e.message}"
    end
    abort "team_digest: nothing sent: #{run.problem}" if run.problem

    $stdout.puts(dry_run ? "team_digest: dry run, #{run.sent.size} would be sent" : "team_digest: #{run.sent.size} sent")
    abort "team_digest: mail failed for user ids #{run.failed.join(', ')} (see the log)" if run.failed.any?
  end
end
