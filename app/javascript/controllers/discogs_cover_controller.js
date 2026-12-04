import { Controller } from "@hotwired/stimulus"
import { DiscogsCoverQueue } from "controllers/discogs_cover_queue"

const VIEWPORT_MARGIN = 240
const queue = new DiscogsCoverQueue()
const observed = new Map()
let observer

export default class extends Controller {
  static targets = ["placeholder", "image", "attribution"]
  static values = { url: String }

  connect() {
    if (typeof IntersectionObserver !== "function" || !this.hasImageTarget || !this.hasPlaceholderTarget) return

    const url = lookupUrl(this.urlValue)
    if (!url) return

    this.entry = {
      url,
      distance: () => this.distance(),
      finish: thumbnail => this.thumbnailReceived(thumbnail)
    }
    this.nearViewport = false
    observed.set(this.element, this)
    observer ??= new IntersectionObserver(entries => {
      for (const entry of entries) observed.get(entry.target)?.intersectionChanged(entry.isIntersecting)
    }, { rootMargin: `${VIEWPORT_MARGIN}px 0px` })
    observer.observe(this.element)
  }

  disconnect() {
    this.beforeCache()
  }

  beforeCache() {
    if (!this.entry) return

    queue.cancel(this.entry)
    this.stopObserving()
    this.imageEvents?.abort()
    this.resetImage()
    this.thumbnail = null
    this.entry = null
  }

  intersectionChanged(nearViewport) {
    this.nearViewport = nearViewport
    if (!nearViewport) queue.drop(this.entry)
    else if (this.thumbnail) this.loadImage()
    else queue.enqueue(this.entry)
  }

  distance() {
    if (!this.nearViewport || !this.element.isConnected) return Infinity

    const { top, bottom } = this.element.getBoundingClientRect()
    const distance = Math.max(0, top - window.innerHeight, -bottom)
    return distance <= VIEWPORT_MARGIN ? distance : Infinity
  }

  thumbnailReceived(url) {
    this.thumbnail = url
    if (!url) this.stopObserving()
    else if (Number.isFinite(this.distance())) this.loadImage()
  }

  loadImage() {
    this.stopObserving()
    if (!this.hasImageTarget || !this.hasPlaceholderTarget) return

    const image = this.imageTarget
    this.imageEvents = new AbortController()
    const { signal } = this.imageEvents

    image.addEventListener("load", () => {
      this.placeholderTarget.hidden = true
      image.hidden = false
      if (this.hasAttributionTarget) this.attributionTarget.hidden = false
      this.imageEvents.abort()
    }, { once: true, signal })
    image.addEventListener("error", () => {
      this.resetImage()
      this.imageEvents.abort()
    }, { once: true, signal })

    image.loading = "eager"
    image.referrerPolicy = "no-referrer"
    image.src = this.thumbnail
    this.thumbnail = null
  }

  resetImage() {
    if (this.hasPlaceholderTarget) this.placeholderTarget.hidden = false
    if (this.hasImageTarget) {
      this.imageTarget.hidden = true
      this.imageTarget.removeAttribute("src")
    }
    if (this.hasAttributionTarget) this.attributionTarget.hidden = true
  }

  stopObserving() {
    observer?.unobserve(this.element)
    observed.delete(this.element)
  }
}

function lookupUrl(value) {
  if (!value.trim()) return null

  try {
    const url = new URL(value, window.location.href)
    if (url.origin === window.location.origin && !url.username && !url.password) return url.href
  } catch {
    return null
  }
  return null
}
