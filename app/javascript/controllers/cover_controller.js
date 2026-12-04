import { Controller } from "@hotwired/stimulus"
import { coverOutputSize, detectCover, isCoverQuadrilateral, warpCover } from "cover_geometry"

const ORIGINAL_TYPES = ["image/jpeg", "image/png", "image/webp"]
const MAX_UPLOAD_BYTES = 15 * 1024 * 1024
const MAX_PREVIEW_BYTES = 30 * 1024 * 1024
const FULL_FRAME = [[0, 0], [1, 0], [1, 1], [0, 1]]
const DIRECTIONS = { ArrowUp: [0, -1], ArrowDown: [0, 1], ArrowLeft: [-1, 0], ArrowRight: [1, 0] }

export default class extends Controller {
  static targets = [
    "file", "camera", "cameraButton", "editor", "stage", "photo", "corner", "shape", "hint",
    "adjustments", "result", "resultImage", "useButton", "previewButton", "originalButton", "status"
  ]

  static values = { autoSelect: Boolean, review: Boolean }

  initialize() {
    this.revision = 0
    this.cropRevision = 0
    this.fileRevision = 0
  }

  connect() {
    this.canReplaceFile = typeof DataTransfer === "function"
    if (this.hasCameraButtonTarget) {
      this.cameraButtonTarget.hidden = !this.canReplaceFile || !("capture" in this.cameraTarget)
    }
  }

  disconnect() {
    this.clearEditor()
  }

  beforeCache() {
    this.clearPhoto()
  }

  choosePhoto() {
    return this.loadPhoto(this.fileTarget.files[0])
  }

  openCamera() {
    this.cameraTarget.click()
  }

  capturePhoto() {
    const file = this.cameraTarget.files[0]
    if (!file) return

    this.cameraTarget.value = ""
    return this.loadCapturedPhoto(file)
  }

  async loadCapturedPhoto(file) {
    try {
      if (!this.reviewValue) this.replaceFile(file)
      await this.loadPhoto(file)
    } catch {
      this.statusTarget.textContent = "Select the photo from your photo library to upload it."
    }
  }

  clearPhoto() {
    this.fileTarget.value = ""
    if (this.hasCameraTarget) this.cameraTarget.value = ""
    this.clearEditor()
    this.notifySelection()
  }

  async loadPhoto(file) {
    this.clearEditor()
    if (!file) {
      this.notifySelection()
      return
    }

    const revision = this.revision
    const square = this.autoSelectValue
    this.shapeTarget.value = square ? "square" : "natural"
    this.originalFile = file
    this.originalUsable = ORIGINAL_TYPES.includes(file.type) && file.size <= MAX_UPLOAD_BYTES
    if (this.reviewValue) {
      this.fileTarget.value = ""
      this.setSelectionStatus("Review the crop or choose the original photo.")
      this.notifySelection()
    } else {
      this.setSelectionStatus(this.originalUsable ? "Original photo selected." : "This photo needs a JPEG copy or crop.")
      if (!this.originalUsable) this.fileTarget.value = ""
    }

    if (!this.canReplaceFile || file.size > MAX_PREVIEW_BYTES) {
      if (!this.originalUsable) this.statusTarget.textContent = "Choose a JPEG, PNG, or WebP image up to 15 MB."
      else if (this.reviewValue) this.statusTarget.textContent = "Use a current browser to review the photo."
      return
    }

    const url = URL.createObjectURL(file)

    try {
      const image = new Image()
      image.src = url
      await image.decode()
      if (revision !== this.revision) return

      this.source = resizedCanvas(image, this.reviewValue ? 4096 : 2048)
      this.display = resizedCanvas(this.source, 560)
      const sample = resizedCanvas(this.display, 300)
      const detected = detectCover(pixels(sample))
      this.corners = detected?.corners || fullFrame()
      this.stageTarget.style.width = `${this.display.width}px`
      this.photoTarget.width = this.display.width
      this.photoTarget.height = this.display.height
      this.hintTarget.textContent = detected
        ? "Check the detected edges. Drag a corner or use the arrow keys to adjust it."
        : "Drag each corner to the edge of the cover, or use the arrow keys to position it."
      this.originalButtonTarget.textContent = this.originalUsable ? "Use original photo" : "Use full photo as JPEG"
      this.originalButtonTarget.hidden = !this.reviewValue && this.originalUsable
      this.editorTarget.hidden = false
      this.adjustmentsTarget.hidden = false
      this.adjustmentsTarget.open = true
      this.drawPhoto()
      if (square && detected?.confident) await this.renderCrop(true)
    } catch {
      if (revision !== this.revision) return

      const canUseOriginal = this.reviewValue && this.originalUsable
      this.editorTarget.hidden = !canUseOriginal
      this.adjustmentsTarget.hidden = canUseOriginal
      if (canUseOriginal) {
        this.originalButtonTarget.textContent = "Use original photo"
        this.originalButtonTarget.hidden = false
        this.statusTarget.textContent = "Crop preview is unavailable. Retake the photo or choose the original."
      } else {
        this.statusTarget.textContent = this.originalUsable
          ? "Crop preview is unavailable. The original photo is selected."
          : "This photo could not be opened. Choose a JPEG, PNG, or WebP image up to 15 MB."
      }
    } finally {
      URL.revokeObjectURL(url)
    }
  }

  beginDrag(event) {
    if (event.button !== 0 || !event.isPrimary) return

    event.currentTarget.focus({ preventScroll: true })
    event.currentTarget.setPointerCapture(event.pointerId)
    this.dragPointer = event.pointerId
  }

  drag(event) {
    if (event.pointerId !== this.dragPointer) return

    const { left, top, width, height } = this.stageTarget.getBoundingClientRect()
    this.moveCorner(Number(event.currentTarget.dataset.index), (event.clientX - left) / width, (event.clientY - top) / height)
  }

  endDrag() {
    this.dragPointer = null
  }

  nudge(event) {
    const direction = DIRECTIONS[event.key]
    if (!direction) return

    event.preventDefault()
    const index = Number(event.currentTarget.dataset.index)
    const [x, y] = this.corners[index]
    const step = event.shiftKey ? 0.025 : 0.005
    this.moveCorner(index, x + direction[0] * step, y + direction[1] * step)
  }

  moveCorner(index, x, y) {
    this.corners[index] = [Math.max(0, Math.min(1, x)), Math.max(0, Math.min(1, y))]
    this.editCrop()
    this.drawPhoto()
  }

  resetCorners() {
    this.corners = fullFrame()
    this.editCrop()
    this.drawPhoto()
  }

  previewCrop() {
    return this.renderCrop(false)
  }

  async renderCrop(automatic) {
    this.editCrop()
    if (!isCoverQuadrilateral(this.corners)) {
      this.statusTarget.textContent = "Check that the four corners are in order and mark a large enough area."
      return
    }

    const revision = this.cropRevision
    this.previewButtonTarget.disabled = true
    if (automatic) this.statusTarget.textContent = "Straightening cover…"

    try {
      const [width, height] = coverOutputSize(
        this.corners, this.source.width, this.source.height, this.shapeTarget.value === "square", this.reviewValue ? 2400 : 1600
      )
      const canvas = emptyCanvas(width, height)
      const context = canvas.getContext("2d")
      const output = context.createImageData(width, height)
      warpCover(pixels(this.source), output, this.corners)
      context.putImageData(output, 0, 0)
      const blob = await jpegBlob(canvas)
      if (revision !== this.cropRevision) return

      this.crop = blob
      this.resultUrl = URL.createObjectURL(blob)
      this.resultImageTarget.src = this.resultUrl
      this.resultTarget.hidden = false
      const selected = automatic && this.selectCrop("Cover straightened and selected automatically.")
      this.useButtonTarget.hidden = selected
      this.resultTarget.classList.toggle("cover-input-result-selected", selected)
      if (selected) this.adjustmentsTarget.open = false
      else if (!automatic) this.statusTarget.textContent = "Crop preview ready. Choose Use this crop to select it."
    } catch {
      if (revision === this.cropRevision) this.statusTarget.textContent = automatic
        ? "Automatic straightening was unavailable. Adjust the crop or use the original photo."
        : "The crop could not be previewed."
    } finally {
      if (revision === this.cropRevision) this.previewButtonTarget.disabled = false
    }
  }

  useCrop() {
    const selected = this.selectCrop("Cropped photo selected. Save the item to upload it.")
    if (this.reviewValue && selected) {
      this.resultTarget.classList.add("cover-input-result-selected")
      this.useButtonTarget.hidden = true
      this.adjustmentsTarget.open = false
    }
  }

  selectCrop(message) {
    if (!this.crop) return

    try {
      this.fileRevision++
      this.replaceFile(namedJpeg(this.crop, "cover-crop.jpg"))
      this.originalButtonTarget.hidden = false
      this.setSelectionStatus(message)
      this.notifySelection()
      return true
    } catch {
      this.statusTarget.textContent = "The crop could not be selected. Try uploading the original photo."
      return false
    }
  }

  async useOriginal() {
    if (this.reviewValue) this.editCrop()
    const revision = this.revision
    const fileRevision = ++this.fileRevision
    const original = this.originalUsable
    this.originalButtonTarget.disabled = true

    try {
      const file = original ? this.originalFile : namedJpeg(await jpegBlob(this.source), "cover.jpg")
      if (revision !== this.revision || fileRevision !== this.fileRevision) return

      this.replaceFile(file)
      this.originalButtonTarget.hidden = true
      this.setSelectionStatus(original ? "Original photo selected." : "Full photo selected as JPEG. Save the item to upload it.")
      this.invalidateCrop()
      this.notifySelection()
    } catch {
      if (revision === this.revision && fileRevision === this.fileRevision) {
        this.statusTarget.textContent = "The full photo could not be selected."
      }
    } finally {
      if (revision === this.revision) this.originalButtonTarget.disabled = false
    }
  }

  replaceFile(file) {
    const transfer = new DataTransfer()
    transfer.items.add(file)
    this.fileTarget.files = transfer.files
    if (this.fileTarget.files.length !== 1) throw new Error("File could not be selected")
  }

  setSelectionStatus(message) {
    this.selectionStatus = message
    this.statusTarget.textContent = message
  }

  notifySelection() {
    if (!this.reviewValue) return

    const selected = this.fileTarget.files.length > 0
    this.dispatch("selection", { detail: { selected, pending: !selected && !!this.originalFile } })
  }

  drawPhoto() {
    const { width, height } = this.photoTarget
    const context = this.photoTarget.getContext("2d")
    context.drawImage(this.display, 0, 0)

    const border = new Path2D()
    for (const [index, [x, y]] of this.corners.entries()) {
      if (index === 0) border.moveTo(x * width, y * height)
      else border.lineTo(x * width, y * height)
      const corner = this.cornerTargets[index]
      corner.style.left = `${x * 100}%`
      corner.style.top = `${y * 100}%`
      const label = `${corner.dataset.name} crop corner, ${Math.round(x * 100)}% from left, ${Math.round(y * 100)}% from top`
      if (corner.getAttribute("aria-label") !== label) corner.setAttribute("aria-label", label)
    }
    border.closePath()

    const mask = new Path2D(border)
    mask.rect(0, 0, width, height)
    context.fillStyle = "rgb(0 0 0 / 45%)"
    context.fill(mask, "evenodd")
    context.strokeStyle = isCoverQuadrilateral(this.corners) ? "#ffffff" : "#ff6058"
    context.lineWidth = 2
    context.stroke(border)
  }

  clearEditor() {
    this.revision++
    this.dragPointer = null
    this.source = null
    this.display = null
    this.originalFile = null
    this.selectionStatus = ""
    this.editorTarget.hidden = true
    this.originalButtonTarget.hidden = true
    this.originalButtonTarget.disabled = false
    this.invalidateCrop()
  }

  editCrop() {
    this.invalidateCrop()
    if (!this.reviewValue || !this.originalFile) return

    this.fileRevision++
    const selected = this.fileTarget.files.length > 0
    this.fileTarget.value = ""
    this.originalButtonTarget.hidden = false
    this.setSelectionStatus("Review the crop or choose the original photo.")
    if (selected) this.notifySelection()
  }

  invalidateCrop() {
    this.cropRevision++
    this.crop = null
    if (this.resultUrl) URL.revokeObjectURL(this.resultUrl)
    this.resultUrl = null
    this.resultTarget.hidden = true
    this.resultImageTarget.removeAttribute("src")
    this.previewButtonTarget.disabled = false
    if (this.statusTarget.textContent !== this.selectionStatus) this.statusTarget.textContent = this.selectionStatus
  }
}

function fullFrame() {
  return FULL_FRAME.map(point => [...point])
}

function emptyCanvas(width, height) {
  const canvas = document.createElement("canvas")
  canvas.width = width
  canvas.height = height
  return canvas
}

function resizedCanvas(image, limit) {
  const width = image.naturalWidth || image.width
  const height = image.naturalHeight || image.height
  const scale = Math.min(1, limit / Math.max(width, height))
  const canvas = emptyCanvas(Math.max(1, Math.round(width * scale)), Math.max(1, Math.round(height * scale)))
  const context = canvas.getContext("2d", { willReadFrequently: true })
  context.fillStyle = "#ffffff"
  context.fillRect(0, 0, canvas.width, canvas.height)
  context.drawImage(image, 0, 0, canvas.width, canvas.height)
  return canvas
}

function pixels(canvas) {
  return canvas.getContext("2d").getImageData(0, 0, canvas.width, canvas.height)
}

function jpegBlob(canvas) {
  return new Promise((resolve, reject) => {
    canvas.toBlob(blob => {
      if (blob?.type === "image/jpeg") resolve(blob)
      else reject(new Error("JPEG could not be encoded"))
    }, "image/jpeg", 0.92)
  })
}

function namedJpeg(blob, name) {
  return new File([blob], name, { type: blob.type })
}
