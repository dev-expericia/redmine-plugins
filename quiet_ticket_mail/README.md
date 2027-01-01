# Quiet ticket mail

A Redmine plugin that cuts ticket mail down to the people who have something to do.

| Event | Who gets a mail |
|---|---|
| Ticket created | The assignee, and people @mentioned in the description |
| Ticket assigned | The new assignee, and people @mentioned in the comment |
| Comment or description change | People @mentioned in it |
| Anything else | Nobody |

Watchers, the author, the previous assignee and users set to "all events" get nothing unless they are the
assignee or mentioned.

- A group as assignee means its active members. A mail to the group is sent only when the ticket is assigned to it.
- Nobody is mailed who is locked, chose "no events", or may not see the ticket. A private comment reaches only
  mentioned people who may see private comments.
- Assigning a ticket to yourself, or mentioning yourself, follows your own "do not notify me of my own changes"
  preference.
- Events switched off under Administration -> Settings -> Email notifications stay off.
- Only ticket mail changes. News, wiki, documents, forums, account mail and watcher lists are as before.

## Requirements

Redmine 6.1.0 or later. **Tested on 6.1.7 only.**

There are no database migrations and no extra gems.

## Install

1. Copy this folder into Redmine, so that you have `plugins/quiet_ticket_mail/init.rb`. Keep the folder name.
2. Restart Redmine (the web server and any background job workers).

It is on as soon as Redmine has restarted.

## Check that it is active

- Administration -> Plugins lists "Quiet ticket mail" 0.1.0.
- From the Redmine directory:

      bin/rails runner -e production 'puts Mailer.method(:deliver_issue_add).owner, QuietTicketMail.enabled?'

  It prints `QuietTicketMail::Delivery` and `true`.

## Switch off

Administration -> Plugins -> Quiet ticket mail -> Configure, untick **Quiet ticket mail** and save. Redmine's
own recipients apply again at once, without a restart.

## Uninstall

1. Delete `plugins/quiet_ticket_mail`.
2. Restart Redmine.

The only thing left behind is one row in the `settings` table (`plugin_quiet_ticket_mail`), if the
configuration page was ever saved. Redmine ignores it.

## With other plugins

The plugin prepends `Mailer.deliver_issue_add` and `Mailer.deliver_issue_edit`. While it is on, it does not
call the method underneath, because its list of recipients replaces that list. So if another plugin changes the
same two methods, for example to add recipients or to send a chat message, only one of the two may take effect.
Plugins load in alphabetical order and a later one wraps an earlier one. If the command above prints another
plugin's module, that plugin is on top: check what it does, and test with it before relying on this one.

## Tests

From the root of the repository, `./test.sh`.

## License

GPL v2 or later, see the `LICENSE` file at the root of the repository. Copyright (C) [Expericia Technologies](https://expericia.com).
