import { Controller } from "@hotwired/stimulus"

const ROW = "[data-schema-row]"

export default class extends Controller {
  static targets = ["activeList", "archivedList", "archives", "empty", "addButton", "limit", "announcement", "template"]
  static values = { nextIndex: Number, maxActive: Number, maxTotal: Number }

  connect() {
    this.addButtonTarget.hidden = false
    this.refresh()
  }

  add() {
    if (this.addButtonTarget.disabled) return

    const fragment = this.templateTarget.content.cloneNode(true)
    const index = this.nextIndexValue++
    for (const element of fragment.querySelectorAll("[id], [name], [for]")) {
      for (const attribute of ["id", "name", "for"]) {
        const value = element.getAttribute(attribute)
        if (value) element.setAttribute(attribute, value.replace("NEW_FIELD", String(index)))
      }
    }

    const row = fragment.firstElementChild
    this.activeListTarget.append(fragment)
    this.refresh()
    row.querySelector("[data-schema-label]").focus()
    this.announce("New field added.")
  }

  move(event) {
    const button = event.currentTarget
    const row = button.closest(ROW)
    const up = button.dataset.schemaMove === "up"
    const neighbor = up ? row.previousElementSibling : row.nextElementSibling
    if (!neighbor) return

    if (up) this.activeListTarget.insertBefore(row, neighbor)
    else this.activeListTarget.insertBefore(neighbor, row)

    this.refresh()
    const position = Array.from(this.activeListTarget.children).indexOf(row) + 1
    this.announce(`${fieldName(row)} moved to position ${position}.`)
    const focus = button.disabled ? row.querySelector("[data-schema-label]") : button
    focus.focus()
  }

  toggleArchive(event) {
    const button = event.currentTarget
    if (button.disabled) return

    const row = button.closest(ROW)
    const archiveFlag = row.querySelector("[data-schema-archived]")
    const archived = archiveFlag.value !== "1"
    archiveFlag.value = archived ? "1" : "0"

    const destination = archived ? this.archivedListTarget : this.activeListTarget
    destination.append(row)
    this.refresh()
    this.announce(archived ? `${fieldName(row)} moved to archived fields.` : `${fieldName(row)} restored.`)
    button.focus()
  }

  remove(event) {
    const row = event.currentTarget.closest(ROW)
    const nextRow = row.nextElementSibling || row.previousElementSibling
    const name = fieldName(row)
    row.remove()
    this.refresh()
    const focus = nextRow ? nextRow.querySelector("[data-schema-label]") : this.addButtonTarget
    focus.focus()
    this.announce(`${name} removed.`)
  }

  changeKind(event) {
    this.updateFields(event.currentTarget.closest(ROW))
  }

  rename(event) {
    this.updateLabels(event.currentTarget.closest(ROW))
  }

  refresh() {
    const active = Array.from(this.activeListTarget.children)
    const archives = Array.from(this.archivedListTarget.children)
    const activeCustomCount = active.filter(isCustom).length
    const archivedCustomCount = archives.filter(isCustom).length
    const activeFull = activeCustomCount >= this.maxActiveValue
    const totalFull = activeCustomCount + archivedCustomCount >= this.maxTotalValue

    this.emptyTarget.hidden = active.length > 0
    this.activeListTarget.hidden = active.length === 0
    this.archivesTarget.hidden = archives.length === 0
    this.addButtonTarget.disabled = activeFull || totalFull
    this.limitTarget.hidden = !this.addButtonTarget.disabled
    this.limitTarget.textContent = activeFull
      ? `Archive a field before adding another. This collection can show up to ${this.maxActiveValue} custom fields.`
      : `This collection has reached ${this.maxTotalValue} custom fields, including archives.`

    for (const [index, row] of active.entries()) {
      const up = row.querySelector('[data-schema-move="up"]')
      const down = row.querySelector('[data-schema-move="down"]')
      up.hidden = down.hidden = false
      up.disabled = index === 0
      down.disabled = index === active.length - 1
      this.updateRow(row, false)
    }

    for (const row of archives) {
      for (const button of row.querySelectorAll("[data-schema-move]")) button.hidden = true
      this.updateRow(row, true)
      row.querySelector("[data-schema-archive-button]").disabled = activeFull && isCustom(row)
    }
  }

  updateRow(row, archived) {
    row.querySelector("[data-schema-row-fields]").hidden = archived
    row.querySelector("[data-schema-summary]").hidden = !archived
    const archive = row.querySelector("[data-schema-archive-button]")
    if (archive) {
      archive.hidden = false
      archive.disabled = false
      archive.textContent = archived ? "Restore" : "Archive"
    } else {
      row.querySelector("[data-schema-remove-button]").hidden = false
    }

    this.updateFields(row)
    this.updateLabels(row)
  }

  updateFields(row) {
    const choice = row.querySelector("[data-schema-kind]").value === "choice"
    const archived = row.querySelector("[data-schema-archived]").value === "1"
    const choices = row.querySelector("[data-schema-choices]")
    row.querySelector("[data-schema-label]").required = !archived
    row.querySelector("[data-schema-options]").hidden = !choice
    choices.disabled = !choice
    choices.required = choice && !archived
  }

  updateLabels(row) {
    const name = fieldName(row)
    row.querySelector("[data-schema-summary-label]").textContent = name
    for (const button of row.querySelectorAll("[data-schema-move], [data-schema-archive-button], [data-schema-remove-button]")) {
      button.setAttribute("aria-label", `${button.textContent.trim()} ${name}`)
    }
  }

  announce(message) {
    this.announcementTarget.textContent = message
  }
}

function isCustom(row) {
  return !row.hasAttribute("data-schema-standard")
}

function fieldName(row) {
  return row.querySelector("[data-schema-label]").value.trim() || "new field"
}
