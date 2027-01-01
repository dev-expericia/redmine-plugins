# frozen_string_literal: true

module TeamDigest
  # The span one digest calls "today": from local midnight, or from SINCE, up to now.
  module ReportWindow
    class BadSince < ArgumentError; end

    FORM = /\A(\d{4})-(\d\d)-(\d\d)(?: ([01]\d|2[0-3]):([0-5]\d))?\z/

    # +date+ is the local date of +now+.
    Window = Struct.new(:since, :until, :date, :zone)

    module_function

    def for(now:, zone:, since: nil)
      local = now.in_time_zone(zone)
      midnight = local.beginning_of_day
      start = since.present? ? parse(since, zone) : midnight
      raise BadSince, "SINCE must not be later than the start of today (#{local.to_date} 00:00)" if start > midnight

      Window.new(start, local, local.to_date, zone)
    end

    def parse(text, zone)
      parts = FORM.match(text)&.captures&.map(&:to_i)
      raise BadSince, 'SINCE must be a date, YYYY-MM-DD or "YYYY-MM-DD HH:MM"' unless parts && Date.valid_date?(*parts[0, 3])

      zone.local(*parts)
    end
  end
end
