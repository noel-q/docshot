import { type Point, type Rect, handlePoints } from './core/geometry.ts'
import { type Mark, bounds, markHandles, textSize } from './core/marks.ts'
import { CaptureSession, type Mods } from './core/session.ts'
import type { Frame, Host } from './host.ts'
import { LINE_HEIGHT, drawMark, flatten, textFont } from './render.ts'
import { Toolbar } from './toolbar.ts'

const $ = <T extends HTMLElement>(id: string): T => document.getElementById(id) as T
const LENS_PIXELS = 15, LENS_SIZE = 150

/** Shows one session: the frozen picture, finished marks and live feedback each on their own layer. */
export class CaptureScreen {
  private session: CaptureSession | null = null
  private frame: Frame | null = null
  private drawnMarks: readonly Mark[] | null = null
  private queued = false
  private readonly host: Host
  private readonly picture = $<HTMLCanvasElement>('picture')
  private readonly marks = $<HTMLCanvasElement>('marks')
  private readonly live = $<HTMLCanvasElement>('live')
  private readonly lens = $('lens')
  private readonly lensView = $<HTMLCanvasElement>('lens-view')
  private readonly lensText = $('lens-text')
  private readonly size = $('size')
  private readonly typing = $<HTMLTextAreaElement>('typing')
  private readonly toolbar: Toolbar
  private readonly accent = getComputedStyle(document.documentElement).getPropertyValue('--ember').trim()

  constructor(host: Host) {
    this.host = host
    this.toolbar = new Toolbar($('toolbar'), () => this.session, () => this.changed())
    const point = (e: MouseEvent): Point => ({ x: Math.floor(e.clientX * devicePixelRatio), y: Math.floor(e.clientY * devicePixelRatio) })
    const mods = (e: MouseEvent | KeyboardEvent): Mods => ({ shift: e.shiftKey, ctrl: e.ctrlKey, alt: e.altKey })
    const during = (act: (s: CaptureSession) => void) => { if (this.session) { act(this.session); this.changed() } }

    this.live.addEventListener('pointerdown', e => {
      if (this.session?.typingAt) { this.endTyping(); e.preventDefault(); return }
      if (e.button === 0) { this.live.setPointerCapture(e.pointerId); during(s => s.press(point(e))) }
      e.preventDefault()
    })
    this.live.addEventListener('pointermove', e => during(s => s.move(point(e), mods(e))))
    this.live.addEventListener('pointerup', e => { if (e.button === 0) during(s => s.release(point(e), mods(e))) })
    addEventListener('contextmenu', e => { e.preventDefault(); if (e.target === this.live) during(s => s.secondary(point(e))) })
    addEventListener('keydown', e => {
      const s = this.session
      if (!s) return
      if (s.typingAt) {
        // Enter ends the text and Shift+Enter starts a line. Esc keeps what was typed, as on the Mac.
        if (e.key === 'Escape' || (e.key === 'Enter' && !e.shiftKey)) { e.preventDefault(); this.endTyping() }
        return
      }
      if (s.key(e.key, mods(e)) || e.key === 'Tab' || e.key === 'Alt') e.preventDefault()
      this.changed()
    })
    this.typing.addEventListener('blur', () => { if (this.session?.typingAt) this.endTyping() })
    host.onCapture(frame => this.start(frame))
  }

  private start(frame: Frame): void {
    const { width, height } = frame.picture
    this.frame = frame
    this.drawnMarks = null
    for (const c of [this.picture, this.marks, this.live]) {
      if (c.width !== width || c.height !== height) { c.width = width; c.height = height }
      c.style.width = `${width / devicePixelRatio}px`
      c.style.height = `${height / devicePixelRatio}px`
    }
    this.picture.getContext('2d', { alpha: false })!.drawImage(frame.picture, 0, 0)
    this.session = new CaptureSession({
      desktop: { x: 0, y: 0, width, height },
      monitors: frame.monitors, windows: frame.windows, keepRegion: frame.keepRegion, pointer: frame.pointer,
    })
    this.typing.hidden = true
    this.changed()
  }

  private changed(): void {
    const outcome = this.session?.outcome
    if (outcome && this.session && this.frame) {
      const { marks } = this.session, { picture } = this.frame
      this.session = null
      if (outcome.kind === 'cancelled') this.host.cancel()
      else void this.host.finish(outcome.action, flatten(picture, marks, outcome.region))
      return
    }
    if (this.session?.typingAt && this.typing.hidden) this.beginTyping(this.session)
    if (this.queued) return
    this.queued = true
    requestAnimationFrame(() => { this.queued = false; this.draw() })
  }

  private draw(): void {
    const s = this.session, frame = this.frame
    if (!s || !frame) return
    if (this.drawnMarks !== s.marks) {
      this.drawnMarks = s.marks
      const g = this.marks.getContext('2d')!
      g.clearRect(0, 0, this.marks.width, this.marks.height)
      for (const m of s.marks) drawMark(g, m, s.marks, frame.picture)
    }
    const g = this.live.getContext('2d')!
    const scale = devicePixelRatio
    g.clearRect(0, 0, this.live.width, this.live.height)
    const shown = s.region ?? s.hover
    if (s.tool === 'region' || s.region) {
      g.fillStyle = 'rgb(0 0 0 / 0.35)'
      g.fillRect(0, 0, this.live.width, this.live.height)
      if (shown) {
        g.clearRect(shown.x, shown.y, shown.width, shown.height)
        g.strokeStyle = this.accent; g.lineWidth = 2 * scale
        g.strokeRect(shown.x - scale, shown.y - scale, shown.width + 2 * scale, shown.height + 2 * scale)
      }
    }
    if (s.draft) drawMark(g, s.draft, s.marks, frame.picture)
    if (s.tool === 'region' && s.region && !s.drawingRegion) this.drawHandles(g, Object.values(handlePoints(s.region)), scale)
    if (s.selected) {
      const m = s.selected, b = bounds(m)
      if (m.kind !== 'arrow' && m.kind !== 'line') {
        g.strokeStyle = this.accent; g.lineWidth = scale; g.setLineDash([4 * scale, 3 * scale])
        g.strokeRect(b.x - 4, b.y - 4, b.width + 8, b.height + 8); g.setLineDash([])
      }
      this.drawHandles(g, markHandles(m).map(([, p]) => p), scale)
    }
    this.live.style.cursor = this.cursor(s)
    this.showSize(shown, scale)
    this.showLens(s, frame, scale)
    this.toolbar.update(s, scale)
  }

  private drawHandles(g: CanvasRenderingContext2D, points: Point[], scale: number): void {
    g.fillStyle = '#fff'; g.strokeStyle = this.accent; g.lineWidth = 1.5 * scale
    for (const p of points) { g.beginPath(); g.arc(p.x, p.y, 5 * scale, 0, Math.PI * 2); g.fill(); g.stroke() }
  }

  private cursor(s: CaptureSession): string {
    const over = s.handleAt(s.pointer)
    if (over === 'move') return 'move'
    if (over === 'from' || over === 'to') return 'crosshair'
    if (over) return `${over}-resize`
    return s.tool === 'select' ? 'default' : s.tool === 'text' ? 'text' : 'crosshair'
  }

  private showSize(r: Rect | null, scale: number): void {
    this.size.hidden = !r
    if (!r) return
    this.size.textContent = `${r.width} × ${r.height}`
    const above = r.y / scale - 28
    this.size.style.translate = `${Math.max(4, r.x / scale)}px ${above > 4 ? above : r.y / scale + 6}px`
  }

  /** The magnifier shows while a region is being picked, and gets out of the way otherwise. */
  private showLens(s: CaptureSession, frame: Frame, scale: number): void {
    this.lens.hidden = s.tool !== 'region' || (!!s.region && !s.drawingRegion)
    if (this.lens.hidden) return
    const { x, y } = s.pointer, half = (LENS_PIXELS - 1) / 2, cell = LENS_SIZE / LENS_PIXELS
    const g = this.lensView.getContext('2d')!
    g.imageSmoothingEnabled = false
    g.fillStyle = '#000'; g.fillRect(0, 0, LENS_SIZE, LENS_SIZE)
    g.drawImage(frame.picture, x - half, y - half, LENS_PIXELS, LENS_PIXELS, 0, 0, LENS_SIZE, LENS_SIZE)
    g.strokeStyle = this.accent; g.lineWidth = 2
    g.strokeRect(half * cell, half * cell, cell, cell)
    const context = frame.picture.getContext('2d') as OffscreenCanvasRenderingContext2D
    const hex = [...context.getImageData(x, y, 1, 1).data.slice(0, 3)].map(v => v.toString(16).padStart(2, '0')).join('')
    this.lensText.textContent = `${x}, ${y}\n#${hex.toUpperCase()}`
    // Flips to the other side of the pointer near an edge of the monitor.
    const m = s.activeMonitor, px = x / scale, py = y / scale, gap = 20, height = LENS_SIZE + 46
    const left = px + gap + LENS_SIZE > (m.x + m.width) / scale ? px - gap - LENS_SIZE : px + gap
    const top = py + gap + height > (m.y + m.height) / scale ? py - gap - height : py + gap
    this.lens.style.translate = `${left}px ${top}px`
  }

  private beginTyping(s: CaptureSession): void {
    const size = textSize(s.width), scale = devicePixelRatio
    Object.assign(this.typing.style, {
      translate: `${s.typingAt!.x / scale}px ${s.typingAt!.y / scale}px`,
      font: textFont(size / scale), lineHeight: String(LINE_HEIGHT), color: s.colour,
    })
    this.typing.value = ''
    this.typing.hidden = false
    this.typing.focus()
  }

  private endTyping(): void {
    const s = this.session
    if (!s?.typingAt) return
    const text = this.typing.value.replace(/\s+$/, ''), size = textSize(s.width), lines = text.split('\n')
    const g = this.marks.getContext('2d')!
    g.save(); g.font = textFont(size)
    const width = Math.ceil(Math.max(...lines.map(l => g.measureText(l).width)))
    g.restore()
    s.finishText(text, { width, height: Math.ceil(lines.length * size * LINE_HEIGHT) })
    this.typing.hidden = true
    this.changed()
  }
}
