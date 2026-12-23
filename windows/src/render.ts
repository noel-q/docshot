import { readableOn } from './core/colour.ts'
import { type Rect, centre } from './core/geometry.ts'
import { type Mark, type Size, angleOf, bounds, extent, highlightWidth, stepLabel, stepNumber, stepRadius } from './core/marks.ts'
import type { Style } from './core/style.ts'

type Context = CanvasRenderingContext2D | OffscreenCanvasRenderingContext2D
export type Picture = HTMLCanvasElement | OffscreenCanvas
/** Part of the picture, with its top left corner at `x`, `y` on the desktop. */
interface Source { canvas: Picture; x: number; y: number }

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
  draw(g, m, marks, () => beneath(m, marks, picture))
}

/** `under` gives what the mark covers. Only blur and pixelate ask for it. */
function draw(g: Context, m: Mark, marks: readonly Mark[], under: () => Source): void {
  const canShade = m.kind !== 'blur' && m.kind !== 'pixelate' && m.kind !== 'redact' && m.kind !== 'highlight'
  if (!m.style.shadow || !canShade) { g.save(); paint(g, m, marks, under); g.restore(); return }
  // Painted once on its own first, so a border doesn't drop a shadow onto its own fill.
  const b = extent(m), pad = m.style.width * 5 + 20
  const x = Math.floor(b.x - pad), y = Math.floor(b.y - pad)
  const layer = new OffscreenCanvas(Math.ceil(b.width + pad * 2), Math.ceil(b.height + pad * 2)), l = layer.getContext('2d')!
  l.translate(-x, -y)
  paint(l, m, marks, under)
  g.save()
  g.shadowColor = 'rgb(0 0 0 / 0.55)'; g.shadowBlur = 8; g.shadowOffsetX = 2; g.shadowOffsetY = 3
  g.drawImage(layer, x, y)
  g.restore()
}

function paint(g: Context, m: Mark, marks: readonly Mark[], under: () => Source): void {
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
      paintObscured(g, m.kind, extent(m), s.strength, under())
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

const blurRadius = (strength: number): number => strength * 2
const blockSize = (strength: number): number => 2 + strength * 2

/** The area whose pixels a blur or pixelate mixes together, which is a little more than its box. */
function sampled(m: Mark): Rect {
  const r = extent(m), pad = m.kind === 'blur' ? blurRadius(m.style.strength) * 3 : blockSize(m.style.strength)
  return { x: r.x - pad, y: r.y - pad, width: r.width + pad * 2, height: r.height + pad * 2 }
}

/**
 * What a blur or pixelate covers: the picture with every earlier mark already on it.
 * Working from the bare picture would bring back whatever a redaction underneath had hidden.
 */
function beneath(m: Mark, marks: readonly Mark[], picture: Picture): Source {
  // A mark still being drawn isn't in the list yet, and goes on top of everything that is.
  const at = marks.findIndex(x => x.id === m.id), earlier = at < 0 ? marks : marks.slice(0, at)
  if (!earlier.length) return { canvas: picture, x: 0, y: 0 }
  let { x, y, width, height } = sampled(m), right = x + width, bottom = y + height
  // An earlier blur that shows here needs its own surroundings too, or it would come out different.
  for (const e of earlier.toReversed()) {
    if (e.kind !== 'blur' && e.kind !== 'pixelate') continue
    const r = sampled(e)
    if (r.x >= right || r.y >= bottom || r.x + r.width <= x || r.y + r.height <= y) continue
    x = Math.min(x, r.x); y = Math.min(y, r.y)
    right = Math.max(right, r.x + r.width); bottom = Math.max(bottom, r.y + r.height)
  }
  x = Math.max(0, Math.floor(x)); y = Math.max(0, Math.floor(y))
  width = Math.max(1, Math.min(picture.width, Math.ceil(right)) - x)
  height = Math.max(1, Math.min(picture.height, Math.ceil(bottom)) - y)
  const canvas = new OffscreenCanvas(width, height), g = canvas.getContext('2d')!, source = { canvas, x, y }
  g.translate(-x, -y)
  g.drawImage(picture, x, y, width, height, x, y, width, height)
  // Drawn in order, so what is on the canvas so far is what each one covers.
  for (const e of earlier) draw(g, e, marks, () => source)
  return source
}

/** Fills `r` with the hidden version of `under`. The caller has already clipped to the shape. */
function paintObscured(g: Context, kind: 'blur' | 'pixelate', r: Rect, strength: number, under: Source): void {
  if (r.width < 1 || r.height < 1) return
  const { canvas } = under
  if (kind === 'blur') {
    // Drawn from a little outside the box, or its edges would fade into the sharp picture.
    const radius = blurRadius(strength), pad = radius * 3
    const x = Math.max(under.x, r.x - pad), y = Math.max(under.y, r.y - pad)
    const w = Math.min(under.x + canvas.width, r.x + r.width + pad) - x, h = Math.min(under.y + canvas.height, r.y + r.height + pad) - y
    if (w <= 0 || h <= 0) return
    // Copied before the plain colour goes down, as `under` can be the canvas being drawn on.
    let from = under
    if (canvas === g.canvas) {
      from = { canvas: new OffscreenCanvas(canvas.width, canvas.height), x: under.x, y: under.y }
      from.canvas.getContext('2d')!.drawImage(canvas, 0, 0)
    }
    // The plain colour underneath stops sharp pixels showing through at the desktop's edge.
    g.fillStyle = '#808080'; g.fillRect(r.x, r.y, r.width, r.height)
    g.filter = `blur(${radius}px)`
    g.drawImage(from.canvas, x - from.x, y - from.y, w, h, x, y, w, h)
    return
  }
  const block = blockSize(strength)
  const cols = Math.max(1, Math.ceil(r.width / block)), rows = Math.max(1, Math.ceil(r.height / block))
  const small = new OffscreenCanvas(cols, rows), c = small.getContext('2d')!
  // Solid first. Blocks past the desktop's edge would otherwise be part see-through, with the sharp picture behind them.
  c.fillStyle = '#808080'; c.fillRect(0, 0, cols, rows)
  c.imageSmoothingQuality = 'high'
  c.drawImage(canvas, r.x - under.x, r.y - under.y, cols * block, rows * block, 0, 0, cols, rows)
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
