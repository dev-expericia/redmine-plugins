# Project overview

A Redmine plugin that shows on each project's overview the tickets per status and what everybody on the team holds
and got done, can show where each sprint and release stands, and adds a ticket age column to ticket lists. It only
reads: it never changes a ticket.

![A project overview with the status columns and the two team tables](docs/overview.png)

The screenshot shows made-up data.

## What you see

In the **Issue tracking** box, Redmine's open and closed columns are replaced by one column for each of your
statuses, in their order, and a total. Every number links to the ticket list with those tickets, and counts what the
viewer may see, with or without subprojects as Redmine's own box does. With many statuses the table scrolls
sideways.

Two tables on the project overview, for people who may view tickets there:

- **Team: this month**, with links for **This month** and **Last month**
- **Team: overall**

| Column | Counts | Follows the month |
|---|---|---|
| Open now | Open tickets the person holds | no |
| Support (new) | Tickets the person holds in the support projects that are still in their tracker's default status. Only when support projects are chosen | no |
| Resolved | Tickets the person resolved, now in a resolved or closed status | yes, by when it was resolved |
| Closed | Tickets the person resolved, now closed | yes, by when it was closed |
| Verified | Closed tickets the person closed | yes, by when it was closed |
| Raised | Tickets the person created, in any status | yes, by when it was created |

- Every active member of the project itself has a row, also with nothing to count. Someone who is only a member of a
  subproject has one when something counts for them, and so does a locked member. Groups have no row; their members
  do.
- Rows are ordered by Resolved, then Closed, then Open now, then name. Your own row is highlighted, and the last row
  is the total of the listed people.
- **Open now** and **Raised** link to the ticket list with exactly those tickets. The other numbers have no link,
  because no ticket filter gives the same tickets.
- A reopened ticket is neither resolved nor closed. "Who resolved" and "who closed" are the latest move into those
  statuses, not the assignee.
- Each viewer gets counts of only what they may see: private tickets, hidden projects, private comments, hidden
  custom fields and users they may not see are respected.
- Whether subprojects' tickets are counted follows Redmine's "Display subprojects issues on main projects by
  default". Support projects always include their subprojects.

### Sprints and releases

Projects that plan in Redmine's versions can have a **Sprints and releases** box (off until you choose the project). It
sits above the issue tracking box, and above any box another plugin adds there.

![The sprints and releases box: tickets per sprint and release by progress (made-up data)](docs/releases.png)

- It lists the project's own versions that are not closed. Those with a due date are **sprints**, earliest first; those
  without are **releases**, in name order (R9 before R10). A version shared from another project is not listed.
- Per version: **Tickets**, **To do**, **In progress**, **Resolved (awaiting check)**, **Done**, **% done** (rounded
  down) and who holds the tickets that are not done, most first and unassigned last.
- **Done** is any closed status that counts. Tickets in a status "not to count" are in no number. **Resolved** and
  **In progress** are the chosen statuses (a status in both is resolved). Every other open ticket is **To do**.
- **Current** marks the sprints due on the first date that is not past. **Overdue** marks a sprint whose date has passed
  and that has tickets not done. Both go by the configured time zone.
- Below, a link lists the open tickets that are in no version (resolved ones included).
- Subprojects' tickets are always counted, whatever "Display subprojects issues on main projects by default" says.
- Only tickets the viewer may see are counted. The box needs the permission to view issues, and a closed project
  has none.

Ticket lists get an **Age (days)** column (Options -> Columns): whole days since the ticket was created, up to
today, also for closed tickets. Sorting it in descending order puts the oldest first.

To make room for these tables, the project description and the issue tracking box use the full width of the overview.
The other boxes stay in their two columns below.

## Requirements

Redmine 6.1.0 or later. **Tested on 6.1.7 only**, with PostgreSQL.

There are no database migrations and no extra gems.

## Install

1. Copy this folder into Redmine, so that you have `plugins/project_overview/init.rb`. Keep the folder name.
2. Restart Redmine. If you precompile assets yourself, run that too.

The tables and the age column are there as soon as Redmine has restarted.

## Configure

Administration -> Plugins -> Project overview -> Configure.

| Setting | Meaning | Default |
|---|---|---|
| Time zone | Where a month and a day start, and how ticket age is counted. | UTC |
| Resolved statuses | Moving a ticket into one of these resolves it. | the status named "Resolved", if any |
| Closed statuses not to count | For work that was not done. Every other closed status counts as closed. | the status named "Rejected", if any |
| In progress statuses | Open tickets in one of these are "In progress" in the release view. | the status named "In Progress", if any |
| Resolver field | A single-value user field on tickets that names who resolved them. | none |
| Support projects | Their untouched tickets get their own column. Subprojects are included. | none, so no column |
| Pages with the Support column | Which projects' overviews show it, subprojects included. It is never shown inside a support project. | none chosen: every other project |
| Projects with the release view | Which projects' overviews have the Sprints and releases box. Their subprojects only if chosen too. | none, so no box |

The three status defaults go by the English names. In another language, choose them once. Once the page is saved, a
status list with nothing chosen means none.

Who gets the credit for a resolved ticket:

- **Without a resolver field:** whoever moved it to a resolved status, or whoever closed it if it was never resolved.
- **With a resolver field:** the person in the field, or, if it is empty or hidden from the viewer, whoever moved the
  ticket to a resolved status. A ticket closed without either is credited to nobody in Resolved and Closed.

## The Redmine file it overrides

The plugin replaces Redmine's `app/views/projects/show.html.erb` with its own copy, taken from Redmine 6.1.7. The
copy moves the description, custom fields and issue tracking box above the two columns, replaces the table in that
box with the per-status one, adds the sprints and releases box, the team tables, a stylesheet and a hook, and changes
nothing else.

- **Upgrading Redmine:** the copy stays in place, so changes Redmine makes to that page do not show until the copy is
  updated. Before upgrading, compare the new original with `plugins/project_overview/app/views/projects/show.html.erb`.
  The test `test_the_override_is_redmines_view_with_only_the_known_changes` fails when the lines differ.
- **Other plugins and themes:** only one copy of a view is used. If another plugin also overrides `projects/show`,
  the plugin whose folder name comes last in alphabetical order wins, and the other one's changes to the page are
  missing. Plugins that only use Redmine's hooks on this page keep working. Themes that only change CSS do too.

To see which file is in use, from the Redmine directory:

    bin/rails runner -e production 'puts ProjectsController.new.lookup_context.find_template("projects/show").identifier'

The path printed should be inside `plugins/project_overview`.

## Add your own box

Another plugin can put a box above the issue tracking box without overriding the page. The hook is
`view_project_overview_above_issue_tracking`, and it gets `:project`:

```ruby
class MyPluginHooks < Redmine::Hook::ViewListener
  def view_project_overview_above_issue_tracking(context)
    return '' unless User.current.allowed_to?(:view_issues, context[:project])

    context[:hook_caller].render(partial: 'my_plugin/box', locals: { project: context[:project] })
  end
end
```

The hook is called for everybody who can open the overview, so check permissions in your box, as above.

## Uninstall

1. Delete `plugins/project_overview`.
2. Restart Redmine.

Redmine's own overview page is back. Saved ticket queries that show or sort by Age (days) no longer do. The only thing
left behind is one row in the `settings` table (`plugin_project_overview`), if the configuration page was ever saved.
Redmine ignores it.

## Limits

- Every ticket of the project is read each time the overview is opened. Very large projects should try it first.
- Months are calendar months. Heading dates use Redmine's date format.
- The plugin's text is in English.

## Tests

From the root of the repository, `./test.sh`.

## License

GPL v2 or later, see the `LICENSE` file at the root of the repository. Copyright (C)
[Expericia Technologies](https://expericia.com).
