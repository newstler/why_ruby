# The two-line chart of stars earned per day on community cards.
module StarTrendsHelper
  TREND_HEIGHT = 40
  # Stars the chart's height covers at least, so that one star doesn't look like a surge.
  TREND_MIN_SCALE = 4
  # In drawing order: the own line lies over the contributed one.
  TREND_COLORS = { contributed: "text-gray-400", own: "text-amber-400" }.freeze

  def star_trend_chart(trend)
    width = (trend.own.size - 1) * 2
    scale = [ trend.own.max, trend.contributed.max, TREND_MIN_SCALE ].max

    chart = tag.svg(viewBox: "0 0 #{width} #{TREND_HEIGHT}", preserveAspectRatio: "none", role: "img",
      class: "block w-full h-10", data: { trend_target: "chart", action: "pointermove->trend#show pointerleave->trend#hide" },
      aria: { label: t("users.user_tile.trend.label", weeks: trend.own.size / 7) }) do
      safe_join(TREND_COLORS.map { |kind, color| trend_line(trend.public_send(kind), scale, color) })
    end
    marker = tag.div(hidden: true, data: { trend_target: "marker" }, class: "absolute inset-y-0 w-px bg-gray-400 pointer-events-none")
    tag.div(safe_join([ chart, marker, trend_tooltip ]), class: "relative", data: {
      controller: "trend",
      trend_start_value: trend.first_day.iso8601,
      trend_own_value: trend.own.to_json,
      trend_contributed_value: trend.contributed.map { _1.round(2) }.to_json,
      trend_locale_value: I18n.locale
    })
  end

  private

  # The day pointed at, filled in by the controller, which hides a side that earned nothing.
  def trend_tooltip
    sides = { own: t("users.user_tile.trend.own"), contributed: t("users.user_tile.trend.contributed") }.map do |kind, word|
      star = inline_svg_tag("star.svg", class: "w-3 h-3 #{TREND_COLORS.fetch(kind)}", aria_hidden: true)
      count = tag.span(data: { trend_target: "#{kind}Count" })
      tag.span(safe_join([ star, count, word ], " "), class: "inline-flex items-center gap-1 px-2 py-1", data: { trend_target: kind })
    end
    date = tag.span(data: { trend_target: "date" }, class: "bg-gray-700 px-2 py-1 font-medium")

    tag.div(tag.span(safe_join([ date, *sides ]), class: "flex items-stretch"), hidden: true,
      data: { trend_target: "tooltip" },
      class: "absolute bottom-full mb-1 pointer-events-none whitespace-nowrap overflow-hidden rounded-md bg-gray-900 text-xs text-white shadow")
  end

  def trend_line(values, scale, color)
    # A unit of padding keeps the line inside the box.
    points = values.each_with_index.map do |value, day|
      "#{day * 2},#{(TREND_HEIGHT - 1 - value * (TREND_HEIGHT - 2).fdiv(scale)).round(1)}"
    end

    tag.polyline(points: points.join(" "), class: color, fill: "none", stroke: "currentColor", "stroke-width": 1.5,
      "stroke-linejoin": "round", "vector-effect": "non-scaling-stroke")
  end
end
