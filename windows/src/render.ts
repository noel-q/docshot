import { readableOn } from './core/colour.ts'
import { type Rect, centre } from './core/geometry.ts'
import { type Mark, type Size, angleOf, bounds, extent, highlightWidth, stepLabel, stepNumber, stepRadius } from './core/marks.ts'
import type { Style } from './core/style.ts'

type Context = CanvasRenderingContext2D | OffscreenCanvasRenderingContext2D
export type Picture = HTMLCanvasElement | OffscreenCanvas

const FONT = '"Segoe UI", system-ui, sans-serif'
export const textFont = (s: Style, size = s.textSize): string => `${s.italic ? 'italic ' : ''}${s.bold ? 700 : 400} ${size}px ${FONT}`
export const LINE_HEIGHT = 1.25

let ruler: OffscreenCanvasRenderingContext2D | null = null
export function measureText(text: string, style: Style): Size {
  ruler ??= new OffscreenCanvas(1, 1).getContext('2d')!
  ruler.font = textFont(style)
  const lines = text.split('\n')
  return {
    width: Math.ceil(Math.max(...lines.map(l => ruler!.measureText(l).width))),
    height: Math.ceil(lines.length * style.textSize * LINE_HEIGHT),
  }
}

/** Draws one mark. The capture screen, the export and later the editor all use this, so they always match. */
export function drawMark(g: Context, m: Mark, marks: readonly Mark[], picture: Picture): void {
  const canShade = m.kind !== 'blur' && m.kind !== 'pixelate' && m.kind !== 'redact' && m.kind !== 'highlight'
  if (!m.style.shadow || !canShade) { g.save(); paint(g, m, marks, picture); g.restore(); return }
  // Painted once on its own first, so a border doesn't drop a shadow onto its own fill.
  const b = extent(m), pad = m.style.width * 5 + 20
  const x = Math.floor(b.x - pad), y = Math.floor(b.y - pad)
  const layer = new OffscreenCanvas(Math.ceil(b.width + pad * 2), Math.ceil(b.height + pad * 2)), l = layer.getContext('2d')!
  l.translate(-x, -y)
  paint(l, m, marks, picture)
  g.save()
  g.shadowColor = 'rgb(0 0 0 / 0.55)'; g.shadowBlur = 8; g.shadowOffsetX = 2; g.shadowOffsetY = 3
  g.drawImage(layer, x, y)
  g.restore()
}

function paint(g: Context, m: Mark, marks: readonly Mark[], picture: Picture): void {
  const s = m.style
  g.strokeStyle = g.fillStyle = s.colour
  g.lineWidth = s.width
  g.lineCap = g.lineJoin = 'round'
  const upright = g.getTransform(), angle = angleOf(m)
  if (angle) {
    const c = centre(bounds(m))
    g.translate(c.x, c.y); g.rotate(angle); g.translate(-c.x, -c.y)
  }
  switch (m.kind) {
    case 'rectangle': case 'ellipse': {
      const { x, y, width, height } = m.rect
      g.beginPath()
      if (m.kind === 'ellipse') g.ellipse(x + width / 2, y + height / 2, width / 2, height / 2, 0, 0, Math.PI * 2)
      else if (s.corner) g.roundRect(x, y, width, height, Math.min(s.corner, width / 2, height / 2))
      else { g.lineJoin = 'miter'; g.rect(x, y, width, height) }
      if (s.shape !== 'outline') { g.fillStyle = s.shape === 'both' ? s.fill : s.colour; g.globalAlpha = s.fillOpacity; g.fill(); g.globalAlpha = 1 }
      if (s.shape !== 'filled') { setDash(g, s); g.stroke() }
      break
    }
    case 'redact': g.fillStyle = '#000'; g.fillRect(m.rect.x, m.rect.y, m.rect.width, m.rect.height); break
    case 'blur': case 'pixelate':
      // Only the shape turns. What shows through it stays lined up with the picture.
      g.beginPath(); g.rect(m.rect.x, m.rect.y, m.rect.width, m.rect.height); g.clip()
      g.setTransform(upright)
      paintObscured(g, m.kind, extent(m), s.strength, picture)
      break
    case 'line': g.beginPath(); g.moveTo(m.from.x, m.from.y); g.lineTo(m.to.x, m.to.y); setDash(g, s); g.stroke(); break
    case 'arrow': {
      const angle = Math.atan2(m.to.y - m.from.y, m.to.x - m.from.x), cos = Math.cos(angle), sin = Math.sin(angle)
      const length = Math.hypot(m.to.x - m.from.x, m.to.y - m.from.y), both = s.heads === 'both', open = s.heads === 'open'
      const head = Math.min(Math.max(s.width * 4, 14), both ? length / 2 : length)
      // The shaft stops inside a solid head so its round end can't blunt the tip.
      const inset = open ? 0 : head * 0.7, tail = both ? inset : 0
      g.save(); setDash(g, s)
      g.beginPath(); g.moveTo(m.from.x + tail * cos, m.from.y + tail * sin); g.lineTo(m.to.x - inset * cos, m.to.y - inset * sin); g.stroke()
      g.restore()
      const drawHead = (x: number, y: number, a: number): void => {
        const wing = (side: number): [number, number] => [x - head * Math.cos(a + side * Math.PI / 6), y - head * Math.sin(a + side * Math.PI / 6)]
        g.beginPath(); g.moveTo(...wing(1)); g.lineTo(x, y); g.lineTo(...wing(-1))
        if (open) g.stroke(); else { g.closePath(); g.fill() }
      }
      drawHead(m.to.x, m.to.y, angle)
      if (both) drawHead(m.from.x, m.from.y, angle + Math.PI)
      break
    }
    case 'pen': case 'highlight':
      if (m.kind === 'highlight') { g.globalAlpha = 0.4; g.lineWidth = highlightWidth(s.width) } else setDash(g, s)
      g.beginPath()
      m.points.forEach((p, i) => i ? g.lineTo(p.x, p.y) : g.moveTo(p.x, p.y))
      g.stroke()
      break
    case 'text': {
      const b = bounds(m), radius = Math.min(s.textSize * 0.2, 12)
      g.beginPath(); g.roundRect(b.x, b.y, b.width, b.height, radius)
      if (s.textFill) { g.fillStyle = s.textFill; g.fill() }
      if (s.textBorder) { g.strokeStyle = s.textBorder; g.lineWidth = Math.max(2, s.textSize / 14); g.stroke() }
      g.fillStyle = s.colour; g.font = textFont(s); g.textBaseline = 'middle'
      m.text.split('\n').forEach((line, i) => g.fillText(line, m.at.x, m.at.y + s.textSize * LINE_HEIGHT * (i + 0.5)))
      break
    }
    case 'step': {
      const r = stepRadius(s.width)
      const n = stepNumber(marks, m.id) || marks.filter(x => x.kind === 'step').length + 1
      const label = stepLabel(n, s.stepLabels)
      g.beginPath(); g.arc(m.at.x, m.at.y, r, 0, Math.PI * 2); g.fill()
      g.fillStyle = readableOn(s.colour); g.font = `700 ${r * (label.length > 1 ? 0.95 : 1.15)}px ${FONT}`
      g.textAlign = 'center'; g.textBaseline = 'middle'
      g.fillText(label, m.at.x, m.at.y + r * 0.06)
    }
  }
}

function setDash(g: Context, s: Style): void {
  const w = s.width
  // Dots are zero-length dashes with round ends. Dashes get flat ends, or the ends would close the gaps.
  if (s.dash === 'dot') { g.lineCap = 'round'; g.setLineDash([0, w * 2]) }
  if (s.dash === 'dash') { g.lineCap = 'butt'; g.setLineDash([w * 3, w * 2]) }
  if (s.dash === 'dashdot') { g.lineCap = 'butt'; g.setLineDash([w * 3, w * 1.5, w, w * 1.5]) }
}

/** Fills `r` with the hidden version of the picture. The caller has already clipped to the shape. */
function paintObscured(g: Context, kind: 'blur' | 'pixelate', r: Rect, strength: number, picture: Picture): void {
  if (r.width < 1 || r.height < 1) return
  if (kind === 'blur') {
    // Drawn from a little outside the box, or its edges would fade into the sharp picture.
    const radius = strength * 2, pad = radius * 3
    const x = Math.max(0, r.x - pad), y = Math.max(0, r.y - pad)
    const w = Math.min(picture.width, r.x + r.width + pad) - x, h = Math.min(picture.height, r.y + r.height + pad) - y
    if (w <= 0 || h <= 0) return
    // The plain colour underneath stops sharp pixels showing through at the desktop's edge.
    g.fillStyle = '#808080'; g.fillRect(r.x, r.y, r.width, r.height)
    g.filter = `blur(${radius}px)`
    g.drawImage(picture, x, y, w, h, x, y, w, h)
    return
  }
  const block = 2 + strength * 2
  const cols = Math.max(1, Math.ceil(r.width / block)), rows = Math.max(1, Math.ceil(r.height / block))
  const small = new OffscreenCanvas(cols, rows), c = small.getContext('2d')!
  c.imageSmoothingQuality = 'high'
  c.drawImage(picture, r.x, r.y, cols * block, rows * block, 0, 0, cols, rows)
  g.imageSmoothingEnabled = false
  g.drawImage(small, 0, 0, cols, rows, r.x, r.y, cols * block, rows * block)
}

/** The finished picture: the region with its marks, at the desktop's own pixels. */
export function flatten(picture: Picture, marks: readonly Mark[], region: Rect): OffscreenCanvas {
  const out = new OffscreenCanvas(region.width, region.height), g = out.getContext('2d')!
  g.translate(-region.x, -region.y)
  g.drawImage(picture, 0, 0)
  for (const m of marks) drawMark(g, m, marks, picture)
  return out
}
