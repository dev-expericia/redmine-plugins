# Team digest

A Redmine plugin that sends the people you choose one mail about the tickets of the projects you choose:

1. **Completed**: tickets that moved into a completed status since your previous digest and are still in one, grouped
   by person.
2. **Open tickets**: per assignee, plus "Unassigned", oldest first with their age in days. Each list is capped and
   ends with "and N more".

Optional settings add [sections](#sections) for tickets awaiting a check, rejected or reopened, and
[personal copies](#personal-copies) for the people who worked on the tickets.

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

## Upgrade

Replace the `plugins/team_digest` folder and restart Redmine. There is no migration, and the settings and each
recipient's period are kept.

## Configure

Administration -> Plugins -> Team digest -> Configure.

| Setting | Meaning | Default |
|---|---|---|
| Projects | Which projects to report on. Each includes its subprojects. | none |
| Recipients | Users who get the mail. | none |
| Completed statuses | Moving a ticket into one of these counts as completing it. | every closed status |
| Awaiting-check statuses | Adds the "Resolved (awaiting check)" section and "Waiting to be checked". | none |
| Rejected statuses | Adds the "Rejected" section. | none |
| Show reopened tickets | Adds the "Reopened" section. | off |
| Resolver field | A ticket user field with a single value. When it holds a user, they are credited instead of whoever moved the ticket. | none |
| Personal copies | Also mail the people involved, each their own tickets only. | off |
| Time zone | The times in the mail, how ticket age is counted, and where the first digest starts. | UTC |
| Open tickets per person | How many are listed before "and N more". | 20 |

With no project or no recipient, nothing is sent and the task says why. Only Redmine users can receive the digest.

## Sections

A status chosen in more than one list counts once: rejected first, then awaiting check, then completed. So a status
you choose as awaiting check or rejected no longer counts as completed, even if Redmine marks it as closed.

| Section | Lists |
|---|---|
| Completed | Tickets that moved into a completed status in the period and are still in one. |
| Resolved (awaiting check) | The same, for the awaiting-check statuses. |
| Rejected | The same, for the rejected statuses. |
| Reopened | Tickets that moved in the period from a completed or awaiting-check status to another open status that is not rejected, and are still in such a status. |
| Waiting to be checked | Not tied to the period: how many tickets are in an awaiting-check status now, per assignee, most first and "Unassigned" last. The HTML part draws a bar beside each number. |
| Open tickets | As they are now. |

The ticket sections are grouped by who is credited: the user in the resolver field, otherwise whoever made the move
(for "Reopened", the move back). A locked user in the resolver field is still credited. A recipient who may not see
the field on a project sees the mover instead. The field is read as it is at the time of the run.

"Completed" is shown even when it is empty; the other sections only when they have something. With awaiting-check
statuses chosen, the subject also gives the number of tickets in "Resolved (awaiting check)".

## Personal copies

When this is on, a run mails the chosen recipients first, and then one copy each to the other people who are credited
with, or assigned, a listed ticket. It considers those who moved, are assigned to, or are named in the resolver field
of a ticket of the chosen projects whose status changed in the last 14 days (or since `SINCE`, if that is earlier).

- A copy is headed "Only your own tickets." Its ticket sections list the tickets that person is credited with or is
  currently assigned to, its open list the tickets assigned to them. It has no "Waiting to be checked".
- It follows that person's permissions, like any digest.
- It is sent only if a ticket section lists something. Open tickets alone do not cause a copy.
- A chosen recipient gets only the full digest. Locked users and users whose notification setting is "No events" get
  no copy.
- Someone without an email address is skipped. For a chosen recipient, a missing address is a failure.
- Groups are not expanded to their members, so a ticket assigned to a group reaches none of them through the
  assignment.
- Each person has their own period. The first one starts where this run's digest to the chosen recipients does (the
  earliest of them). If at least one of them had a digest before, work done since the team's previous digest is in it.
- Each person considered for a copy who has an email address gets a `team_digest_last_run` entry in their Redmine preferences, also when there
  was nothing to send them.

## Try it first

From the Redmine directory, print the mails without sending any:

    bin/rails team_digest:send RAILS_ENV=production DRY_RUN=1

The printout includes the personal copies, if they are on. It holds addresses and ticket subjects, so do not leave
it in a shared file.

Then send yourself your own digest:

    bin/rails team_digest:send RAILS_ENV=production TEST_TO=you@example.com

`TEST_TO` must be the address of an active user. Only that user gets a mail, showing what that user may see, with
`[TEST]` in the subject. They need not be a chosen recipient. It is always the full digest, and no personal copies
are sent.

## Send it from cron

Run it as often as you want the digest, at any hour. Cron uses the server's time zone, which may differ from the one
in the settings. For 18:00 on weekdays, in the crontab of the user that runs Redmine:

    0 18 * * 1-5  cd /path/to/redmine && bin/rails team_digest:send RAILS_ENV=production >> log/team_digest.log 2>&1

The task exits with an error, and names the user ids, if any mail could not be delivered; the others are still sent.
It also exits with an error when nothing could be sent because of the configuration. The log holds the error class,
not the address, the ticket text or your mail settings.

### Which period the digest covers

The ticket sections cover the time from your previous successful run to now. The mail says which period that is.

- Work done after one run is in the next digest, so a run on Monday includes the weekend. Something completed at the
  very moment a run starts is listed in the following digest, once.
- A chosen recipient's first digest starts at midnight of that day in the chosen time zone. If it cannot be delivered, the next one
  still starts there.
- It is kept per person. If one person's mail fails, their next digest includes the missed period; the others are
  not sent theirs again. A run with nothing to show a recipient counts as successful for them.
- A dry run and `TEST_TO` show what is due and leave the period where it is.
- It looks back 14 days at most. After a longer pause, what is older is not listed.

Where the next digest starts is stored in each recipient's Redmine preferences. Saving the settings page does not change
it. Open tickets and "Waiting to be checked" are always as they are now.

### A longer period

`SINCE` starts the period earlier, as `YYYY-MM-DD` or `"YYYY-MM-DD HH:MM"` in the chosen time zone. It
only widens: if the previous run is older than `SINCE`, the list starts at that run. It cannot be later than the
start of today, and it is not held to 14 days. For example, to list again what was completed since Friday:

    bin/rails team_digest:send RAILS_ENV=production SINCE=2027-03-05

A real run with `SINCE` counts as a run: the next digest starts where it ended. With personal copies on, it also
sends copies again to everyone involved in that longer period.

`DRY_RUN` set to anything, also `0`, means a dry run.

## Uninstall

1. Remove the cron line.
2. Delete `plugins/team_digest`.
3. Restart Redmine.

Two things are left behind, and Redmine ignores both: one row in the `settings` table (`plugin_team_digest`), if the
configuration page was ever saved, and a `team_digest_last_run` entry in the preferences of each chosen recipient and
each user with an email address who was considered for a personal copy.

## Limits

- A ticket is listed in a ticket section only through a status change. One created directly in a completed status is
  not listed, nor is one that has left that section's statuses again by the time of the run. A move between two
  statuses of the same list is not counted again.
- "Open" means a status that Redmine does not mark as closed. A ticket in such a status that you count as completed,
  awaiting check or rejected also appears under "Open tickets".
- Closed projects have no tickets under "Open tickets" or "Waiting to be checked"; archived projects are left out
  entirely.
- A recipient with nothing to see gets no mail.
- Do not let two runs overlap: both could mail the same period.
- A chosen recipient gets the digest even if their own Redmine notification setting is "No events". Every mail goes
  to the main address only.
- The mail's own text is in English.
- Only "Open tickets" is capped. The ticket sections and the number of people are not. A report is built per person,
  and for each chosen recipient it reads all open tickets of the chosen projects, so very large installations should
  try a dry run first.

## Tests

From the root of the repository, `./test.sh`.

## License

GPL v2 or later, see the `LICENSE` file at the root of the repository. Copyright (C) [Expericia Technologies](https://expericia.com).
