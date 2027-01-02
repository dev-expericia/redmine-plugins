# frozen_string_literal: true

Redmine::Plugin.register :team_digest do
  name 'Team digest'
  author 'Expericia Technologies'
  author_url 'https://expericia.com'
  description 'One mail a day: tickets completed since the last one and open tickets per person, ' \
              'with optional personal copies.'
  version '0.2.0'
  requires_redmine version_or_higher: '6.1.0'
  settings default: {}, partial: 'settings/team_digest'
end
