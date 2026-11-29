import { Controller } from "@hotwired/stimulus"

// The waitlist form (sections/waitlist/_form). Turbo submits the POST and the
// server answers with a Turbo Stream that updates #waitlist_panel (422 for
// field errors, 200 for a result).
//
// While a submission runs, the button is busy (Foundation's spinner) and reads
// the "submitting" value, the status region announces it, and a second submit
// (another press or Enter) is ignored. Turbo disables the submitter itself.
//
// A submission with no usable stream (a network error, or a response that is
// not a Turbo Stream) keeps the form and its values, restores the button and
// shows the "server error" value in the status region, visibly. A valid 422
// stream is left to Turbo. Nothing is retried and focus is never moved.
//
// Before Turbo caches the page, the transient state and the typed email are
// cleared, so a snapshot never keeps an address.
const STREAM_TYPE = "text/vnd.turbo-stream.html"
const VISIBLE_CLASS = "waitlist-status--visible"

export default class extends Controller {
  static targets = ["submit", "status", "email"]
  static values = { submitting: String, serverError: String }

  connect() {
    this.submission = null
    this.rejected = false
    this.originalLabel = null
    this.clearStatus()
  }

  disconnect() {
    this.submission = null
  }

  // submit: a second submit while one is running does nothing.
  guard(event) {
    if (this.submission) event.preventDefault()
  }

  // turbo:submit-start
  started(event) {
    this.submission = event.detail?.formSubmission || null
    this.rejected = false
    this.setBusy()
    this.showStatus(this.submittingValue, false)
  }

  // turbo:before-fetch-response: a response to this submission that is not a
  // Turbo Stream must not replace the page.
  response(event) {
    const fetchResponse = event.detail?.fetchResponse
    if (!fetchResponse || !this.submission) return
    if (isStream(fetchResponse)) return

    event.preventDefault()
    this.rejected = true
  }

  // turbo:submit-end
  ended(event) {
    const submission = event.detail?.formSubmission
    if (!submission || submission !== this.submission) return

    const failed = Boolean(event.detail.error) || this.rejected
    this.submission = null
    this.rejected = false
    this.clearBusy()

    if (failed) {
      this.showStatus(this.serverErrorValue, true)
    } else {
      this.clearStatus()
    }
  }

  // turbo:before-cache@document
  reset() {
    this.submission = null
    this.rejected = false
    this.clearBusy()
    this.clearStatus()

    const button = this.hasSubmitTarget ? this.submitTarget : null
    if (button) button.disabled = false

    if (this.hasEmailTarget) {
      this.emailTarget.value = ""
      this.emailTarget.defaultValue = ""
    }
  }

  // private

  setBusy() {
    if (!this.hasSubmitTarget) return

    const label = this.label
    if (label && this.originalLabel === null) this.originalLabel = label.textContent
    if (label) label.textContent = this.submittingValue
    this.submitTarget.setAttribute("aria-busy", "true")
  }

  clearBusy() {
    if (!this.hasSubmitTarget) return

    const label = this.label
    if (label && this.originalLabel !== null) label.textContent = this.originalLabel
    this.originalLabel = null
    this.submitTarget.removeAttribute("aria-busy")
  }

  showStatus(text, visible) {
    if (!this.hasStatusTarget) return

    this.statusTarget.textContent = text
    this.statusTarget.classList.toggle(VISIBLE_CLASS, visible)
  }

  clearStatus() {
    if (!this.hasStatusTarget) return

    this.statusTarget.textContent = ""
    this.statusTarget.classList.remove(VISIBLE_CLASS)
  }

  get label() {
    return this.hasSubmitTarget ? this.submitTarget.querySelector(".btn__label") : null
  }
}

function isStream(fetchResponse) {
  const type = (fetchResponse.contentType || "").split(";")[0].trim().toLowerCase()
  return type === STREAM_TYPE
}
