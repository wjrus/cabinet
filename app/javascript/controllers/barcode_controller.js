import { Controller } from "@hotwired/stimulus"

const FRAME_INTERVAL = 250

export default class extends Controller {
  static targets = ["startButton", "camera", "video", "status"]
  static values = { libraryUrl: String }

  connect() {
    this.input = this.element.closest("form")?.elements.namedItem("item[barcode]")
    if (this.input && !this.input.disabled && !this.input.readOnly) this.startButtonTarget.hidden = false
  }

  disconnect() {
    this.releaseCamera()
  }

  visibilityChanged() {
    if (document.hidden && this.scan) this.stop()
  }

  async start() {
    if (this.scan) return
    if (!navigator.mediaDevices?.getUserMedia) {
      this.statusTarget.textContent = "Camera access needs HTTPS or localhost. You can enter the barcode manually."
      return
    }

    const scan = {}
    this.scan = scan
    this.startButtonTarget.hidden = true
    this.cameraTarget.hidden = false
    this.statusTarget.textContent = "Opening the camera…"

    try {
      const stream = await navigator.mediaDevices.getUserMedia({
        audio: false,
        video: { facingMode: { ideal: "environment" }, width: { ideal: 1280 }, height: { ideal: 720 } }
      })
      if (this.scan !== scan) {
        stream.getTracks().forEach(track => track.stop())
        return
      }

      scan.stream = stream
      scan.video = this.videoTarget
      scan.video.srcObject = stream
      await scan.video.play()
      await import(this.libraryUrlValue)
      if (this.scan !== scan) return

      scan.library = globalThis.ZXing
      scan.reader = new scan.library.MultiFormatReader()
      const { BarcodeFormat, DecodeHintType } = scan.library
      scan.reader.setHints(new Map([[
        DecodeHintType.POSSIBLE_FORMATS,
        [BarcodeFormat.UPC_A, BarcodeFormat.UPC_E, BarcodeFormat.EAN_8, BarcodeFormat.EAN_13]
      ]]))
      scan.canvas = document.createElement("canvas")
      scan.context = scan.canvas.getContext("2d", { willReadFrequently: true })
      this.statusTarget.textContent = "Hold the barcode inside the guide."
      this.readFrame(scan)
    } catch {
      if (this.scan === scan) this.stopWithMessage("The camera or scanner could not start. Enter the barcode manually.")
    }
  }

  readFrame(scan) {
    if (this.scan !== scan) return
    try {
      const result = this.decodeFrame(scan)
      if (result) {
        this.stopWithMessage("Barcode scanned.")
        this.input.value = result.getText()
        this.input.dispatchEvent(new Event("input", { bubbles: true }))
        this.input.dispatchEvent(new Event("change", { bubbles: true }))
        this.input.focus()
        return
      }
    } catch (error) {
      const { NotFoundException, ChecksumException, FormatException } = scan.library
      if (![NotFoundException, ChecksumException, FormatException].some(type => error instanceof type)) {
        this.stopWithMessage("The barcode could not be scanned. Enter it manually.")
        return
      }
    }
    scan.timer = setTimeout(() => this.readFrame(scan), FRAME_INTERVAL)
  }

  decodeFrame({ video, canvas, context, reader, library }) {
    const { videoWidth, videoHeight } = video
    if (!videoWidth || !videoHeight) return

    const sampleHeight = Math.round(videoHeight * 0.4)
    const top = Math.floor((videoHeight - sampleHeight) / 2)
    if (canvas.width !== videoWidth || canvas.height !== sampleHeight) {
      canvas.width = videoWidth
      canvas.height = sampleHeight
    }
    context.drawImage(video, 0, top, videoWidth, sampleHeight, 0, 0, videoWidth, sampleHeight)
    const source = new library.HTMLCanvasElementLuminanceSource(canvas)
    const bitmap = new library.BinaryBitmap(new library.HybridBinarizer(source))
    return reader.decodeWithState(bitmap)
  }

  stop() {
    this.stopWithMessage("")
  }

  stopWithMessage(message) {
    this.releaseCamera()
    this.cameraTarget.hidden = true
    this.startButtonTarget.hidden = false
    this.statusTarget.textContent = message
  }

  releaseCamera() {
    const scan = this.scan
    if (!scan) return

    this.scan = null
    clearTimeout(scan.timer)
    scan.stream?.getTracks().forEach(track => track.stop())
    if (scan.video) {
      scan.video.pause()
      scan.video.srcObject = null
    }
  }
}
