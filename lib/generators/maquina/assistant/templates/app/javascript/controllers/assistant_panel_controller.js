import { Controller } from "@hotwired/stimulus"

// The assistant panel (maquina:assistant), on the drawer's provider element.
// Enter sends and Shift+Enter starts a new line; the question box gets focus
// whenever the drawer opens; a question being typed survives a refresh morph;
// each exchange scrolls into view as it lands while the panel is open; the
// screen's error messages go along with the question.
export default class extends Controller {
  static targets = ["question", "submit", "exchange"]
  static values = {
    errorSelector: { type: String, default: "[data-form-part='error']" },
    returnFocus: String
  }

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

  exchangeTargetConnected(exchange) {
    if (this.open) exchange.scrollIntoView({ block: "start" })
  }

  get open() {
    return this.application.getControllerForElementAndIdentifier(this.element, "drawer")?.openValue
  }
}
