import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["list", "row", "rowTemplate", "addButton", "removeButton", "count"]
  static values = { maximum: Number }

  connect() {
    this.addButtonTarget.hidden = false
    this.updateLimit()
    this.updateCount()
  }

  removeButtonTargetConnected(button) {
    button.hidden = false
  }

  add() {
    if (this.rowTargets.length >= this.maximumValue) return

    const fragment = this.rowTemplateTarget.content.cloneNode(true)
    const input = fragment.querySelector("input")
    this.listTarget.append(fragment)
    this.updateLimit()
    input.focus()
  }

  remove(event) {
    const row = event.currentTarget.closest('[data-format-choices-target="row"]')
    const adjacentRow = row.nextElementSibling ?? row.previousElementSibling
    row.remove()
    this.updateLimit()
    this.updateCount()
    const nextFocus = adjacentRow?.querySelector("input") ?? this.addButtonTarget
    nextFocus.focus()
  }

  updateLimit() {
    this.addButtonTarget.disabled = this.rowTargets.length >= this.maximumValue
  }

  updateCount() {
    const count = this.rowTargets.filter((row) => row.querySelector("input").value.trim()).length
    this.countTarget.textContent = `(${count})`
  }
}
