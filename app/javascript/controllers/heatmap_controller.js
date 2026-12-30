import { Controller } from "@hotwired/stimulus"

// Shows the date and the stars gained for whichever square of the heatmap is pointed at.
// One controller per chart, so that the squares need no elements of their own.
export default class extends Controller {
  static targets = ["chart", "tooltip"]
  static values = {
    start: String,       // ISO date of the top left square
    today: Number,       // days from the start to today
    tracked: Number,     // days from the start to the first day with a known gain
    gains: Object,       // { days from the start: stars gained }
    step: Number,
    locale: String,
    one: String,
    other: String,
    none: String,
    untracked: String
  }

  show(event) {
    const chart = this.chartTarget.getBoundingClientRect()
    const scale = chart.width / this.chartTarget.viewBox.baseVal.width
    const week = Math.floor((event.clientX - chart.left) / scale / this.stepValue)
    const weekday = Math.floor((event.clientY - chart.top) / scale / this.stepValue)
    const day = week * 7 + weekday

    if (week < 0 || weekday < 0 || weekday > 6 || day > this.todayValue) return this.hide()

    this.tooltipTarget.textContent = this.label(day)
    this.tooltipTarget.hidden = false

    // Centred over the square, but kept inside the chart's box.
    const box = this.element.getBoundingClientRect()
    const centre = chart.left - box.left + (week + 0.4) * this.stepValue * scale
    const half = this.tooltipTarget.offsetWidth / 2
    this.tooltipTarget.style.left = `${Math.min(Math.max(centre - half, 0), box.width - half * 2)}px`
    this.tooltipTarget.style.top = `${chart.top - box.top + weekday * this.stepValue * scale - this.tooltipTarget.offsetHeight - 4}px`
  }

  hide() {
    this.tooltipTarget.hidden = true
  }

  label(day) {
    const date = new Date(`${this.startValue}T00:00:00Z`)
    date.setUTCDate(date.getUTCDate() + day)
    const formatted = date.toLocaleDateString(this.localeValue, { month: "short", day: "numeric", timeZone: "UTC" })

    const stars = this.gainsValue[day]
    const template = stars ? (stars === 1 ? this.oneValue : this.otherValue)
      : (day < this.trackedValue ? this.untrackedValue : this.noneValue)

    return template.replace("{stars}", stars?.toLocaleString(this.localeValue)).replace("{date}", formatted)
  }
}
