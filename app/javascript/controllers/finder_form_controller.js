import { Controller } from "@hotwired/stimulus"

// The court finder's filter form (sections/finder/_form). Every change submits
// the GET form into the "finder_results" Turbo Frame with action "replace", so
// the URL and rows update in place and the changed control keeps focus.
//
// Rails is the only filter parser: the rendered results carry the parsed
// filters in data-finder-filters, and the controls are synced from that data on
// connect (including Back/Forward restoration) and after each frame load. The
// URL is never parsed here. A failed or unusable response keeps the last
// rendered rows and restores the controls to them; a superseded request is
// ignored. This controller never moves focus or scrolls.
//
// Turbo cancels a superseded request while it is still fetching. Once a
// response is being rendered, a newer change waits for that render and is then
// submitted with the form's latest values: overlapping frame renders race
// inside Turbo, so only one runs at a time.
const FRAME_ID = "finder_results"
const BUSY_ATTRIBUTE = "aria-busy"

export default class extends Controller {
  connect() {
    this.pending = null
    this.receiving = false
    this.queued = false
    this.announceTimer = null
    this.clearBusy()
    this.syncControls()
    const status = this.status
    if (status) status.textContent = ""
  }

  disconnect() {
    this.cancelAnnouncement()
    this.pending = null
    this.receiving = false
    this.queued = false
  }

  // change->finder-form#submit
  submit() {
    if (this.receiving) {
      this.queued = true
      return
    }
    this.element.requestSubmit()
  }

  // turbo:submit-start: the newest submission is the only current one. Turbo
  // stops the previous one before starting this.
  started(event) {
    this.pending = event.detail?.formSubmission || null
    this.setBusy()
  }

  // turbo:before-fetch-response: never let an error page, a non-HTML body or a
  // superseded response replace the results.
  response(event) {
    const fetchResponse = event.detail?.fetchResponse
    if (!fetchResponse) return

    if (!this.isCurrentResponse(fetchResponse)) {
      event.preventDefault()
      return
    }

    if (!fetchResponse.succeeded || !fetchResponse.isHTML) {
      event.preventDefault()
      this.failed()
      return
    }

    this.receiving = true
  }

  // turbo:fetch-request-error: a network failure of the current submission.
  errored(event) {
    if (this.pending && event.detail?.request === this.pending.fetchRequest) this.failed()
  }

  // turbo:submit-end: a submission that ended without a usable result. A
  // successful one stays pending until its frame renders (or is missing).
  ended(event) {
    const submission = event.detail?.formSubmission
    if (!submission || submission !== this.pending) return
    if (event.detail.success === false) this.failed()
  }

  // turbo:frame-missing@document: the response had no finder_results frame.
  missing(event) {
    if (event.target?.id !== FRAME_ID) return

    event.preventDefault()
    this.failed()
  }

  // turbo:frame-load@document: the current submission rendered new results.
  announce(event) {
    const frame = event.target
    if (frame?.id !== FRAME_ID) return
    if (this.pending && !this.matchesPending(frame.getAttribute("src"))) return

    this.pending = null
    this.receiving = false
    if (this.flushQueue()) return

    this.clearBusy()
    this.syncControls()
    this.announceCount()
  }

  // turbo:before-cache@document: a cached page must never be stuck busy.
  reset() {
    this.clearBusy()
  }

  // private

  failed() {
    this.pending = null
    this.receiving = false
    if (this.flushQueue()) return

    this.clearBusy()
    this.syncControls()
  }

  // Submits a change made while a response was rendering. The controls already
  // hold the newest selection, so they are not synced back first.
  flushQueue() {
    if (!this.queued) return false

    this.queued = false
    this.element.requestSubmit()
    return true
  }

  announceCount() {
    const status = this.status
    const count = this.results?.querySelector("[data-finder-count]")
    if (!status || !count) return

    const text = count.textContent.trim()
    this.cancelAnnouncement()

    if (status.textContent === text) {
      // Same text: clear it, then set it again in a later task so the polite
      // live region announces the update.
      status.textContent = ""
      this.announceTimer = setTimeout(() => {
        this.announceTimer = null
        status.textContent = text
      }, 50)
    } else {
      status.textContent = text
    }
  }

  cancelAnnouncement() {
    if (this.announceTimer) {
      clearTimeout(this.announceTimer)
      this.announceTimer = null
    }
  }

  // Sets each control's checked state from the filters Rails rendered with the
  // results, only where it differs. The checked attribute follows too, so a
  // Turbo snapshot of the page keeps the applied selection.
  syncControls() {
    const filters = this.appliedFilters
    if (!filters) return

    for (const input of this.element.querySelectorAll("input[type=radio], input[type=checkbox]")) {
      if (!Object.prototype.hasOwnProperty.call(filters, input.name)) continue

      const applied = filters[input.name]
      const checked = input.type === "radio" ? applied === input.value : applied === true
      if (input.checked !== checked) input.checked = checked
      if (input.defaultChecked !== checked) input.defaultChecked = checked
    }
  }

  isCurrentResponse(fetchResponse) {
    if (!this.pending) return false

    const url = fetchResponse.response?.url
    if (!url || fetchResponse.redirected) return true
    return this.matchesPending(url)
  }

  matchesPending(url) {
    const requested = this.pending?.fetchRequest?.url
    if (!requested || !url) return true

    try {
      const a = new URL(url, document.baseURI)
      return a.pathname === requested.pathname && a.search === requested.search
    } catch {
      return true
    }
  }

  setBusy() {
    this.resultsWrapper?.setAttribute(BUSY_ATTRIBUTE, "true")
  }

  clearBusy() {
    this.resultsWrapper?.removeAttribute(BUSY_ATTRIBUTE)
  }

  get section() {
    return this.element.closest("section") || document
  }

  get resultsWrapper() {
    return this.section.querySelector("[data-finder-results]")
  }

  get results() {
    return this.section.querySelector("[data-finder-filters]")
  }

  get status() {
    return this.section.querySelector("[data-finder-status]")
  }

  get appliedFilters() {
    const raw = this.results?.getAttribute("data-finder-filters")
    if (!raw) return null

    try {
      const filters = JSON.parse(raw)
      return filters && typeof filters === "object" ? filters : null
    } catch {
      return null
    }
  }
}
