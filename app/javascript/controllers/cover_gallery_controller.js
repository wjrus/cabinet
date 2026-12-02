import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["controls", "button", "figure"]

  connect() {
    const selected = this.buttonTargets.find(button => button.getAttribute("aria-pressed") === "true")
    this.show(selected || this.buttonTargets[0])
    this.controlsTarget.hidden = false
  }

  select(event) {
    this.show(event.currentTarget)
  }

  show(selected) {
    for (const button of this.buttonTargets) button.setAttribute("aria-pressed", String(button === selected))
    for (const figure of this.figureTargets) figure.hidden = figure.id !== selected.getAttribute("aria-controls")
  }
}
