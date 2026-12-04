import assert from "node:assert/strict"
import test from "node:test"
import { DiscogsCoverQueue } from "../../app/javascript/controllers/discogs_cover_queue.js"

const THUMBNAIL = "https://i.discogs.com/synthetic-front.jpeg"

test("prioritizes in-view cards and drops cards that leave the viewport", async () => {
  const { queue, calls, advance } = scheduler(() => result(THUMBNAIL))
  const next = entry("next", 45)
  const near = entry("near", 120)
  const visible = entry("visible", 0)
  queue.enqueue(near)
  queue.enqueue(visible)
  queue.enqueue(next)

  await advance(0)
  assert.deepEqual(calls.map(call => call.url), [visible.url])
  assert.deepEqual(visible.results, [THUMBNAIL])
  assert.equal(calls[0].options.cache, "no-store")
  assert.equal(calls[0].options.mode, "same-origin")
  queue.drop(near)

  await advance(1099)
  assert.equal(calls.length, 1)
  await advance(1)
  assert.deepEqual(calls.map(call => call.url), [visible.url, next.url])
  assert.deepEqual(near.results, [])
})

test("honors a shared Retry-After delay and retries each card at most once", async () => {
  const front = entry("front", 0)
  const neighbor = entry("neighbor", 20)
  let frontRequests = 0
  const { queue, calls, advance } = scheduler(url => {
    if (url === front.url) return result(null, 429, String(++frontRequests === 1 ? 3 : 2))
    return result(THUMBNAIL)
  })
  queue.enqueue(front)
  queue.enqueue(neighbor)

  await advance(2999)
  assert.equal(calls.length, 1)
  await advance(1)
  assert.equal(calls.length, 2)
  assert.deepEqual(front.results, [null])
  assert.deepEqual(neighbor.results, [])
  await advance(1999)
  assert.equal(calls.length, 2)
  await advance(1)
  assert.deepEqual(calls.map(call => call.url), [front.url, front.url, neighbor.url])
  assert.deepEqual(neighbor.results, [THUMBNAIL])
})

test("cancels a detached card and continues processing the queue", async () => {
  const removed = entry("removed", 0)
  const current = entry("current", 0)
  const { queue, calls, advance } = scheduler((url, { signal }) => (
    url === removed.url ? untilAborted(signal) : result(THUMBNAIL)
  ))
  queue.enqueue(removed)
  await advance(0)
  queue.cancel(removed)
  queue.enqueue(removed)
  queue.enqueue(current)
  await advance(1100)

  assert.equal(calls[0].options.signal.aborted, true)
  assert.deepEqual(calls.map(call => call.url), [removed.url, current.url])
  assert.deepEqual(removed.results, [])
  assert.deepEqual(current.results, [THUMBNAIL])
})

test("clears a stalled request so later cards still load", async () => {
  const stalled = entry("stalled", 0)
  const current = entry("current", 0)
  const { queue, calls, advance } = scheduler((url, { signal }) => (
    url === stalled.url ? untilAborted(signal) : result(THUMBNAIL)
  ))
  queue.enqueue(stalled)
  queue.enqueue(current)

  await advance(9999)
  assert.equal(calls.length, 1)
  await advance(1)
  assert.deepEqual(calls.map(call => call.url), [stalled.url, current.url])
  assert.deepEqual(stalled.results, [null])
  assert.deepEqual(current.results, [THUMBNAIL])
})

test("ignores absent artwork and thumbnail links outside the allowed HTTPS CDN", async () => {
  const sources = [
    null, "http://i.discogs.com/front.jpeg", "https://i.discogs.com.example.org/front.jpeg",
    "https://user@i.discogs.com/front.jpeg", "https://i.discogs.com/front.jpeg?query", "https://i.discogs.com/front.svg"
  ]
  const { queue, advance } = scheduler(() => result(sources.shift()))
  const cards = sources.map((_, index) => entry(`record-${index}`, 0))
  cards.forEach(card => queue.enqueue(card))
  await advance(1100 * cards.length)
  assert.deepEqual(cards.map(card => card.results), cards.map(() => [null]))
})

test("accepts only the corresponding same-origin image route for a relayed cover", async () => {
  const endpoint = "/my/collections/1/items/2/discogs_cover"
  const responses = [`${endpoint}/image`, `${endpoint}/image?download=1`, "/covers/2/thumb", `//other.example.org${endpoint}/image`]
  const { queue, advance } = scheduler(() => result(responses.shift()))
  const cards = responses.map((_, index) => ({ ...entry(String(index), 0), url: `https://example.org${endpoint}` }))
  cards.forEach(card => queue.enqueue(card))
  await advance(1100 * cards.length)
  assert.deepEqual(cards.map(card => card.results), [[`https://example.org${endpoint}/image`], [null], [null], [null]])
})

function scheduler(response) {
  const calls = []
  const timers = new Map()
  let now = 0
  let sequence = 0
  const queue = new DiscogsCoverQueue({
    request: (url, options) => {
      calls.push({ url, options })
      return response(url, options)
    },
    now: () => now,
    setTimer: (callback, delay) => {
      const id = ++sequence
      timers.set(id, { callback, at: now + delay })
      return id
    },
    clearTimer: id => timers.delete(id)
  })

  async function advance(duration) {
    const end = now + duration
    await new Promise(resolve => setImmediate(resolve))
    while (timers.size > 0) {
      const [id, timer] = [...timers].sort(([, first], [, second]) => first.at - second.at)[0]
      if (timer.at > end) break

      timers.delete(id)
      now = timer.at
      timer.callback()
      await new Promise(resolve => setImmediate(resolve))
    }
    now = end
  }

  return { queue, calls, advance }
}

function result(thumbnail_url, status = 200, retryAfter = null) {
  return { status, ok: status === 200, headers: { get: () => retryAfter }, json: () => ({ thumbnail_url }) }
}

function entry(id, distance) {
  const results = []
  return { url: `https://example.org/cover/${id}`, distance: () => distance, results, finish: value => results.push(value) }
}

function untilAborted(signal) {
  return new Promise((_, reject) => signal.addEventListener("abort", () => reject(signal.reason), { once: true }))
}
