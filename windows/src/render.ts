import type { Rect } from './core/geometry.ts'
import { type Mark, highlightWidth, stepNumber, stepRadius } from './core/marks.ts'

type Context = CanvasRenderingContext2D | OffscreenCanvasRenderingContext2D
export type Picture = HTMLCanvasElement | OffscreenCanvas

export const TEXT_FONT = '"Segoe UI", system-ui, sans-serif'
export const textFont = (size: number): string => `600 ${size}px ${TEXT_FONT}`
export const LINE_HEIGHT = 1.25

/** Draws one mark. The capture screen, the editor and the export all use this, so they always match. */
export function drawMark(g: Context, m: Mark, marks: readonly Mark[], picture: Picture): void {
  g.save()
  g.strokeStyle = g.fillStyle = m.colour
  g.lineWidth = m.width
  g.lineCap = g.lineJoin = 'round'
  switch (m.kind) {
    case 'rectangle': g.lineJoin = 'miter'; g.strokeRect(m.rect.x, m.rect.y, m.rect.width, m.rect.height); break
    case 'ellipse': {
      const { x, y, width, height } = m.rect
      g.beginPath(); g.ellipse(x + width / 2, y + height / 2, width / 2, height / 2, 0, 0, Math.PI * 2); g.stroke()
      break
    }
    case 'redact': g.fillStyle = '#000'; g.fillRect(m.rect.x, m.rect.y, m.rect.width, m.rect.height); break
    case 'blur': case 'pixelate': drawObscured(g, m.kind, m.rect, m.width, picture); break
    case 'line': g.beginPath(); g.moveTo(m.from.x, m.from.y); g.lineTo(m.to.x, m.to.y); g.stroke(); break
    case 'arrow': {
      const angle = Math.atan2(m.to.y - m.from.y, m.to.x - m.from.x)
      const length = Math.hypot(m.to.x - m.from.x, m.to.y - m.from.y)
      const head = Math.min(Math.max(m.width * 4, 14), length)
      const wing = (side: number): [number, number] =>
        [m.to.x - head * Math.cos(angle + side * Math.PI / 6), m.to.y - head * Math.sin(angle + side * Math.PI / 6)]
      // The shaft stops inside the head so its round end can't blunt the tip.
      g.beginPath(); g.moveTo(m.from.x, m.from.y)
      g.lineTo(m.to.x - head * 0.7 * Math.cos(angle), m.to.y - head * 0.7 * Math.sin(angle)); g.stroke()
      g.beginPath(); g.moveTo(m.to.x, m.to.y); g.lineTo(...wing(1)); g.lineTo(...wing(-1)); g.closePath(); g.fill()
      break
    }
    case 'pen': case 'highlight':
      if (m.kind === 'highlight') { g.globalAlpha = 0.4; g.lineWidth = highlightWidth(m.width) }
      g.beginPath()
      m.points.forEach((p, i) => i ? g.lineTo(p.x, p.y) : g.moveTo(p.x, p.y))
      g.stroke()
      break
    case 'text':
      g.font = textFont(m.size); g.textBaseline = 'middle'
      m.text.split('\n').forEach((line, i) => g.fillText(line, m.at.x, m.at.y + m.size * LINE_HEIGHT * (i + 0.5)))
      break
    case 'step': {
      const r = stepRadius(m.width)
      g.beginPath(); g.arc(m.at.x, m.at.y, r, 0, Math.PI * 2); g.fill()
      g.fillStyle = readableOn(m.colour); g.font = `700 ${r * 1.15}px ${TEXT_FONT}`
      g.textAlign = 'center'; g.textBaseline = 'middle'
      g.fillText(String(stepNumber(marks, m.id) || marks.filter(x => x.kind === 'step').length + 1), m.at.x, m.at.y + r * 0.06)
    }
  }
  g.restore()
}

function drawObscured(g: Context, kind: 'blur' | 'pixelate', r: Rect, width: number, picture: Picture): void {
  if (r.width < 1 || r.height < 1) return
  g.beginPath(); g.rect(r.x, r.y, r.width, r.height); g.clip()
  if (kind === 'blur') {
    // Drawn from a little outside the box, or its edges would fade into the sharp picture.
    const radius = 4 + width * 2, pad = radius * 3
    const x = Math.max(0, r.x - pad), y = Math.max(0, r.y - pad)
    const w = Math.min(picture.width, r.x + r.width + pad) - x, h = Math.min(picture.height, r.y + r.height + pad) - y
    if (w <= 0 || h <= 0) return
    // The plain colour underneath stops sharp pixels showing through at the desktop's edge.
    g.fillStyle = '#808080'; g.fillRect(r.x, r.y, r.width, r.height)
    g.filter = `blur(${radius}px)`
    g.drawImage(picture, x, y, w, h, x, y, w, h)
    return
  }
  const block = 6 + width * 2
  const cols = Math.max(1, Math.ceil(r.width / block)), rows = Math.max(1, Math.ceil(r.height / block))
  const small = new OffscreenCanvas(cols, rows), s = small.getContext('2d')!
  s.imageSmoothingQuality = 'high'
  s.drawImage(picture, r.x, r.y, cols * block, rows * block, 0, 0, cols, rows)
  g.imageSmoothingEnabled = false
  g.drawImage(small, 0, 0, cols, rows, r.x, r.y, cols * block, rows * block)
}

/** Black or white, whichever reads better on the colour. */
export function readableOn(hex: string): string {
  const [r, g, b] = [1, 3, 5].map(i => parseInt(hex.slice(i, i + 2), 16) / 255) as [number, number, number]
  return r * 0.299 + g * 0.587 + b * 0.114 > 0.6 ? '#000000' : '#ffffff'
}

/** The finished picture: the region with its marks, at the desktop's own pixels. */
export function flatten(picture: Picture, marks: readonly Mark[], region: Rect): OffscreenCanvas {
  const out = new OffscreenCanvas(region.width, region.height), g = out.getContext('2d')!
  g.translate(-region.x, -region.y)
  g.drawImage(picture, 0, 0)
  for (const m of marks) drawMark(g, m, marks, picture)
  return out
}
