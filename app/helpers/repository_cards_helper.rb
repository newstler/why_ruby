# Graphics for the project and contribution cards on a profile.
module RepositoryCardsHelper
  HEATMAP_WEEKS = 26
  # A day's square and the distance to the next one, in SVG units.
  HEATMAP_CELL = 10
  HEATMAP_STEP = 13
  HEATMAP_COLORS = [ "fill-amber-200", "fill-amber-300", "fill-amber-500", "fill-amber-700" ].freeze
  # The busiest day is darkest, but only from this many stars, so that one star stays pale.
  HEATMAP_FULL_SCALE = 4

  # Stars gained on each day as a calendar: a column per week, Sunday on top, as on GitHub.
  # +history+ is [date, stars] pairs, oldest first.
  def star_heatmap(history)
    first_day = Date.current.beginning_of_week(:sunday) - (HEATMAP_WEEKS - 1).weeks
    gains = daily_star_gains(history).select { |date, _| date >= first_day }
    scale = [ gains.values.max.to_i, HEATMAP_FULL_SCALE ].max
    width = HEATMAP_WEEKS * HEATMAP_STEP - (HEATMAP_STEP - HEATMAP_CELL)
    height = 7 * HEATMAP_STEP - (HEATMAP_STEP - HEATMAP_CELL)

    chart = tag.svg(viewBox: "0 0 #{width} #{height}", role: "img", class: "block w-full",
      data: { heatmap_target: "chart", action: "pointermove->heatmap#show pointerleave->heatmap#hide" },
      aria: { label: t("users.repository_tile.heatmap", count: gains.values.sum, weeks: HEATMAP_WEEKS) }) do
      safe_join([ blank_days, *gains.map { |date, gain| gained_day(date, gain, first_day, scale) } ])
    end
    tooltip = tag.div(hidden: true, data: { heatmap_target: "tooltip" },
      class: "absolute pointer-events-none whitespace-nowrap rounded bg-gray-900 px-2 py-1 text-xs text-white shadow")

    # Above the card-wide link, so that the squares can be pointed at.
    tag.div(safe_join([ chart, tooltip ]), class: "relative z-10 w-full max-w-sm mx-auto",
      data: heatmap_data(history, gains, first_day))
  end

  # Percentage of a repository's merged pull requests that are one person's.
  def merged_share(mine, total)
    return 0.0 if total.zero?

    (mine * 100.0 / total).clamp(0, 100).round(1)
  end

  private

  def daily_star_gains(history)
    history.to_a.each_cons(2)
      .filter_map { |(since, before), (date, after)| [ date, after - before ] if after > before && date - StarSnapshot::MAX_GAP <= since }
      .to_h
  end

  # What the Stimulus controller needs to word each square's tooltip.
  def heatmap_data(history, gains, first_day)
    # The first record has nothing to be measured against, so gains are known from the day after.
    tracked_from = history.present? ? history.first.first + 1 : Date.current + 1

    {
      controller: "heatmap",
      heatmap_start_value: first_day.iso8601,
      heatmap_today_value: (Date.current - first_day).to_i,
      heatmap_tracked_value: (tracked_from - first_day).to_i,
      heatmap_gains_value: gains.transform_keys { |date| (date - first_day).to_i }.to_json,
      heatmap_step_value: HEATMAP_STEP,
      heatmap_locale_value: I18n.locale,
      heatmap_one_value: t("users.repository_tile.heatmap_day", count: 1, date: "{date}"),
      heatmap_other_value: t("users.repository_tile.heatmap_day", count: 2, stars: "{stars}", date: "{date}"),
      heatmap_none_value: t("users.repository_tile.heatmap_none", date: "{date}"),
      heatmap_untracked_value: t("users.repository_tile.heatmap_untracked", date: "{date}")
    }
  end

  # Every day of the weeks shown, drawn as one dashed line per weekday to keep the page small.
  # The days still to come are paler.
  def blank_days
    last_day = HEATMAP_WEEKS * 7 - 1
    today = last_day - 6 + Date.current.wday

    safe_join([ day_squares(0..today, "stroke-gray-200"), day_squares(today + 1..last_day, "stroke-gray-100") ])
  end

  def day_squares(days, color)
    rows = (0..6).filter_map do |weekday|
      weeks = days.select { |day| day % 7 == weekday }.map { |day| day / 7 }
      next if weeks.empty?

      "M#{weeks.first * HEATMAP_STEP} #{weekday * HEATMAP_STEP + HEATMAP_CELL / 2}" \
        "h#{(weeks.size - 1) * HEATMAP_STEP + HEATMAP_CELL}"
    end
    return if rows.empty?

    tag.path(d: rows.join, class: color, "stroke-width": HEATMAP_CELL,
      "stroke-dasharray": "#{HEATMAP_CELL} #{HEATMAP_STEP - HEATMAP_CELL}")
  end

  def gained_day(date, gain, first_day, scale)
    level = (gain * HEATMAP_COLORS.size).fdiv(scale).ceil

    tag.rect(x: (date - first_day).to_i / 7 * HEATMAP_STEP, y: date.wday * HEATMAP_STEP,
      width: HEATMAP_CELL, height: HEATMAP_CELL, class: HEATMAP_COLORS[level - 1],
      data: { level:, date: date.iso8601 })
  end
end
