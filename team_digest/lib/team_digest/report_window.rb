# frozen_string_literal: true

module TeamDigest
  # The span one digest's completed list covers: from +since+ up to, not including, +until+. The next run starts
  # where this one ends, so that a completion at that very moment is listed once.
  module ReportWindow
    class BadSince < ArgumentError; end

    FORM = /\A(\d{4})-(\d\d)-(\d\d)(?: ([01]\d|2[0-3]):([0-5]\d))?\z/
    # How far back a previous run is followed, so that a long-stopped cron does not send a huge mail.
    MAX_DAYS = 14

    # +date+ is the local date of +now+.
    Window = Struct.new(:since, :until, :date, :zone)

    module_function

    # Starts at +previous+, the last successful run, or at local midnight without one. SINCE can only move the
    # start earlier, and is not held to MAX_DAYS.
    def for(now:, zone:, since: nil, previous: nil)
      # The database keeps microseconds.
      local = now.in_time_zone(zone).floor(6)
      start = previous ? [previous.in_time_zone(zone), local - MAX_DAYS.days].max : local.beginning_of_day
      asked = parse_since(since, now: now, zone: zone)
      start = [start, asked].min if asked

      Window.new(start, local, local.to_date, zone)
    end

    # nil without SINCE. Raises BadSince for one that cannot be used.
    def parse_since(text, now:, zone:)
      return if text.blank?

      parts = FORM.match(text)&.captures&.map(&:to_i)
      raise BadSince, 'SINCE must be a date, YYYY-MM-DD or "YYYY-MM-DD HH:MM"' unless parts && Date.valid_date?(*parts[0, 3])

      time = zone.local(*parts)
      today = now.in_time_zone(zone).to_date
      raise BadSince, "SINCE must not be later than the start of today (#{today} 00:00)" if time > zone.local(today.year, today.month, today.day)

      time
    end
  end
end
