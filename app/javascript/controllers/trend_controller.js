import { Controller } from "@hotwired/stimulus"

// Marks the day pointed at on the two-line star chart and says what was earned on it.
export default class extends Controller {
  static targets = ["chart", "marker", "tooltip", "date", "own", "ownCount", "contributed", "contributedCount"]
  static values = {
    start: String,       // ISO date of the first point
    own: Array,          // stars gained by own projects, per day
    contributed: Array,  // stars earned by merged pull requests, per day
    locale: String
  }

  show(event) {
    const chart = this.chartTarget.getBoundingClientRect()
    const last = this.ownValue.length - 1
    const day = Math.min(Math.max(Math.round((event.clientX - chart.left) / chart.width * last), 0), last)
    const x = day / last * chart.width

    const date = new Date(`${this.startValue}T00:00:00Z`)
    date.setUTCDate(date.getUTCDate() + day)

    this.dateTarget.textContent = date.toLocaleDateString(this.localeValue, { month: "long", day: "numeric", timeZone: "UTC" })
    this.fill(this.ownTarget, this.ownCountTarget, this.ownValue[day])
    this.fill(this.contributedTarget, this.contributedCountTarget, this.contributedValue[day])
    this.tooltipTarget.hidden = false
    this.markerTarget.hidden = false
    this.markerTarget.style.left = `${x}px`

    const half = this.tooltipTarget.offsetWidth / 2
    this.tooltipTarget.style.left = `${Math.min(Math.max(x - half, 0), chart.width - half * 2)}px`
  }

  hide() {
    this.tooltipTarget.hidden = true
    this.markerTarget.hidden = true
  }

  // Contributed stars are shares of a repository's, so a day can earn a fraction of one.
  // Whatever rounds to no star is left out, like a day without any.
  fill(part, count, stars) {
    const whole = Math.round(stars)
    part.hidden = whole === 0
    count.textContent = whole.toLocaleString(this.localeValue)
  }
}
