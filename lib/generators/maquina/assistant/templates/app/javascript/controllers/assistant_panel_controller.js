import { Controller } from "@hotwired/stimulus"

// The assistant panel (maquina:assistant), on the drawer's provider element.
// Enter sends and Shift+Enter starts a new line; the question box gets focus
// whenever the drawer opens; a question being typed survives a refresh morph;
// each exchange scrolls into view as it lands while the panel is open; the
// screen's error messages go along with the question; a counter shows what's
// typed and what's left, which a screen reader hears only near the limit; a
// suggested question fills the box; support's card folds away on Cancelar and
// stays as the user left it through a morph.
export default class extends Controller {
  static targets = ["question", "submit", "exchange", "count", "countAlert"]
  static values = {
    errorSelector: { type: String, default: "[data-form-part='error']" },
    returnFocus: String,
    countFormat: String,
    emptyCountFormat: String,
    countAlertFormat: String,
    nearLimit: { type: Number, default: 50 }
  }

  // The characters left at which a screen reader is told.
  static alertsAt = [50, 20, 10, 0]

  send(event) {
    if (event.shiftKey || event.isComposing || event.repeat) return

    event.preventDefault()
    const form = event.target.form
    if (form.getAttribute("aria-busy") === "true") return

    form.requestSubmit(this.hasSubmitTarget ? this.submitTarget : null)
  }

  // Before Turbo reads the form: the messages the page shows beside its fields.
  collect({ target: form }) {
    form.querySelectorAll("input[name='errors[]']").forEach((input) => input.remove())
    document.querySelectorAll(this.errorSelectorValue).forEach((error) => {
      const input = document.createElement("input")
      input.type = "hidden"
      input.name = "errors[]"
      input.value = error.textContent.trim()
      form.append(input)
    })
  }

  keep(event) {
    if (event.target.value) event.preventDefault()
  }

  count() {
    if (!this.hasCountTarget || !this.hasQuestionTarget) return

    const max = this.questionTarget.maxLength
    const count = this.questionTarget.value.length
    const left = Math.max(max - count, 0)
    const format = count === 0 && this.emptyCountFormatValue ? this.emptyCountFormatValue : this.countFormatValue
    this.countTarget.textContent = this.#format(format, { count, max, left })
    this.countTarget.toggleAttribute("data-near-limit", left <= this.nearLimitValue)

    if (!this.hasCountAlertTarget) return
    if (left > this.nearLimitValue) this.countAlertTarget.textContent = ""
    else if (this.constructor.alertsAt.includes(left)) this.countAlertTarget.textContent = this.#format(this.countAlertFormatValue, { left })
  }

  // A question kept through a morph (#keep) keeps its count too.
  keepCount(event) {
    if (this.hasQuestionTarget && this.questionTarget.value) event.preventDefault()
  }

  // A suggested question goes in the box to read or change first, not sent.
  suggest({ params: { question } }) {
    if (!this.hasQuestionTarget) return

    this.questionTarget.value = question
    this.count()
    this.questionTarget.focus()
  }

  cancelHandoff({ target }) {
    const card = target.closest("details")
    card.open = false
    card.querySelector("summary")?.focus()
  }

  keepOpen(event) {
    if (event.target === event.currentTarget && event.detail.attributeName === "open") event.preventDefault()
  }

  // drawer:stateChanged also fires on every morph, so focus moves only when it
  // isn't already somewhere in the panel. On close, focus that fell to the
  // body (what opened the panel is gone) goes to returnFocus.
  focusQuestion({ detail: { open } }) {
    if (!open) return this.returnFocus()
    if (!this.hasQuestionTarget) return

    requestAnimationFrame(() => {
      const panel = this.questionTarget.closest("[data-drawer-part='panel']")
      if (!panel?.contains(document.activeElement) || document.activeElement === panel) this.questionTarget.focus()
    })
  }

  returnFocus() {
    if (!this.returnFocusValue) return

    requestAnimationFrame(() => {
      if (document.activeElement === document.body || this.element.contains(document.activeElement)) {
        document.querySelector(this.returnFocusValue)?.focus()
      }
    })
  }

  questionTargetConnected(question) {
    if (this.open) question.focus()
  }

  // An exchange replaced under the focus (support's card sent) leaves it on
  // the body; it goes back to the question.
  exchangeTargetConnected(exchange) {
    if (!this.open) return

    exchange.scrollIntoView({ block: "start" })
    if (document.activeElement === document.body && this.hasQuestionTarget) this.questionTarget.focus()
  }

  #format(template, values) {
    return template.replace(/%\{(\w+)\}/g, (_, key) => values[key])
  }

  get open() {
    return this.application.getControllerForElementAndIdentifier(this.element, "drawer")?.openValue
  }
}
