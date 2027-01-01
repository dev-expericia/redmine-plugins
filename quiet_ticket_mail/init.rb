# frozen_string_literal: true

Redmine::Plugin.register :quiet_ticket_mail do
  name 'Quiet ticket mail'
  author 'Expericia Technologies'
  author_url 'https://expericia.com'
  description 'Ticket mail only to the assignee, when a ticket is created or assigned, and to the people @mentioned.'
  version '0.1.0'
  requires_redmine version_or_higher: '6.1.0'
  settings default: {}, partial: 'settings/quiet_ticket_mail'
end

# Plugins load after the prepare callbacks have been queued, so ask for both: after_initialize (production boot)
# and to_prepare (code reloading). install is safe to call twice.
[:after_initialize, :to_prepare].each do |moment|
  Rails.application.config.public_send(moment) { QuietTicketMail.install }
end
