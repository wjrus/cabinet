import assert from "node:assert/strict"
import { register } from "node:module"
import test from "node:test"
import { setTimeout } from "node:timers/promises"

// Resolve the browser's importmap aliases without a Stimulus application or DOM dependency.
register("data:text/javascript," + encodeURIComponent(`
  export function resolve(specifier, context, nextResolve) {
    if (specifier === "@hotwired/stimulus") {
      return { url: "data:text/javascript,export class Controller {}", shortCircuit: true }
    }
    if (specifier === "controllers/discogs_cover_queue") {
      return { url: new URL("discogs_cover_queue.js", context.parentURL).href, shortCircuit: true }
    }
    return nextResolve(specifier, context)
  }
`))
const { default: DiscogsCoverController } = await import("../../app/javascript/controllers/discogs_cover_controller.js")

const ENDPOINT = "/my/collections/1/items/2/discogs_cover"
const CDN_SOURCE = "https://i.discogs.com/synthetic-front.jpeg"
globalThis.window = { location: new URL("https://cabinet.example.org"), innerHeight: 800 }
let notifyIntersection
globalThis.IntersectionObserver = class {
  constructor(callback) { notifyIntersection = callback }
  observe() {}
  unobserve() {}
}

test("cached covers wait for the viewport, bypass the resolver, and preserve failure cleanup", async t => {
  const fetch = t.mock.method(globalThis, "fetch", () => { throw new Error("unexpected resolver call") })
  const proxyPath = `${ENDPOINT}/image`
  const relayed = card(proxyPath)
  relayed.intersect(false)
  assert.equal(relayed.image.src, undefined)
  relayed.intersect(true)
  assert.equal(relayed.image.src, new URL(proxyPath, window.location).href)
  assert.equal(relayed.placeholder.hidden, false)
  relayed.image.dispatchEvent(new Event("load"))
  assert.equal(relayed.image.hidden, false)
  assert.equal(relayed.placeholder.hidden, true)
  relayed.controller.beforeCache()
  assert.equal(relayed.image.src, undefined)
  assert.equal(relayed.placeholder.hidden, false)

  const cdn = card(CDN_SOURCE)
  cdn.intersect(true)
  assert.equal(cdn.image.src, CDN_SOURCE)
  cdn.image.dispatchEvent(new Event("error"))
  assert.equal(cdn.image.hidden, true)
  assert.equal(cdn.image.src, undefined)
  assert.equal(cdn.placeholder.hidden, false)
  cdn.controller.disconnect()

  await setTimeout(0)
  assert.equal(fetch.mock.callCount(), 0)
})

test("a disallowed cached path falls back to the same-origin resolver", { timeout: 2000 }, async t => {
  let resolverCalled
  const requested = new Promise(resolve => { resolverCalled = resolve })
  t.mock.method(globalThis, "fetch", async url => {
    resolverCalled(url)
    return { ok: true, status: 200, json: async () => ({ thumbnail_url: CDN_SOURCE }) }
  })
  const preview = card("/covers/2/thumb")

  preview.intersect(true)
  assert.equal(preview.image.src, undefined)
  assert.equal(await requested, new URL(ENDPOINT, window.location).href)
  await setTimeout(0)
  assert.equal(preview.image.src, CDN_SOURCE)
  preview.controller.disconnect()
})

function card(cachedSourceValue) {
  const image = Object.assign(new EventTarget(), {
    hidden: true,
    removeAttribute(name) { delete this[name] }
  })
  const placeholder = { hidden: false }
  const element = { isConnected: true, getBoundingClientRect: () => ({ top: 10, bottom: 60 }) }
  const controller = Object.assign(new DiscogsCoverController(), {
    urlValue: ENDPOINT, cachedSourceValue, element,
    imageTarget: image, hasImageTarget: true, placeholderTarget: placeholder, hasPlaceholderTarget: true
  })
  controller.connect()
  return { controller, image, placeholder,
    intersect: isIntersecting => notifyIntersection([{ target: element, isIntersecting }]) }
}
