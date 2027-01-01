# Team digest

A Redmine plugin that sends the people you choose one mail with two parts:

1. **Completed**: tickets that moved into a completed status today, grouped by who moved them.
2. **Open tickets**: per assignee, plus "Unassigned", oldest first with their age in days. Each list is capped and
   ends with "and N more".

A rake task sends it, so you decide when with cron.

Each recipient sees only what they may see in Redmine: private tickets, hidden projects, trackers their role may
not view and status changes recorded with a private comment are left out, also from the counts. Locked users get
nothing. The mail is in HTML and plain text (plain text only, if Redmine is set to that), with links built from
Redmine's host name and protocol settings.

## Requirements

Redmine 6.1.0 or later. **Tested on 6.1.7 only.** Redmine must already be able to send mail.

There are no database migrations and no extra gems.

## Install

1. Copy this folder into Redmine, so that you have `plugins/team_digest/init.rb`. Keep the folder name.
2. Restart Redmine.

Nothing is sent until you have configured it and run the task.

## Configure

Administration -> Plugins -> Team digest -> Configure.

| Setting | Meaning | Default |
|---|---|---|
| Projects | Which projects to report on. Each includes its subprojects. | none |
| Recipients | Users who get the mail. | none |
| Completed statuses | Moving a ticket into one of these counts as completing it. | every closed status |
| Time zone | Where "today" starts, and how ticket age is counted. | UTC |
| Open tickets per person | How many are listed before "and N more". | 20 |

With no project or no recipient, nothing is sent and the task says why. Only Redmine users can receive the digest.

## Try it first

From the Redmine directory, print the mails without sending any:

    bin/rails team_digest:send RAILS_ENV=production DRY_RUN=1

The printout holds addresses and ticket subjects, so do not leave it in a shared file.

Then send yourself your own digest:

    bin/rails team_digest:send RAILS_ENV=production TEST_TO=you@example.com

`TEST_TO` must be the address of an active user. Only that user gets a mail, showing what that user may see, with
`[TEST]` in the subject. They need not be a chosen recipient.

## Send it from cron

"Today" runs from midnight in the chosen time zone to the moment of the run, so schedule it near the end of the
working day. Cron uses the server's time zone, which may differ from the one in the settings. For 18:00 on weekdays,
in the crontab of the user that runs Redmine:

    0 18 * * 1-5  cd /path/to/redmine && bin/rails team_digest:send RAILS_ENV=production >> log/team_digest.log 2>&1

The task exits with an error, and names the user ids, if any mail could not be delivered; the others are still sent.
It also exits with an error when nothing could be sent because of the configuration. The log holds the error class,
not the address, the ticket text or your mail settings.

### A longer period

`SINCE` starts the completed list earlier, as `YYYY-MM-DD` or `"YYYY-MM-DD HH:MM"` in the chosen time zone. It
cannot be later than the start of today. For example, what was completed since Friday:

    bin/rails team_digest:send RAILS_ENV=production SINCE=2027-03-05

It changes the completed list only. Open tickets are always as they are now.

`DRY_RUN` set to anything, also `0`, means a dry run.

## Uninstall

1. Remove the cron line.
2. Delete `plugins/team_digest`.
3. Restart Redmine.

The only thing left behind is one row in the `settings` table (`plugin_team_digest`), if the configuration page was
ever saved. Redmine ignores it.

## Limits

- What is done after the run is not in that day's mail, and the next day's mail does not pick it up. Run late, or
  pass `SINCE`.
- A ticket counts as completed only through a status change. One created directly in a completed status is not
  listed, nor is one that has left the completed statuses again by the time of the run. A move from one completed
  status to another is not counted again.
- "Open" means a status that Redmine does not mark as closed. If you count such a status as completed, a ticket in
  it appears in both parts.
- Closed projects have no open tickets listed; archived projects are left out entirely.
- A recipient with nothing to see gets no mail.
- A chosen recipient gets the digest even if their own Redmine notification setting is "No events". It goes to their
  main address only.
- The mail's own text is in English.
- The completed list is not capped, and neither is the number of people. All open tickets of the chosen projects are
  read once per recipient, so very large installations should try a dry run first.

## Tests

From the root of the repository, `./test.sh`.

## License

GPL v2 or later, see the `LICENSE` file at the root of the repository. Copyright (C) Expericia.
