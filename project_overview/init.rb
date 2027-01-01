# frozen_string_literal: true

Redmine::Plugin.register :project_overview do
  name 'Project overview'
  author 'Expericia Technologies'
  author_url 'https://expericia.com'
  description 'Ticket counts per status, per team member and per version on the project overview, and an age ' \
              'column on ticket lists.'
  version '0.2.0'
  requires_redmine version_or_higher: '6.1.0'
  settings default: {}, partial: 'settings/project_overview'
end

# Plugins load after the prepare callbacks have been queued, so ask for both: after_initialize (production boot)
# and to_prepare (code reloading). install is safe to call twice.
[:after_initialize, :to_prepare].each do |moment|
  Rails.application.config.public_send(moment) { ProjectOverview::AgeColumn.install }
end
