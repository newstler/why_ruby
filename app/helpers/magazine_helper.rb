module MagazineHelper
  SPARK_WIDTH = 72
  SPARK_HEIGHT = 20

  # The weekly gains behind a ranking row as a small line. Nothing when there is nothing to draw.
  def spark_line(values)
    return if values.to_a.size < 2 || values.max.to_i.zero?

    step = SPARK_WIDTH.fdiv(values.size - 1)
    points = values.each_with_index.map do |value, week|
      "#{(week * step).round(1)},#{(SPARK_HEIGHT - 1 - value * (SPARK_HEIGHT - 2).fdiv(values.max)).round(1)}"
    end

    tag.svg(viewBox: "0 0 #{SPARK_WIDTH} #{SPARK_HEIGHT}", class: "w-[72px] h-5 shrink-0 text-amber-500", aria: { hidden: true }) do
      tag.polyline(points: points.join(" "), fill: "none", stroke: "currentColor", "stroke-width": 1.5, "stroke-linejoin": "round")
    end
  end
end
