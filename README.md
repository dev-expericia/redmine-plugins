# redmine-plugins

Small Redmine plugins from [Expericia Technologies](https://expericia.com), released one at a time.

| Plugin | Version | What it does |
|---|---|---|
| [quiet_ticket_mail](quiet_ticket_mail/) | 0.1.0 | Ticket mail only to the assignee, when a ticket is created or assigned, and to people @mentioned |
| [team_digest](team_digest/) | 0.2.0 (unreleased) | One mail a day: tickets completed since the last one, and open tickets per person; optionally tickets awaiting a check, rejected or reopened, and personal copies |
| [project_overview](project_overview/) | 0.2.0 | Tickets per status, per person and per sprint or release on the project overview, and a ticket age column |

Each folder is one plugin: copy it into Redmine's `plugins/` directory. Its README says how.

## Tests

    ./test.sh

Needs only Docker (and network access the first time). It runs every plugin's tests on the official
`redmine:6.1.7` image with PostgreSQL 16, in containers that are removed afterwards. Plugins are tested
there and nowhere else.

## License

GPL v2 or later, see [LICENSE](LICENSE). Copyright (C) [Expericia Technologies](https://expericia.com).
