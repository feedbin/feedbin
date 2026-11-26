import { Controller } from "@hotwired/stimulus"

// Connects to data-controller="local-date": a <time> written as a UTC day, rewritten as the day it is where the
// reader is ("November 25, 2026"), from its datetime.
export default class extends Controller {
  connect() {
    const date = new Date(this.element.getAttribute("datetime"))
    if (isNaN(date)) return
    this.element.textContent = date.toLocaleDateString(undefined, { year: "numeric", month: "long", day: "numeric" })
  }
}
