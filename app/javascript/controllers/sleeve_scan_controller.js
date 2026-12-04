import { Controller } from "@hotwired/stimulus"

const CAPTURE_SIZE = { width: { ideal: 1920 }, height: { ideal: 1440 }, aspectRatio: { ideal: 4 / 3 } }
const SHORTCUTS = { KeyF: "front", KeyB: "back" }

export default class extends Controller {
  static values = { itemsUrl: String }
  static targets = [
    "count", "camera", "video", "guide", "cameraPlaceholder", "start", "deviceField", "device", "stop", "cameraStatus", "capture",
    "captureStatus", "saved", "lookup", "query", "formatFilter", "missing", "resultsStatus", "results", "more",
    "selected", "recordTitle", "recordDetails", "recordPhotos", "edit", "changeRecord",
    "form", "review", "newFields", "newTitle", "newFormat", "side", "clear", "replaceField", "replace", "saveButton", "saveStatus"
  ]

  connect() {
    this.matches = new Map()
    this.selections = new Map()
    this.savedRecords = new Set()
    this.active = true
    this.updateControls()
    this.search()
  }

  disconnect() {
    this.active = false
    this.releaseCamera()
    clearTimeout(this.searchTimer)
    this.searchRequest?.abort()
  }

  async startCamera() {
    const media = navigator.mediaDevices
    if (!media?.getUserMedia) {
      this.cameraStatusTarget.textContent = "Camera access requires HTTPS or localhost. You can still choose image files."
      return
    }

    this.releaseCamera()
    const camera = {}
    const deviceId = this.deviceTarget.value
    this.liveCamera = camera
    this.cameraStatusTarget.textContent = "Opening the camera…"
    this.updateControls()

    try {
      const video = deviceId ? { ...CAPTURE_SIZE, deviceId: { exact: deviceId } } : CAPTURE_SIZE
      const stream = await media.getUserMedia({ video, audio: false })
      if (this.liveCamera !== camera) {
        for (const track of stream.getTracks()) track.stop()
        return
      }

      camera.stream = stream
      const track = stream.getVideoTracks()[0]
      track.addEventListener("ended", () => {
        if (this.liveCamera !== camera) return

        this.stopCamera()
        this.cameraStatusTarget.textContent = "The camera disconnected. Reconnect it and choose Use camera."
      })
      this.videoTarget.hidden = false
      this.cameraPlaceholderTarget.hidden = true
      this.videoTarget.srcObject = stream
      await this.videoTarget.play()
      if (this.liveCamera !== camera) return

      this.frameReady()
      await this.listCameras(media, track, camera)
    } catch (error) {
      if (this.liveCamera !== camera) return

      this.stopCamera()
      this.cameraStatusTarget.textContent = cameraError(error)
    }
  }

  async listCameras(media, track, camera) {
    try {
      const devices = (await media.enumerateDevices()).filter(device => device.kind === "videoinput" && device.deviceId)
      if (this.liveCamera !== camera || devices.length === 0) return

      this.deviceTarget.replaceChildren(...devices.map((device, index) =>
        new Option(device.label || `Camera ${index + 1}`, device.deviceId)
      ))
      const activeId = track.getSettings().deviceId
      if (devices.some(device => device.deviceId === activeId)) this.deviceTarget.value = activeId
      this.deviceFieldTarget.hidden = false
    } catch {
      // Some browsers can open the default camera without exposing the device list.
    }
  }

  frameReady() {
    const { videoWidth, videoHeight, readyState } = this.videoTarget
    const camera = this.liveCamera
    if (!camera?.stream || !videoWidth || !videoHeight || readyState < 2) return

    camera.ready = true
    this.cameraTarget.style.setProperty("--camera-ratio", videoWidth / videoHeight)
    this.cameraTarget.toggleAttribute("data-portrait", videoHeight > videoWidth)
    this.videoTarget.hidden = false
    this.guideTarget.hidden = false
    this.cameraPlaceholderTarget.hidden = true
    this.cameraStatusTarget.textContent = `${videoWidth} × ${videoHeight}`
    this.updateControls()
  }

  stopCamera() {
    this.releaseCamera()
    this.deviceTarget.value = ""
    this.deviceFieldTarget.hidden = true
    this.cameraStatusTarget.textContent = ""
    this.updateControls()
  }

  releaseCamera() {
    const camera = this.liveCamera
    this.liveCamera = null
    for (const track of camera?.stream?.getTracks() || []) track.stop()
    this.videoTarget.srcObject = null
    this.videoTarget.hidden = true
    this.guideTarget.hidden = true
    this.cameraPlaceholderTarget.hidden = false
    this.cameraTarget.style.removeProperty("--camera-ratio")
    this.cameraTarget.removeAttribute("data-portrait")
  }

  async capture(event) {
    const side = event.currentTarget.dataset.side
    const editor = this.editorFor(side)
    if (!editor || event.currentTarget.disabled || this.capturing || this.saving) return

    this.capturing = true
    this.updateControls()
    this.captureStatusTarget.textContent = `Processing ${side} scan…`

    try {
      const image = await captureFrame(this.videoTarget, side)
      if (!this.active) return

      await editor.loadCapturedPhoto(image)
    } catch {
      this.saveStatusTarget.textContent = "The camera frame could not be captured. Try again or choose an image file."
    } finally {
      this.capturing = false
      if (this.active) this.updateControls()
    }
  }

  queueSearch() {
    clearTimeout(this.searchTimer)
    this.searchRequest?.abort()
    this.resultsTarget.replaceChildren()
    this.moreTarget.hidden = true
    this.searchTimer = setTimeout(() => this.search(), 220)
  }

  search() {
    clearTimeout(this.searchTimer)
    this.page = 1
    this.matches.clear()
    this.resultsTarget.replaceChildren()
    return this.fetchMatches()
  }

  loadMore() {
    return this.fetchMatches(this.page + 1)
  }

  async fetchMatches(page = 1) {
    this.searchRequest?.abort()
    const request = new AbortController()
    this.searchRequest = request
    this.resultsStatusTarget.textContent = "Finding records…"
    this.moreTarget.disabled = true
    const url = new URL(this.itemsUrlValue, window.location.href)
    url.search = new URLSearchParams({
      q: this.queryTarget.value, format_filter: this.formatFilterTarget.value,
      missing: this.missingTarget.checked ? "1" : "0", page
    })

    try {
      const response = await fetch(url, { signal: request.signal, headers: { Accept: "application/json" } })
      const { items, more } = await scannerResponse(response)
      if (request.signal.aborted) return

      this.page = page
      for (const item of items) {
        const id = String(item.id)
        if (this.matches.has(id)) continue

        this.matches.set(id, item)
        this.resultsTarget.append(matchRow(item))
      }
      this.moreTarget.hidden = !more
      this.resultsStatusTarget.textContent = this.matches.size ? "" : "No matching records."
    } catch (error) {
      if (!request.signal.aborted) this.resultsStatusTarget.textContent = error.message || "Records could not be loaded."
    } finally {
      if (!request.signal.aborted) this.moreTarget.disabled = false
    }
  }

  selectRecord(event) {
    const id = event.target.closest("button[data-item-id]")?.dataset.itemId
    const item = this.matches.get(id)
    if (!item) return

    this.setRecord(item)
    this.changeRecordTarget.focus()
  }

  addRecord() {
    this.scanId = newScanId()
    this.setRecord(null)
    this.newFormatTarget.value = this.formatFilterTarget.value
    this.newTitleTarget.focus()
  }

  setRecord(item) {
    const adding = Boolean(!item && this.scanId)
    const isSelected = Boolean(item || adding)
    this.item = item
    this.adding = adding
    this.lookupTarget.hidden = isSelected
    this.selectedTarget.hidden = !isSelected
    this.reviewTarget.hidden = !isSelected
    this.newFieldsTarget.hidden = !adding
    this.newFieldsTarget.disabled = !adding
    this.recordTitleTarget.textContent = item?.title || "New record"
    this.recordDetailsTarget.textContent = item ? recordDetails(item) : ""
    this.recordPhotosTarget.textContent = item ? photoDetails(item) : ""
    this.editTarget.hidden = !item
    if (item) this.editTarget.href = item.edit_url
    else this.editTarget.removeAttribute("href")
    this.updateControls()
  }

  changeRecord() {
    if (this.capturing || this.saving || !this.canDiscard()) return

    this.resetRecord()
  }

  resetRecord() {
    for (const side of this.sideTargets) this.editorFor(side.dataset.side)?.clearPhoto()
    this.selections.clear()
    this.formTarget.reset()
    this.scanId = null
    this.saveStatusTarget.textContent = ""
    this.setRecord(null)
    this.queryTarget.focus()
  }

  editorFor(side) {
    const panel = this.sideTargets.find(target => target.dataset.side === side)
    const element = panel?.querySelector("[data-controller~='cover']")
    return element && this.application.getControllerForElementAndIdentifier(element, "cover")
  }

  selectionChanged(event) {
    const side = event.target.closest("[data-side]")?.dataset.side
    if (!side) return

    this.selections.set(side, event.detail)
    this.updateControls()
  }

  clearSide(event) {
    this.editorFor(event.currentTarget.dataset.side)?.clearPhoto()
  }

  updateControls() {
    const busy = Boolean(this.saving || this.capturing)
    const choosing = Boolean(this.item || this.adding)
    const cameraReady = this.liveCamera?.ready
    const hasSelection = [...this.selections.values()].some(selection => selection.selected)
    const needsReview = [...this.selections.values()].some(selection => selection.pending)
    if (!this.capturing) {
      this.captureStatusTarget.textContent = this.sideTargets.map(({ dataset: { side } }) => {
        const selection = this.selections.get(side)
        const label = side === "front" ? "Front" : "Back"
        if (selection?.selected) return `${label} ready`
        return selection?.pending ? `${label} needs review` : ""
      }).filter(Boolean).join(" · ")
    }
    this.reviewTarget.disabled = !choosing || busy
    this.startTarget.hidden = Boolean(this.liveCamera)
    this.stopTarget.hidden = !this.liveCamera
    this.stopTarget.disabled = busy
    this.deviceTarget.disabled = busy || !cameraReady
    this.changeRecordTarget.disabled = busy
    for (const button of this.captureTargets) button.disabled = !cameraReady || !choosing || busy
    for (const button of this.clearTargets) {
      const selection = this.selections.get(button.dataset.side)
      button.hidden = !selection?.selected && !selection?.pending
    }
    let needsReplacementApproval = false
    for (const [index, checkbox] of this.replaceTargets.entries()) {
      const replacing = Boolean(this.item?.[checkbox.value] && this.selections.get(checkbox.value)?.selected)
      this.replaceFieldTargets[index].hidden = !replacing
      checkbox.disabled = !replacing
      if (!replacing) checkbox.checked = false
      if (replacing && !checkbox.checked) needsReplacementApproval = true
    }
    this.saveButtonTarget.disabled = busy || !choosing || !hasSelection || needsReview || needsReplacementApproval
  }

  async save(event) {
    event.preventDefault()
    if (this.saveButtonTarget.disabled) return

    const body = new FormData(this.formTarget)
    for (const name of ["item[cover]", "item[back_cover]"]) {
      if (!body.get(name)?.size) body.delete(name)
    }
    if (this.item) body.set("item_id", this.item.id)
    else body.set("scan_id", this.scanId)
    this.saving = true
    this.updateControls()
    this.saveStatusTarget.textContent = "Saving scans…"

    try {
      const response = await fetch(this.formTarget.action, {
        method: this.adding ? "POST" : "PATCH", body,
        headers: { Accept: "application/json", "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]').content }
      })
      const { item, replayed } = await scannerResponse(response)
      if (!this.active) return

      this.savedTarget.textContent = replayed ? `The first save for ${item.title} already succeeded.` : `Saved scans for ${item.title}.`
      this.savedRecords.add(item.id)
      const count = this.savedRecords.size
      this.countTarget.textContent = `${count} ${count === 1 ? "record" : "records"} saved this session`
      this.countTarget.hidden = false
      this.queryTarget.value = ""
      this.resetRecord()
      this.search()
    } catch (error) {
      if (!this.active) return

      if (error.item) {
        for (const checkbox of this.replaceTargets) checkbox.checked = false
        this.setRecord(error.item)
      }
      this.saveStatusTarget.textContent = error instanceof TypeError
        ? "Couldn’t reach Cabinet. Your scans are ready to retry."
        : error.message || "The scans could not be saved. Try again."
    } finally {
      this.saving = false
      if (this.active) this.updateControls()
    }
  }

  shortcut(event) {
    if (event.defaultPrevented || event.repeat || !event.altKey || !event.shiftKey || event.metaKey || event.ctrlKey) return
    if (event.target.closest?.("input, textarea, select, [contenteditable]")) return

    const side = SHORTCUTS[event.code]
    const button = side ? this.captureTargets.find(target => target.dataset.side === side) :
      event.code === "KeyS" ? this.saveButtonTarget : null
    if (!button || button.disabled) return

    event.preventDefault()
    button.click()
  }

  hasDraft() {
    return this.capturing || this.saving || [...this.selections.values()].some(selection => selection.selected || selection.pending)
  }

  canDiscard() {
    return !this.hasDraft() || window.confirm("Discard the unsaved scans for this record?")
  }

  confirmNavigation(event) {
    if (!this.canDiscard()) event.preventDefault()
  }

  beforeUnload(event) {
    if (!this.hasDraft()) return

    event.preventDefault()
    event.returnValue = ""
  }
}

function recordDetails(item) {
  return [
    item.creator, item.format, item.year, item.catalog_number,
    item.barcode && `Barcode ${item.barcode}`, item.discogs_release_id && `Discogs ${item.discogs_release_id}`
  ].filter(Boolean).join(" · ")
}

function photoDetails({ front, back }) {
  return [front ? "Front saved" : "Front missing", back ? "Back saved" : "Back missing"].join(" · ")
}

function matchRow(item) {
  const row = document.createElement("li")
  const button = document.createElement("button")
  button.type = "button"
  button.className = "button sleeve-scan-match"
  button.dataset.itemId = item.id
  const title = document.createElement("strong")
  title.textContent = item.title
  const details = document.createElement("span")
  details.textContent = [recordDetails(item), photoDetails(item)].filter(Boolean).join(" · ")
  button.append(title, details)
  row.append(button)
  return row
}

async function scannerResponse(response) {
  if (response.redirected || !response.headers.get("content-type")?.includes("application/json")) {
    throw new Error(response.redirected ? "Your Cabinet session has ended. Sign in again to continue." : "Cabinet could not complete the request.")
  }

  const payload = await response.json()
  if (!response.ok) throw Object.assign(new Error(payload.error || "Cabinet could not complete the request."), { item: payload.item })

  return payload
}

function captureFrame(video, side) {
  const canvas = document.createElement("canvas")
  canvas.width = video.videoWidth
  canvas.height = video.videoHeight
  canvas.getContext("2d").drawImage(video, 0, 0)
  return new Promise((resolve, reject) => {
    canvas.toBlob(blob => {
      if (blob) resolve(new File([blob], `${side}-sleeve.jpg`, { type: blob.type }))
      else reject(new Error("JPEG could not be encoded"))
    }, "image/jpeg", 0.97)
  })
}

function newScanId() {
  if (crypto.randomUUID) return crypto.randomUUID()

  const bytes = crypto.getRandomValues(new Uint8Array(16))
  bytes[6] = (bytes[6] & 0x0f) | 0x40
  bytes[8] = (bytes[8] & 0x3f) | 0x80
  const hex = Array.from(bytes, byte => byte.toString(16).padStart(2, "0")).join("")
  return [hex.slice(0, 8), hex.slice(8, 12), hex.slice(12, 16), hex.slice(16, 20), hex.slice(20)].join("-")
}

function cameraError(error) {
  switch (error.name) {
    case "NotAllowedError":
      return "Allow camera access for Cabinet in your browser and macOS, then try again."
    case "NotFoundError":
    case "OverconstrainedError":
      return "Camera unavailable. Check that the iPhone is connected and try again."
    default:
      return "The camera could not start. Close other apps using it and try again."
  }
}
