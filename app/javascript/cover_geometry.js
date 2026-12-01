const clamp = (value, low, high) => Math.max(low, Math.min(high, value))

export function detectCover({ data, width, height }) {
  if (width < 48 || height < 48) return null

  const luminance = new Uint8Array(width * height)
  const horizontal = new Uint8Array(luminance.length)
  const vertical = new Uint8Array(luminance.length)
  for (let index = 0; index < luminance.length; index++) {
    const offset = index * 4
    luminance[index] = data[offset] * 0.21 + data[offset + 1] * 0.72 + data[offset + 2] * 0.07
  }

  for (let y = 2; y < height - 2; y++) {
    for (let x = 2; x < width - 2; x++) {
      const index = y * width + x
      horizontal[index] = Math.abs(luminance[index + 2] - luminance[index - 2])
      vertical[index] = Math.abs(luminance[index + 2 * width] - luminance[index - 2 * width])
    }
  }

  // The sleeve is expected to surround the center of the frame. Each side must
  // have sustained contrast along a line, so lettering and texture score poorly.
  const left = strongestEdge(width, height, false, (x, y) => horizontal[y * width + x])
  const right = strongestEdge(width, height, true, (x, y) => horizontal[y * width + x])
  const top = strongestEdge(height, width, false, (y, x) => vertical[y * width + x])
  const bottom = strongestEdge(height, width, true, (y, x) => vertical[y * width + x])
  if (!left || !right || !top || !bottom) return null

  const corners = [intersection(left, top), intersection(right, top), intersection(right, bottom), intersection(left, bottom)]
    .map(([x, y]) => [x / (width - 1), y / (height - 1)])
  if (corners.some(point => point.some(coordinate => coordinate < -0.02 || coordinate > 1.02))) return null

  const clipped = corners.map(point => point.map(coordinate => clamp(coordinate, 0, 1)))
  if (!isCoverQuadrilateral(clipped, 0.16)) return null

  const [coverWidth, coverHeight] = coverOutputSize(clipped, width, height, false, 300)
  const aspectRatio = coverWidth / coverHeight
  const confident = [left, right, top, bottom].every(edge => edge.coverage >= 0.84 && edge.average >= 38) &&
    corners.every(point => point.every(coordinate => coordinate >= 0.02 && coordinate <= 0.98)) &&
    isCoverQuadrilateral(clipped, 0.26) && aspectRatio >= 0.68 && aspectRatio <= 1.48

  return { corners: clipped, confident }
}

function strongestEdge(span, length, farSide, gradient) {
  const center = (length - 1) / 2
  const start = Math.ceil(span * (farSide ? 0.56 : 0.04))
  const end = Math.floor(span * (farSide ? 0.96 : 0.44))
  const firstSample = Math.ceil(length * 0.27)
  const lastSample = Math.floor(length * 0.73)
  const sampleCount = Math.floor((lastSample - firstSample) / 2) + 1
  let best = null

  for (let step = -24; step <= 24; step++) {
    const slope = step * 0.02
    for (let offset = start; offset <= end; offset++) {
      let strength = 0
      let hits = 0
      for (let sample = firstSample; sample <= lastSample; sample += 2) {
        const position = Math.round(offset + slope * (sample - center))
        if (position < 2 || position > span - 3) continue

        const difference = gradient(position, sample)
        strength += Math.min(difference, 90)
        if (difference >= 22) hits++
      }

      const coverage = hits / sampleCount
      const average = strength / sampleCount
      if (coverage < 0.68 || average < 24) continue

      const outerBias = Math.abs(offset / (span - 1) - 0.5) * 18
      const score = average + coverage * 12 + outerBias
      if (!best || score > best.score) best = { slope, intercept: offset - slope * center, score, coverage, average }
    }
  }

  return best
}

function intersection(side, end) {
  const x = (side.intercept + side.slope * end.intercept) / (1 - side.slope * end.slope)
  return [x, end.intercept + end.slope * x]
}

export function isCoverQuadrilateral(corners, minimumArea = 0.01) {
  let area = 0
  for (let index = 0; index < 4; index++) {
    const [x, y] = corners[index]
    const [nextX, nextY] = corners[(index + 1) % 4]
    const [lastX, lastY] = corners[(index + 2) % 4]
    if ((nextX - x) * (lastY - nextY) - (nextY - y) * (lastX - nextX) < 0.0005) return false

    area += x * nextY - y * nextX
  }
  return area / 2 >= minimumArea
}

export function coverOutputSize(corners, width, height, square, limit) {
  const [topLeft, topRight, bottomRight, bottomLeft] = corners.map(([x, y]) => [x * width, y * height])
  const outputWidth = (distance(topLeft, topRight) + distance(bottomLeft, bottomRight)) / 2
  const outputHeight = (distance(topLeft, bottomLeft) + distance(topRight, bottomRight)) / 2
  const longest = Math.max(outputWidth, outputHeight)
  const scale = Math.min(1, limit / longest)

  if (square) {
    const side = Math.max(2, Math.round(longest * scale))
    return [side, side]
  }

  return [Math.max(2, Math.round(outputWidth * scale)), Math.max(2, Math.round(outputHeight * scale))]
}

function distance([x, y], [otherX, otherY]) {
  return Math.hypot(x - otherX, y - otherY)
}

export function warpCover(source, target, corners) {
  const width = source.width - 1
  const height = source.height - 1
  const [[x0, y0], [x1, y1], [x2, y2], [x3, y3]] = corners

  // The homography maps the output rectangle to the four source points.
  const dx1 = x1 - x2
  const dx2 = x3 - x2
  const dx3 = x0 - x1 + x2 - x3
  const dy1 = y1 - y2
  const dy2 = y3 - y2
  const dy3 = y0 - y1 + y2 - y3
  const determinant = dx1 * dy2 - dy1 * dx2
  const g = (dx3 * dy2 - dy3 * dx2) / determinant
  const h = (dx1 * dy3 - dy1 * dx3) / determinant
  const a = x1 - x0 + g * x1
  const b = x3 - x0 + h * x3
  const d = y1 - y0 + g * y1
  const e = y3 - y0 + h * y3

  for (let row = 0; row < target.height; row++) {
    const v = row / (target.height - 1)
    const rowX = b * v + x0
    const rowY = e * v + y0
    const rowDivisor = h * v + 1

    for (let column = 0; column < target.width; column++) {
      const u = column / (target.width - 1)
      const divisor = g * u + rowDivisor
      const x = clamp((a * u + rowX) / divisor, 0, 1) * width
      const y = clamp((d * u + rowY) / divisor, 0, 1) * height
      const left = Math.floor(x)
      const top = Math.floor(y)
      const right = Math.min(width, left + 1)
      const bottom = Math.min(height, top + 1)
      const horizontal = x - left
      const vertical = y - top
      const upperLeft = (top * source.width + left) * 4
      const upperRight = (top * source.width + right) * 4
      const lowerLeft = (bottom * source.width + left) * 4
      const lowerRight = (bottom * source.width + right) * 4
      const output = (row * target.width + column) * 4

      for (let channel = 0; channel < 3; channel++) {
        const upper = source.data[upperLeft + channel] * (1 - horizontal) + source.data[upperRight + channel] * horizontal
        const lower = source.data[lowerLeft + channel] * (1 - horizontal) + source.data[lowerRight + channel] * horizontal
        target.data[output + channel] = upper * (1 - vertical) + lower * vertical
      }
      target.data[output + 3] = 255
    }
  }
}
