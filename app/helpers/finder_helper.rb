# Data for the Court finder section (sections/finder). Contract C-1: derived
# from params and Rally::Clock.now only, so the partials render under any
# controller and HTTP method.
module FinderHelper
  RADIO_GROUPS = {
    state: Rally::Filters::STATES,
    day: Rally::Filters::DAYS,
    time: Rally::Filters::TIMES
  }.freeze

  # The content keys holding each radio group's option labels.
  RADIO_LABELS = { state: "finder.states", day: "finder.days", time: "finder.times" }.freeze

  CHECKBOXES = %i[lights parking].freeze

  # { filters: Rally::Filters, rows: [Rally::CourtRow], count: Integer }.
  # Only the parsed filters reach the query; rows and count are returned as the
  # query produced them.
  def finder_state(params)
    filters = Rally::Filters.parse(params)
    result = Rally::Courts.query(filters, Rally::Clock.now)

    { filters: filters, rows: result[:rows], count: result[:count] }
  end

  # "4 courts open today", "1 court open tomorrow", "No courts open on Saturday".
  def finder_count_line(count, day)
    key =
      if count.zero? then "finder.countNone"
      elsif count == 1 then "finder.countOne"
      else "finder.countMany"
      end

    copy_fill(key, count: count, day: copy("finder.dayPhrases.#{day}"))
  end

  # "Highlands Ranch, CO · 4 courts · lights · free parking". Every part comes
  # from a finder content key.
  def finder_meta(row)
    meta = copy_fill("finder.meta", city: row.city, state: row.state, courts: row.courts)
    meta += copy("finder.metaLights") if row.lights
    meta += copy("finder.metaParking") if row.parking
    meta
  end

  # A slot chip's label in the court's own time zone, e.g. "6:00 pm".
  def finder_slot_time(slot, time_zone)
    Rally::Format.time(Time.iso8601(slot[:at]), time_zone)
  end

  # The applied filters as JSON for the results frame, so the form controller
  # can restore the controls from what Rails parsed for this URL.
  def finder_filters_json(filters)
    filters.to_h.to_json
  end
end
