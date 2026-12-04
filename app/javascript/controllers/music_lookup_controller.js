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

const vinylFields = {
  release_date: "item[field_values][release_date]",
  pressing: "item[field_values][pressing]",
  disc_count: "item[field_values][disc_count]",
  playback_speed: "item[field_values][playback_speed]",
  edition: "item[field_values][edition]",
  genres: "item[field_values][genres]",
  styles: "item[field_values][styles]",
  musicbrainz_release_id: "item[musicbrainz_release_id]"
}

const formatField = "item[format]"
const discogsReleaseField = "item[discogs_release_id]"

export default class extends Controller {
  static targets = ["searchButton", "coverButton", "status", "options", "overwrite", "results", "tracklistButton",
    "moreButton", "discogsAttribution", "discogsDetailsButton", "coverArtMbid", "coverArtPreview", "coverArtSettings", "coverArtLookup",
    "coverArtPublication", "publicCoverArt"]
  static values = { url: String, newItem: Boolean, collectionId: String, vinyl: Boolean }

  connect() {
    this.form = this.element.closest("form") ?? this.element.querySelector("form")
    if (this.form) {
      for (const button of this.searchButtonTargets) button.hidden = false
      if (this.hasCoverButtonTarget) this.coverButtonTarget.hidden = false
      this.updateDiscogsDetails()
    }
  }

  disconnect() {
    this.request?.abort()
  }

  search(event) {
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
    const discogs = event.params.provider === "discogs"
    if (discogs) query.provider = "discogs"
    query.collection_id = this.collectionIdValue
    this.searchTerms = query
    const name = discogs ? "Discogs" : "MusicBrainz"
    return this.lookup(query, event.currentTarget, `Searching ${name}…`, payload => this.showResults(payload))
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
    body.append("music_lookup[collection_id]", this.collectionIdValue)
    if (file) body.append("music_lookup[cover]", file, "cover-photo")
    else body.append("music_lookup[item_id]", itemId)
    const format = this.lookupFormat()
    if (format) body.append("music_lookup[format]", format)
    return this.lookup(body, this.coverButtonTarget, "Reading cover text and searching MusicBrainz…", payload => {
      this.showResults(payload, { emptyMessage: "No releases matched the cover text. Try a closer photo or search by title or artist." })
    })
  }

  moreDiscogs(event) {
    if (this.request || !this.nextDiscogsPage) return

    const query = { ...this.searchTerms, page: this.nextDiscogsPage }
    return this.lookup(query, event.currentTarget, "Loading more Discogs releases…", payload => this.showResults(payload, { append: true }))
  }

  clearResults() {
    this.resultsTarget.replaceChildren()
    this.resultsTarget.hidden = true
    this.optionsTarget.hidden = true
    this.tracklistButtonTarget.hidden = true
    this.selectedRelease = null
    this.searchTerms = {}
    this.seenReleases = new Set()
    this.nextDiscogsPage = null
    if (this.hasMoreButtonTarget) this.moreButtonTarget.hidden = true
    if (this.hasDiscogsAttributionTarget) this.discogsAttributionTarget.hidden = true
    this.overwriteTarget.checked = false
    this.updateDiscogsDetails()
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

  loadDiscogsDetails() {
    const id = this.discogsReleaseId()
    if (this.request || !id) return

    return this.lookup({ provider: "discogs", discogs_release_id: id, collection_id: this.collectionIdValue },
      this.discogsDetailsButtonTarget, "Loading Discogs pressing details…", ({ release }) => {
        if (this.discogsReleaseId() !== id) return

        const changed = this.fillRelease(release, "discogs", true)
        if (this.hasDiscogsAttributionTarget) {
          this.discogsAttributionTarget.href = release.source_url
          this.discogsAttributionTarget.hidden = false
        }
        this.overwriteTarget.checked = false
        this.statusTarget.textContent = changed
          ? "Discogs pressing details added. Review the item and save when ready."
          : "The available Discogs details are already filled in or your existing values were kept."
      })
  }

  discogsReleaseId() {
    const id = this.form.elements.namedItem(discogsReleaseField)?.value.trim()
    if (/^[1-9][0-9]{0,19}$/.test(id ?? "")) return id
  }

  updateDiscogsDetails() {
    if (!this.hasDiscogsDetailsButtonTarget) return

    const available = Boolean(this.discogsReleaseId())
    this.discogsDetailsButtonTarget.hidden = !available
    this.optionsTarget.hidden = !available && this.resultsTarget.children.length === 0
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

      const options = {
        method: "POST",
        signal: request.signal,
        headers,
        body: isUpload ? query : JSON.stringify({ music_lookup: query })
      }
      let response = await fetch(this.urlValue, options)
      if (response.status === 429 && !isUpload && query.provider === "discogs") {
        this.statusTarget.textContent = "Discogs is busy. Retrying…"
        const delay = Math.min(5, Math.max(1, Number(response.headers.get("Retry-After")) || 2))
        await new Promise(resolve => setTimeout(resolve, delay * 1000))
        if (request.signal.aborted) return

        response = await fetch(this.urlValue, options)
      }
      const payload = await response.json()
      if (request.signal.aborted) return
      if (response.ok) {
        onSuccess(payload)
      } else {
        this.statusTarget.textContent = payload.error ?? "Release lookup is unavailable."
      }
    } catch {
      if (!request.signal.aborted) {
        this.statusTarget.textContent = "Release lookup is unavailable. You can enter the details manually."
      }
    } finally {
      if (this.request === request) {
        this.request = null
        button.disabled = false
      }
    }
  }

  showResults({ releases, more, next_page: nextPage, provider = "musicbrainz" }, {
    append = false, emptyMessage = "No releases found. Try a different search or enter the details manually."
  } = {}) {
    this.nextDiscogsPage = provider === "discogs" ? nextPage : null
    if (this.hasMoreButtonTarget) this.moreButtonTarget.hidden = !this.nextDiscogsPage

    const rows = []
    for (const release of releases) {
      if (this.seenReleases.has(release.id)) continue

      this.seenReleases.add(release.id)
      rows.push(this.releaseRow(release, provider))
    }
    if (append) this.resultsTarget.append(...rows)
    else this.resultsTarget.replaceChildren(...rows)

    const count = this.resultsTarget.children.length
    if (this.hasDiscogsAttributionTarget) {
      this.discogsAttributionTarget.hidden = provider !== "discogs" || count === 0
      if (!this.discogsAttributionTarget.hidden) {
        const url = new URL("https://www.discogs.com/search/")
        const { title, creator, catalog_number, barcode } = this.searchTerms
        url.search = new URLSearchParams({ q: [creator, title, catalog_number, barcode].filter(Boolean).join(" "), type: "release" })
        this.discogsAttributionTarget.href = url.href
      }
    }
    if (count === 0) {
      if (this.nextDiscogsPage) emptyMessage = "No matching releases on this page. Select More releases to keep looking."
      this.statusTarget.textContent = emptyMessage
      return
    }

    this.resultsTarget.hidden = false
    this.optionsTarget.hidden = false
    const found = `${count} matching ${count === 1 ? "release" : "releases"}.`
    const next = this.nextDiscogsPage ? "More releases are available." : "Refine the search to see others."
    this.statusTarget.textContent = more ? `${found} ${next}` : found
  }

  releaseRow(release, provider) {
    const row = document.createElement("li")
    const summary = document.createElement("div")
    summary.className = "lookup-release-summary"
    const details = document.createElement("div")
    details.className = "lookup-release-details"
    summary.append(details)
    const title = document.createElement("a")
    title.textContent = release.title
    title.href = release.source_url
    title.target = "_blank"
    title.rel = "noopener noreferrer"
    details.append(title)

    const description = document.createElement("p")
    description.textContent = [
      release.creator, release.format, release.date, release.country,
      release.label, release.catalog_number, release.barcode, release.disambiguation,
      provider === "discogs" ? `Discogs #${release.id}` : null,
      release.copies > 0 ? `${release.copies} ${release.copies === 1 ? "copy" : "copies"} in this collection` : null
    ].filter(Boolean).join(" · ")
    details.append(description)

    if (provider === "discogs") {
      summary.classList.add("lookup-release-summary-with-thumbnail")
      if (release.thumbnail_url) {
        const thumbnail = document.createElement("img")
        Object.assign(thumbnail, {
          className: "lookup-release-thumbnail", alt: "", width: 56, height: 56,
          decoding: "async", loading: "lazy", referrerPolicy: "no-referrer"
        })
        thumbnail.dataset.turboTemporary = ""
        thumbnail.addEventListener("error", () => thumbnail.remove(), { once: true })
        thumbnail.src = release.thumbnail_url
        summary.prepend(thumbnail)
      }
    }

    const apply = document.createElement("button")
    apply.type = "button"
    apply.className = "button button-secondary"
    apply.textContent = "Use this release"
    if (this.newItemValue && release.copies > 0) apply.textContent = "Add another copy"
    apply.setAttribute("aria-label", `${apply.textContent}: ${release.title}${description.textContent ? `, ${description.textContent}` : ""}`)
    apply.addEventListener("click", () => this.applyRelease(release, provider, apply))
    row.append(summary, apply)
    return row
  }

  applyRelease(release, provider, button) {
    if (this.request) return

    const discogsId = this.form.elements.namedItem(discogsReleaseField)
    if (this.hasCoverArtMbidTarget && this.coverArtMbidTarget.value) {
      const currentId = provider === "discogs" ? discogsId?.value : this.coverArtMbidTarget.value
      if (currentId !== release.id) this.setCoverArt(null, null)
    }

    let changed = this.fillRelease(release, provider)
    if (provider === "discogs") {
      if (discogsId && discogsId.value !== release.id) {
        this.fillField(discogsId, release.id)
        changed = true
      }
    }
    this.selectedRelease = provider === "musicbrainz" ? release.id : null
    this.tracklistButtonTarget.hidden = !this.selectedRelease || !this.form.elements.namedItem("item[tracklist]")
    this.overwriteTarget.checked = false
    const message = changed
      ? "Release details added. Review the item and save when ready."
      : "The matching fields are already filled in."
    this.statusTarget.textContent = message
    if (this.hasCoverArtSettingsTarget && !this.hasUploadedFront()) {
      return this.lookupCoverArt(provider, release.id, button, message)
    }
  }

  fillRelease(release, provider, exactDiscogs = false) {
    const vinyl = this.vinylValue
    const discogs = provider === "discogs"
    const inputNames = vinyl && (!discogs || exactDiscogs) ? { ...fields, ...vinylFields } : { ...fields }
    if (exactDiscogs) inputNames.tracklist = "item[tracklist]"
    const values = {
      ...release,
      release_date: release.date,
      pressing: release.format,
      edition: release.edition ?? release.disambiguation,
      musicbrainz_release_id: discogs ? null : release.id
    }
    let changed = this.applyFormat(release.catalog_format)
    for (const [key, name] of Object.entries(inputNames)) {
      if (key === "source_url" && (discogs || vinyl)) continue

      const value = values[key]
      const input = this.form.elements.namedItem(name)
      if (typeof value !== "string" || !value || !input || input.disabled || input.readOnly || input.value === value) continue
      const searchedText = this.newItemValue && ["title", "creator"].includes(key) && input.value.trim() === this.searchTerms[key]
      if (input.value.trim() && !searchedText && !this.overwriteTarget.checked) continue
      if (input.maxLength >= 0 && value.length > input.maxLength) continue
      if (input.options && !Array.from(input.options).some(option => option.value === value)) continue

      this.fillField(input, value)
      changed = true
    }
    return changed
  }

  findSavedCover(event) {
    if (this.request || this.hasUploadedFront()) return

    const id = this.form.elements.namedItem(discogsReleaseField)?.value.trim()
    if (id) return this.lookupCoverArt("discogs", id, event.currentTarget, "")
  }

  removeOnlineCover() {
    if (!this.request) this.setCoverArt(null, null)
  }

  lookupCoverArt(provider, id, button, message) {
    return this.lookup({ [`artwork_${provider}_id`]: id }, button, "Checking for cover art…", payload => {
      this.setCoverArt(payload.cover_art_mbid, payload.cover_art_url)
      const status = payload.cover_art_mbid ? "Online cover found." : "No online cover was found for this release."
      this.statusTarget.textContent = [message, status].filter(Boolean).join(" ")
    })
  }

  hasUploadedFront() {
    const photos = this.form.elements.namedItem("item[cover]")?.files
    const removing = this.form.querySelector('input[name="item[remove_cover]"]:checked')
    return Boolean(photos?.length || (this.coverArtSettingsTarget.dataset.localFront === "true" && !removing))
  }

  setCoverArt(mbid, url) {
    const input = this.coverArtMbidTarget
    const value = mbid ?? ""
    if (input.value !== value && this.hasPublicCoverArtTarget) this.publicCoverArtTarget.checked = false
    this.fillField(input, value)
    this.coverArtSettingsTarget.dataset.coverArtUrl = url ?? ""
    this.updateCoverArtPreview()
  }

  updateCoverArtPreview(event) {
    if (event?.target.name === discogsReleaseField) this.updateDiscogsDetails()
    if (!this.hasCoverArtSettingsTarget) return
    if (event?.target.name === discogsReleaseField && this.coverArtMbidTarget.value) this.setCoverArt(null, null)

    const mbid = this.coverArtMbidTarget.value
    const id = this.form.elements.namedItem(discogsReleaseField)?.value.trim()
    const uploaded = this.hasUploadedFront()
    const canFind = !uploaded && this.coverArtSettingsTarget.dataset.canMatchDiscogs === "true" && /^[1-9][0-9]{0,19}$/.test(id ?? "")
    this.coverArtSettingsTarget.hidden = !mbid && !canFind
    this.coverArtLookupTarget.hidden = Boolean(mbid) || !canFind
    this.coverArtPublicationTarget.hidden = !mbid
    const image = this.coverArtPreviewTarget
    const url = this.coverArtSettingsTarget.dataset.coverArtUrl
    image.hidden = !url || uploaded
    if (image.hidden) image.removeAttribute("src")
    else if (image.getAttribute("src") !== url) image.setAttribute("src", url)
  }

  applyFormat(value) {
    const select = this.form.elements.namedItem(formatField)
    if (!value || !select?.options || select.disabled) return false
    if (select.value === value || (select.value && !this.overwriteTarget.checked)) return false
    if (!Array.from(select.options).some(option => option.value === value)) return false

    this.fillField(select, value)
    return true
  }

  fillField(input, value) {
    input.value = value
    input.dispatchEvent(new Event("input", { bubbles: true }))
    input.dispatchEvent(new Event("change", { bubbles: true }))
  }
}
