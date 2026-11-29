import { Controller } from "@hotwired/stimulus"

// Swaps the server-rendered default hero card for the visitor's city when the
// browser's time zone is one of the supplied byTimeZone keys. Any other zone,
// or no JavaScript, keeps the default card. Text is set with textContent only.
export default class extends Controller {
  static targets = [ "badge", "name", "line" ]
  static values = { byTimeZone: Object, nearYouBadge: String }

  connect() {
    const zone = this.browserTimeZone()
    if (!zone || !Object.prototype.hasOwnProperty.call(this.byTimeZoneValue, zone)) return

    const entry = this.byTimeZoneValue[zone]
    if (!entry || typeof entry.name !== "string" || typeof entry.line !== "string") return

    this.badgeTarget.textContent = this.nearYouBadgeValue
    this.nameTarget.textContent = entry.name
    this.lineTarget.textContent = entry.line
  }

  browserTimeZone() {
    try {
      return Intl.DateTimeFormat().resolvedOptions().timeZone
    } catch {
      return null
    }
  }
}
