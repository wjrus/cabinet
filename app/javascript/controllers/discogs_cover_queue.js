const MIN_REQUEST_INTERVAL = 1100
const DEFAULT_RETRY_DELAY = 2000
const MAX_TIMER_DELAY = 2147483647
const REQUEST_TIMEOUT = 10_000

export class DiscogsCoverQueue {
  constructor({ request = (...args) => fetch(...args), now = () => performance.now(),
    setTimer = (callback, delay) => setTimeout(callback, delay), clearTimer = timer => clearTimeout(timer) } = {}) {
    this.request = request
    this.now = now
    this.setTimer = setTimer
    this.clearTimer = clearTimer
    this.pending = new Set()
    this.active = null
    this.timer = null
    this.nextRequestAt = 0
  }

  enqueue(entry) {
    if (entry.finished || entry.cancelled || this.active?.entry === entry) return

    this.pending.add(entry)
    this.schedule()
  }

  drop(entry) {
    this.pending.delete(entry)
    if (this.pending.size === 0 && this.timer !== null) {
      this.clearTimer(this.timer)
      this.timer = null
    }
  }

  cancel(entry) {
    entry.cancelled = true
    this.drop(entry)
    if (this.active?.entry === entry) this.active.request.abort()
  }

  schedule() {
    if (this.active || this.timer !== null || this.pending.size === 0) return

    const delay = Math.min(MAX_TIMER_DELAY, Math.max(0, this.nextRequestAt - this.now()))
    this.timer = this.setTimer(() => {
      this.timer = null
      this.startNext()
    }, delay)
  }

  startNext() {
    if (this.now() < this.nextRequestAt) {
      this.schedule()
      return
    }

    let next = null
    let nearest = Infinity
    for (const entry of this.pending) {
      const distance = entry.distance()
      if (!Number.isFinite(distance)) {
        this.pending.delete(entry)
      } else if (distance < nearest) {
        next = entry
        nearest = distance
      }
    }
    if (next) {
      this.pending.delete(next)
      this.run(next)
    }
  }

  async run(entry) {
    const request = new AbortController()
    this.active = { entry, request }
    this.nextRequestAt = this.now() + MIN_REQUEST_INTERVAL
    const timeout = this.setTimer(() => request.abort("timeout"), REQUEST_TIMEOUT)

    try {
      const response = await this.request(entry.url, {
        mode: "same-origin", credentials: "same-origin", cache: "no-store", redirect: "error",
        headers: { Accept: "application/json" }, signal: request.signal
      })
      if (request.signal.aborted) return

      if (response.status === 429) {
        this.handleRateLimit(entry, response.headers.get("Retry-After"))
      } else {
        const payload = response.ok ? await response.json() : null
        if (!request.signal.aborted) this.finish(entry, discogsThumbnail(payload?.thumbnail_url, entry.url))
      }
    } catch {
      if (!request.signal.aborted) this.finish(entry, null)
    } finally {
      this.clearTimer(timeout)
      this.active = null
      this.schedule()
      if (request.signal.reason === "timeout" && !entry.cancelled) this.finish(entry, null)
    }
  }

  handleRateLimit(entry, retryAfter) {
    this.nextRequestAt = this.now() + retryAfterDelay(retryAfter)
    if (entry.retried) {
      this.finish(entry, null)
    } else {
      entry.retried = true
      if (Number.isFinite(entry.distance())) this.pending.add(entry)
    }
  }

  finish(entry, thumbnail) {
    entry.finished = true
    entry.finish(thumbnail)
  }
}

function retryAfterDelay(retryAfter) {
  if (!retryAfter) return DEFAULT_RETRY_DELAY

  const delay = /^\d+$/.test(retryAfter) ? Number(retryAfter) * 1000 : Date.parse(retryAfter) - Date.now()
  return Number.isFinite(delay) ? Math.max(MIN_REQUEST_INTERVAL, delay) : DEFAULT_RETRY_DELAY
}

export function discogsThumbnail(value, endpoint) {
  if (typeof value !== "string" || value.length > 2048) return null

  try {
    if (value.startsWith("/")) {
      const requestUrl = new URL(endpoint)
      const expectedImage = new URL(`${requestUrl.pathname}/image`, requestUrl.origin)
      return new URL(value, requestUrl).href === expectedImage.href ? expectedImage.href : null
    }

    const url = new URL(value)
    if (url.origin === "https://i.discogs.com" && !url.username && !url.password && !url.search && !url.hash &&
      /\.(?:jpe?g|png|webp)$/i.test(url.pathname)) return url.href
  } catch {
    return null
  }
  return null
}
