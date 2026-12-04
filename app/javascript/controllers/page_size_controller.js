import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["apply"]

  connect() {
    this.applyTarget.hidden = typeof this.element.requestSubmit === "function"
  }

  submit() {
    this.element.requestSubmit?.()
  }
}
