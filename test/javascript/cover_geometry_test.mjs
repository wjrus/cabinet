import assert from "node:assert/strict"
import test from "node:test"
import { coverOutputSize, detectCover, isCoverQuadrilateral, warpCover } from "../../app/javascript/cover_geometry.js"

test("finds a sleeve's edges around a textured image", () => {
  const outline = [[52, 32], [259, 53], [232, 213], [62, 202]]
  const photo = image(300, 245, (x, y) => {
    const inside = outline.every(([startX, startY], index) => {
      const [endX, endY] = outline[(index + 1) % 4]
      return (endX - startX) * (y - startY) >= (endY - startY) * (x - startX)
    })
    const artwork = x > 86 && (y < 86 || y > 140) ? 30 : 0
    const tone = (inside ? 172 + artwork : 48) + (x * 11 + y * 3) % 14
    return [tone, tone, tone]
  })

  const result = detectCover(photo)
  assert.ok(result)
  assert.equal(result.confident, true)
  result.corners.forEach(([x, y], index) => {
    const [expectedX, expectedY] = outline[index]
    assert.ok(Math.abs(x * (photo.width - 1) - expectedX) <= 6, `x coordinate at corner ${index}: ${x}`)
    assert.ok(Math.abs(y * (photo.height - 1) - expectedY) <= 6, `y coordinate at corner ${index}: ${y}`)
  })
})

test("declines to crop photos without four visible edges", () => {
  const uniform = image(120, 180, () => [30, 40, 50])
  const clipped = image(160, 120, (x, y) => x < 130 && y > 10 && y < 110 ? [230, 230, 230] : [20, 20, 20])
  assert.equal(detectCover(uniform), null)
  assert.equal(detectCover(clipped), null)
})

test("only suggests an excessively wide or low-contrast crop", () => {
  const wide = image(180, 150, (x, y) =>
    x > 15 && x < 164 && y > 38 && y < 112 ? [200, 200, 200] : [50, 50, 50]
  )
  const lowContrast = image(180, 180, (x, y) =>
    x > 25 && x < 155 && y > 25 && y < 155 ? [130, 130, 130] : [103, 103, 103]
  )
  assert.equal(detectCover(wide)?.confident, false)
  assert.equal(detectCover(lowContrast)?.confident, false)
})

test("accepts a convex crop and rejects crossing and degenerate corners", () => {
  const crop = [[0, 0], [1, 0], [1, 1], [0, 1]]
  assert.equal(isCoverQuadrilateral(crop), true)
  assert.equal(isCoverQuadrilateral([crop[0], crop[2], crop[1], crop[3]]), false)
  assert.equal(isCoverQuadrilateral([crop[0], crop[1], crop[2], crop[2]]), false)
  assert.equal(isCoverQuadrilateral([[0, 0], [0.05, 0], [0.05, 0.05], [0, 0.05]]), false)
})

test("sizes square record sleeves and non-square covers with an output cap", () => {
  const crop = [[0, 0], [1, 0], [1, 1], [0, 1]]
  assert.deepEqual(coverOutputSize(crop, 2000, 800, false, 1600), [1600, 640])
  assert.deepEqual(coverOutputSize(crop, 800, 1200, true, 1600), [1200, 1200])
})

test("maps the source corners and perspective center onto the straightened crop", () => {
  const photo = image(21, 21, (x, y) => [x * 10, y * 10, 0])
  const crop = image(9, 9, () => [0, 0, 0])
  const corners = [[2, 2], [18, 2], [13, 18], [7, 18]].map(([x, y]) => [x / 20, y / 20])

  warpCover(photo, crop, corners)

  assert.deepEqual(pixel(crop, 0, 0), [20, 20, 0, 255])
  assert.deepEqual(pixel(crop, 8, 0), [180, 20, 0, 255])
  assert.deepEqual(pixel(crop, 8, 8), [130, 180, 0, 255])
  assert.deepEqual(pixel(crop, 0, 8), [70, 180, 0, 255])
  assert.deepEqual(pixel(crop, 4, 4), [100, 136, 0, 255])
})

function image(width, height, color) {
  const data = new Uint8ClampedArray(width * height * 4)
  for (let y = 0; y < height; y++) {
    for (let x = 0; x < width; x++) data.set([...color(x, y), 255], (y * width + x) * 4)
  }
  return { data, width, height }
}

function pixel({ data, width }, x, y) {
  const index = (y * width + x) * 4
  return [...data.slice(index, index + 4)]
}
