# Changelog

Each plugin is versioned on its own. Release tags are `<plugin>-v<version>`.

## team_digest 0.2.0 - 2027-01-02

- New optional sections: "Resolved (awaiting check)" with "Waiting to be checked" per assignee, "Rejected" and
  "Reopened". A ticket user field can name who is credited.
- Personal copies: others who are credited with, or assigned, a listed ticket get a mail with only their own
  tickets.
- New settings: "Awaiting-check statuses", "Rejected statuses", "Show reopened tickets", "Resolver field" and
  "Personal copies". All are empty or off by default, and the mail is then as in 0.1.0.
- With awaiting-check or rejected statuses chosen, or reopened tickets shown, the mail says "Period: ..." instead of
  "Completed from ...".
- Tested on Redmine 6.1.7.

## project_overview 0.2.0 - 2027-01-01

- A "Sprints and releases" box on the overview of chosen projects: per version that is not closed, its tickets by
  progress, the share done, who holds the open ones, marks for the current and overdue sprints, and a link to the open
  tickets in no version. Off until a project is chosen.
- New settings: "Projects with the release view" and "In progress statuses".
- Tested on Redmine 6.1.7.

## project_overview 0.1.1 - 2027-01-01

- Team tables: someone who is only a member of a subproject no longer gets a row of zeros on the parent project.

## project_overview 0.1.0 - 2027-01-01

- First release: a column per status in the issue tracking box, team tables on the project overview (this month, last month, overall), an Age (days) column on
  ticket lists, and a hook for other plugins to add boxes to the overview. Overrides `projects/show`.
- Tested on Redmine 6.1.7.

## team_digest 0.1.0 - 2027-01-01

- First release: one mail per recipient with the tickets completed since their previous digest and the open tickets
  per person, limited to what that recipient may see. Sent by a rake task, with a dry run and a test address.
- Tested on Redmine 6.1.7.

## quiet_ticket_mail 0.1.0 - 2027-01-01

- First release: ticket mail only to the assignee and people @mentioned, with a switch in the plugin settings.
- Tested on Redmine 6.1.7.
