# Changelog

Each plugin is versioned on its own. Release tags are `<plugin>-v<version>`.

## team_digest 0.1.0 - 2027-01-01

- First release: one mail per recipient with the tickets completed since their previous digest and the open tickets
  per person, limited to what that recipient may see. Sent by a rake task, with a dry run and a test address.
- Tested on Redmine 6.1.7.

## quiet_ticket_mail 0.1.0 - 2027-01-01

- First release: ticket mail only to the assignee and people @mentioned, with a switch in the plugin settings.
- Tested on Redmine 6.1.7.
