# Presentation rules for the live conditions section. Every method takes the
# instant explicitly (the controller's single Rally::Clock.now read) and
# compares local calendar dates, so DST and the server's TZ never matter.
# All copy comes from content/rally.json.
module LiveHelper
  # Rally::ConditionsEntry#verdict => key under live.verdicts.
  VERDICT_KEYS = { "playable" => "playable", "breezy" => "breezy", "not_today" => "notToday" }.freeze

  # "Next open: Northridge Park, 6:00 pm", "... tomorrow 6:00 pm",
  # "... Saturday 6:00 pm", or live.noOpenSlot when next_open is nil.
  def live_next_open_text(next_open, time_zone, instant)
    return copy("live.noOpenSlot") if next_open.nil?

    slot = Time.iso8601(next_open[:time])
    today = Rally::Zoned.local_parts(instant, time_zone)[:date]
    slot_date = Rally::Zoned.local_parts(slot, time_zone)[:date]
    court = next_open[:court_name]
    time = Rally::Format.time(slot, time_zone)

    if slot_date == today
      copy_fill("live.nextOpen", court: court, time: time)
    elsif slot_date == Rally::Zoned.add_local_days(today, 1)
      copy_fill("live.nextOpenTomorrow", court: court, time: time)
    else
      copy_fill("live.nextOpenLater", court: court, weekday: Rally::Format.weekday(slot, time_zone), time: time)
    end
  end

  # With any forecast available: the age of the oldest available forecast
  # (live.stampJustNow at 0 min, otherwise live.stamp). Otherwise the age of
  # the newest check (live.stampDown, even at 0 min), or of instant itself
  # when there are no entries (the controller rescued an error).
  def live_stamp_text(entries, instant)
    available = entries.select(&:available)

    if available.any?
      oldest = available.map { |entry| Time.iso8601(entry.updated_at) }.min
      minutes = live_age_minutes(oldest, instant)
      minutes.zero? ? copy("live.stampJustNow") : copy_fill("live.stamp", minutes: minutes)
    else
      checked = entries.filter_map { |entry| entry.checked_at && Time.iso8601(entry.checked_at) }.max || instant
      copy_fill("live.stampDown", minutes: live_age_minutes(checked, instant))
    end
  end

  # True when at least one city has an open slot and none of those cities has
  # a forecast. Cities with no open slot were never sent to the weather
  # service, so an all-no-slot result is not an outage.
  def live_all_unavailable?(entries)
    with_slot = entries.reject { |entry| entry.next_open.nil? }
    with_slot.any? && with_slot.none?(&:available)
  end

  # "Playable" / "Breezy" / "Not today".
  def live_verdict_text(verdict)
    copy("live.verdicts.#{VERDICT_KEYS.fetch(verdict.to_s)}")
  end

  private
    # Whole minutes from time to instant, never negative.
    def live_age_minutes(time, instant)
      [ ((instant - time) / 60).floor, 0 ].max
    end
end
