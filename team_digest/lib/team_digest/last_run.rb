# frozen_string_literal: true

module TeamDigest
  # Where each recipient's next "completed" list begins: when their last successful run started, or, until one
  # succeeds, where their first list started. Kept in the recipient's preferences, which saving the plugin's settings does not touch and which need no migration.
  module LastRun
    KEY = :team_digest_last_run

    module_function

    # nil before the first run, or when the stored value cannot be read.
    def read(user)
      text = user.pref[KEY]
      Time.iso8601(text) if text.present?
    rescue ArgumentError
      nil
    end

    def record(user, time)
      user.pref[KEY] = time.getutc.iso8601(6)
      user.pref.save!
    end
  end
end
