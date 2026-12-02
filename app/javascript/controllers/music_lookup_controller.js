import { Controller } from "@hotwired/stimulus"

const fields = {
  title: "item[title]",
  creator: "item[creator]",
  year: "item[year]",
  barcode: "item[barcode]",
  source_url: "item[source_url]",
  catalog_number: "item[field_values][catalog_number]",
  label: "item[field_values][label]",
  country: "item[field_values][country]"
}

const formatField = "item[format]"
const customFormatField = "item[custom_format]"
const customFormatValue = "__custom__"

export default class extends Controller {
  static targets = ["searchButton", "coverButton", "status", "options", "overwrite", "results", "tracklistButton"]
  static values = { url: String }

  connect() {
    this.form = this.element.closest("form") ?? this.element.querySelector("form")
    if (this.hasSearchButtonTarget && this.form) {
      this.searchButtonTarget.hidden = false
      this.coverButtonTarget.hidden = false
    }
  }

  disconnect() {
    this.request?.abort()
  }

  search() {
    if (this.request) return

    const query = {}
    for (const field of ["title", "creator", "catalog_number", "barcode"]) {
      const value = this.form.elements.namedItem(fields[field])?.value.trim()
      if (value) query[field] = value
    }

    this.clearResults()
    if (Object.keys(query).length === 0) {
      this.statusTarget.textContent = "Enter a title, artist, catalog number, or barcode to search."
      return
    }

    const format = this.lookupFormat()
    if (format) query.format = format
    return this.lookup(query, this.searchButtonTarget, "Searching MusicBrainz…", payload => this.showResults(payload))
  }

  searchCover() {
    if (this.request) return

    const file = this.form.elements.namedItem("item[cover]")?.files[0]
    const removing = this.form.querySelector('input[name="item[remove_cover]"]:checked')
    const itemId = removing ? null : this.coverButtonTarget.dataset.coverItemId
    if (!file && !itemId) {
      this.statusTarget.textContent = "Choose or take a front-cover photo first."
      return
    }

    this.clearResults()
    const body = new FormData()
    if (file) body.append("music_lookup[cover]", file, "cover-photo")
    else body.append("music_lookup[item_id]", itemId)
    const format = this.lookupFormat()
    if (format) body.append("music_lookup[format]", format)
    return this.lookup(body, this.coverButtonTarget, "Reading cover text and searching MusicBrainz…", payload => {
      this.showResults(payload, "No releases matched the cover text. Try a closer photo or search by title or artist.")
    })
  }

  clearResults() {
    this.resultsTarget.replaceChildren()
    this.resultsTarget.hidden = true
    this.optionsTarget.hidden = true
    this.tracklistButtonTarget.hidden = true
    this.selectedRelease = null
    this.overwriteTarget.checked = false
  }

  lookupFormat() {
    const select = this.form.elements.namedItem(formatField)
    if (select?.selectedOptions?.[0]?.dataset.musicbrainzFormats) return select.value
  }

  loadTracklist() {
    if (this.request || !this.selectedRelease) return

    const releaseId = this.selectedRelease
    const input = this.form.elements.namedItem("item[tracklist]")
    const startingValue = input.value
    if (startingValue.trim() && !this.overwriteTarget.checked) {
      this.statusTarget.textContent = "Enable replacement to load a tracklist over the existing one."
      return
    }

    return this.lookup({ release_id: releaseId }, this.tracklistButtonTarget, "Loading tracklist…", ({ tracklist }) => {
      if (this.selectedRelease !== releaseId) return
      if (!tracklist) {
        this.statusTarget.textContent = "MusicBrainz has no tracklist for this release."
        return
      }
      if (input.value !== startingValue || (input.maxLength >= 0 && tracklist.length > input.maxLength)) {
        this.statusTarget.textContent = "Open the MusicBrainz release to copy the tracklist manually."
        return
      }
      this.fillField(input, tracklist)
      this.overwriteTarget.checked = false
      this.statusTarget.textContent = "Tracklist added. Review the item and save when ready."
    })
  }

  async lookup(query, button, message, onSuccess) {
    const request = new AbortController()
    this.request = request
    button.disabled = true
    this.statusTarget.textContent = message
    try {
      const isUpload = query instanceof FormData
      const headers = {
        Accept: "application/json",
        "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content ?? ""
      }
      if (!isUpload) headers["Content-Type"] = "application/json"

      const response = await fetch(this.urlValue, {
        method: "POST",
        signal: request.signal,
        headers,
        body: isUpload ? query : JSON.stringify({ music_lookup: query })
      })
      const payload = await response.json()
      if (request.signal.aborted) return
      if (response.ok) {
        onSuccess(payload)
      } else {
        this.statusTarget.textContent = payload.error ?? "MusicBrainz lookup is unavailable."
      }
    } catch {
      if (!request.signal.aborted) {
        this.statusTarget.textContent = "MusicBrainz lookup is unavailable. You can enter the details manually."
      }
    } finally {
      if (this.request === request) {
        this.request = null
        button.disabled = false
      }
    }
  }

  showResults({ releases, more }, emptyMessage = "No releases found. Try a different search or enter the details manually.") {
    if (releases.length === 0) {
      this.statusTarget.textContent = emptyMessage
      return
    }

    this.resultsTarget.replaceChildren(...releases.map(release => this.releaseRow(release)))
    this.resultsTarget.hidden = false
    this.optionsTarget.hidden = false
    this.statusTarget.textContent = more
      ? `Showing ${releases.length} matching releases. Refine the search to see others.`
      : `${releases.length} matching ${releases.length === 1 ? "release" : "releases"}.`
  }

  releaseRow(release) {
    const row = document.createElement("li")
    const details = document.createElement("div")
    const title = document.createElement("a")
    title.textContent = release.title
    title.href = release.source_url
    title.target = "_blank"
    title.rel = "noopener noreferrer"
    details.append(title)

    const description = document.createElement("p")
    description.textContent = [
      release.creator, release.format, release.date, release.country,
      release.label, release.catalog_number, release.barcode, release.disambiguation
    ].filter(Boolean).join(" · ")
    details.append(description)

    const apply = document.createElement("button")
    apply.type = "button"
    apply.className = "button button-secondary"
    apply.textContent = "Use release"
    apply.setAttribute("aria-label", `Use ${release.title}${description.textContent ? `, ${description.textContent}` : ""}`)
    apply.addEventListener("click", () => this.applyRelease(release))
    row.append(details, apply)
    return row
  }

  applyRelease(release) {
    let changed = this.applyFormat(release.format)
    for (const [key, name] of Object.entries(fields)) {
      const value = release[key]
      const input = this.form.elements.namedItem(name)
      if (!value || !input || input.disabled || input.readOnly || input.value === value) continue
      if (input.value.trim() && !this.overwriteTarget.checked) continue
      if (input.maxLength >= 0 && value.length > input.maxLength) continue

      this.fillField(input, value)
      changed = true
    }
    this.selectedRelease = release.id
    this.tracklistButtonTarget.hidden = !this.form.elements.namedItem("item[tracklist]")
    this.overwriteTarget.checked = false
    this.statusTarget.textContent = changed
      ? "Release details added. Review the item and save when ready."
      : "The matching fields are already filled in."
  }

  applyFormat(value) {
    const select = this.form.elements.namedItem(formatField)
    if (!value || !select?.options || select.disabled) return false

    const custom = this.form.elements.namedItem(customFormatField)
    const current = select.value === customFormatValue ? custom?.value.trim() : select.value
    if (current && !this.overwriteTarget.checked) return false

    const name = value.trim().toLowerCase()
    const option = Array.from(select.options).find(option => {
      const aliases = JSON.parse(option.dataset.musicbrainzFormats ?? "[]")
      return aliases.some(alias => alias.toLowerCase() === name)
    })
    if (option) {
      if (select.value === option.value) return false

      this.fillField(select, option.value)
      return true
    }

    if (!custom || custom.readOnly || (custom.maxLength >= 0 && value.length > custom.maxLength)) return false
    if (select.value === customFormatValue && custom.value === value) return false

    this.fillField(select, customFormatValue)
    this.fillField(custom, value)
    return true
  }

  fillField(input, value) {
    input.value = value
    input.dispatchEvent(new Event("input", { bubbles: true }))
    input.dispatchEvent(new Event("change", { bubbles: true }))
  }
}
