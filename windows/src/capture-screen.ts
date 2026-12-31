import { type Point, type Rect, handlePoints, turned, centre } from './core/geometry.ts'
import { rgbToHex } from './core/colour.ts'
import { type Mark, angleOf, bounds, corners, markHandles, textPadding } from './core/marks.ts'
import { type Action, CaptureSession, type Mods, type Snapshot } from './core/session.ts'
import { type Command, types } from './core/keys.ts'
import { $ } from './dom.ts'
import { chordFrom, keyName } from './key-names.ts'
import type { Frame } from './host.ts'
import { LINE_HEIGHT, drawMark, flatten, measureText, textFont } from './render.ts'
import { type Settings, saveSettings } from './settings.ts'
import { Toolbar } from './toolbar.ts'

const LENS_PIXELS = 15, LENS_SIZE = 150

/** A finished capture, with all it takes to open it again. */
export interface Capture { action: Action; image: OffscreenCanvas; frame: Frame; snapshot: Snapshot; region: Rect }

/** Shows one session: the frozen picture, finished marks and live feedback each on their own layer. */
export class CaptureScreen {
  private session: CaptureSession | null = null
  private frame: Frame | null = null
  private drawnMarks: readonly Mark[] | null = null
  private drawnTyping: number | undefined
  private queued = false
  private readonly settings: Settings
  private readonly ended: (capture: Capture | null, marks: readonly Mark[]) => void
  private readonly picture = $<HTMLCanvasElement>('picture')
  private readonly marks = $<HTMLCanvasElement>('marks')
  private readonly live = $<HTMLCanvasElement>('live')
  private readonly lens = $('lens')
  private readonly lensView = $<HTMLCanvasElement>('lens-view')
  private readonly lensText = $('lens-text')
  private readonly size = $('size')
  private readonly typing = $<HTMLTextAreaElement>('typing')
  private readonly toolbar: Toolbar
  private accent = ''

  /** `ended` gets null when the capture was cancelled, and always gets whatever had been drawn. */
  constructor(settings: Settings, ended: (capture: Capture | null, marks: readonly Mark[]) => void) {
    this.settings = settings
    this.ended = ended
    this.toolbar = new Toolbar($('toolbar'), () => this.session, () => this.changed(), settings, () => saveSettings(settings))
    const point = (e: MouseEvent): Point => ({ x: Math.floor(e.clientX * devicePixelRatio), y: Math.floor(e.clientY * devicePixelRatio) })
    const mods = (e: MouseEvent | KeyboardEvent): Mods => ({ shift: e.shiftKey, ctrl: e.ctrlKey, alt: e.altKey })
    const during = (act: (s: CaptureSession) => void) => { if (this.session) { act(this.session); this.changed() } }

    this.live.addEventListener('pointerdown', e => {
      if (this.session?.typingAt) { this.endTyping(); e.preventDefault(); return }
      if (e.button === 0 && this.session?.tool === 'eyedropper') { this.toolbar.picked(this.colourAt(point(e))); return }
      if (e.button === 0) { this.live.setPointerCapture(e.pointerId); during(s => s.press(point(e), mods(e))) }
      e.preventDefault()
    })
    this.live.addEventListener('pointermove', e => during(s => s.move(point(e), mods(e))))
    this.live.addEventListener('pointerup', e => { if (e.button === 0) during(s => s.release(point(e), mods(e))) })
    this.live.addEventListener('dblclick', e => during(s => s.editText(point(e))))
    addEventListener('contextmenu', e => { e.preventDefault(); if (e.target === this.live) during(s => s.secondary(point(e))) })
    addEventListener('keydown', e => {
      const s = this.session
      if (!s) return
      if (e.key === 'Escape' && this.toolbar.closePopover()) { e.preventDefault(); return }
      // A field in the options owns its keys.
      if (e.target instanceof HTMLInputElement) return
      if (s.typingAt) {
        // Enter ends the text and Shift+Enter starts a line. Esc keeps what was typed, as on the Mac.
        if (e.key === 'Escape' || (e.key === 'Enter' && !e.shiftKey && !e.ctrlKey && !e.altKey)) { e.preventDefault(); this.endTyping(); return }
        // Only with something held down, or the letter itself couldn't be typed.
        const chord = chordFrom(e), command: Command | null = types(chord) ? null : settings.keys.find('capture', chord)
        if (command === 'textBigger' || command === 'textSmaller') { e.preventDefault(); s.do(command); this.changed() }
        return
      }
      if (s.key(keyName(e), mods(e)) || e.key === 'Tab' || e.key === 'Alt') e.preventDefault()
      this.changed()
    })
    // Changing the text's options doesn't end the typing.
    // The scaling can change as the window moves onto the monitors.
    addEventListener('resize', () => { this.fit(); if (this.session) this.changed() })
    this.typing.addEventListener('blur', e => { if (this.session?.typingAt && !this.toolbar.contains(e.relatedTarget)) this.endTyping() })
  }

  /** Shows the shortcuts as they are set now. */
  relabel(): void { this.toolbar.relabel() }

  get active(): boolean { return this.session !== null }

  open(frame: Frame, options: { previous?: readonly Mark[]; keepRegion?: boolean; resume?: { from: Snapshot; mode: 'edit' | 'reselect' } } = {}): void {
    this.frame = frame
    this.fit()
    const { width, height } = frame.picture
    this.drawnMarks = null
    this.picture.getContext('2d', { alpha: false })!.drawImage(frame.picture, 0, 0)
    this.session = new CaptureSession({
      desktop: { x: 0, y: 0, width, height },
      monitors: frame.monitors, windows: frame.windows, pointer: frame.pointer,
      keys: this.settings.keys, keepRegion: options.keepRegion || this.settings.keepRegion, style: this.settings.style, measure: measureText,
      ...(options.previous && { previous: options.previous }),
    })
    if (options.resume) this.session.resume(options.resume.from, options.resume.mode)
    document.body.classList.add('capturing')
    this.typing.hidden = true
    this.changed()
  }

  /** One picture pixel to one screen pixel, whatever scaling the monitor uses. */
  private fit(): void {
    if (!this.frame) return
    const { width, height } = this.frame.picture
    for (const c of [this.picture, this.marks, this.live]) {
      if (c.width !== width || c.height !== height) { c.width = width; c.height = height }
      c.style.width = `${width / devicePixelRatio}px`
      c.style.height = `${height / devicePixelRatio}px`
    }
  }

  private changed(): void {
    const outcome = this.session?.outcome
    if (outcome && this.session && this.frame) {
      const session = this.session, frame = this.frame
      this.session = this.frame = null
      this.settings.style = session.style
      saveSettings(this.settings)
      this.toolbar.closePopover()
      document.body.classList.remove('capturing')
      this.ended(outcome.kind === 'cancelled' ? null : {
        action: outcome.action, frame, region: outcome.region, snapshot: session.snapshot(),
        image: flatten(frame.picture, session.marks, outcome.region),
      }, session.marks)
      return
    }
    if (this.session?.typingAt && this.typing.hidden) this.beginTyping(this.session)
    this.toolbar.setAway(!!this.session?.dragging)
    if (this.queued) return
    this.queued = true
    requestAnimationFrame(() => { this.queued = false; this.draw() })
  }

  private draw(): void {
    const s = this.session, frame = this.frame
    if (!s || !frame) return
    this.accent = getComputedStyle(document.documentElement).getPropertyValue('--ember').trim()
    // A text being changed is hidden while the text field stands in for it.
    const typingId = s.typingOver?.id
    if (this.drawnMarks !== s.marks || this.drawnTyping !== typingId) {
      this.drawnMarks = s.marks
      this.drawnTyping = typingId
      const g = this.marks.getContext('2d')!
      g.clearRect(0, 0, this.marks.width, this.marks.height)
      for (const m of s.marks) if (m.id !== typingId) drawMark(g, m, s.marks, frame.picture)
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
    if (s.typingAt) this.styleTyping(s)
    if (s.selected && !s.typingAt) {
      const m = s.selected, handles = markHandles(m)
      if (m.kind !== 'arrow' && m.kind !== 'line') {
        g.strokeStyle = this.accent; g.lineWidth = scale; g.setLineDash([4 * scale, 3 * scale])
        const [first, ...rest] = corners(m)
        g.beginPath(); g.moveTo(first.x, first.y); for (const p of rest) g.lineTo(p.x, p.y); g.closePath(); g.stroke(); g.setLineDash([])
        const turn = handles.find(([h]) => h === 'turn')?.[1]
        if (turn) {
          // Joined to the nearer side, as the handle moves below a mark at the top of the screen.
          const middle = (a: Point, b: Point): Point => ({ x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 })
          const top = middle(first, rest[0]!), bottom = middle(rest[1]!, rest[2]!)
          const from = Math.hypot(top.x - turn.x, top.y - turn.y) < Math.hypot(bottom.x - turn.x, bottom.y - turn.y) ? top : bottom
          g.beginPath(); g.moveTo(from.x, from.y); g.lineTo(turn.x, turn.y); g.stroke()
        }
      }
      this.drawHandles(g, handles.map(([, p]) => p), scale)
    }
    this.live.style.cursor = this.cursor(s)
    this.showSize(shown, scale)
    if (s.turning && s.selected) this.showAngle(s, angleOf(s.selected), scale)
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
    if (s.turning) return 'grabbing'
    if (over === 'turn') return 'grab'
    if (over) {
      // A turned box's corners point other ways, so the arrow turns with them.
      const ways = ['n', 'ne', 'e', 'se', 's', 'sw', 'w', 'nw'], turn = s.tool === 'region' || !s.selected ? 0 : angleOf(s.selected)
      return `${ways[(ways.indexOf(over) + Math.round(turn / (Math.PI / 4))) % 8]}-resize`
    }
    return s.tool === 'select' ? 'default' : s.tool === 'text' ? 'text' : 'crosshair'
  }

  private showSize(r: Rect | null, scale: number): void {
    this.size.hidden = !r
    if (!r) return
    this.size.textContent = `${r.width} × ${r.height}`
    const above = r.y / scale - 28
    this.size.style.translate = `${Math.max(4, r.x / scale)}px ${above > 4 ? above : r.y / scale + 6}px`
  }

  private showAngle(s: CaptureSession, angle: number, scale: number): void {
    this.size.hidden = false
    this.size.textContent = `${Math.round(angle * 180 / Math.PI) % 360}°`
    this.size.style.translate = `${s.pointer.x / scale + 16}px ${s.pointer.y / scale + 16}px`
  }

  /** The magnifier shows while a region is being picked, and gets out of the way otherwise. */
  private showLens(s: CaptureSession, frame: Frame, scale: number): void {
    this.lens.hidden = s.tool !== 'eyedropper' && (s.tool !== 'region' || (!!s.region && !s.drawingRegion))
    if (this.lens.hidden) return
    const { x, y } = s.pointer, half = (LENS_PIXELS - 1) / 2, cell = LENS_SIZE / LENS_PIXELS
    const g = this.lensView.getContext('2d')!
    g.imageSmoothingEnabled = false
    g.fillStyle = '#000'; g.fillRect(0, 0, LENS_SIZE, LENS_SIZE)
    g.drawImage(frame.picture, x - half, y - half, LENS_PIXELS, LENS_PIXELS, 0, 0, LENS_SIZE, LENS_SIZE)
    g.strokeStyle = this.accent; g.lineWidth = 2
    g.strokeRect(half * cell, half * cell, cell, cell)
    this.lensText.textContent = `${x}, ${y}\n${this.colourAt(s.pointer).toUpperCase()}`
    // Flips to the other side of the pointer near an edge of the monitor.
    const m = s.activeMonitor, px = x / scale, py = y / scale, gap = 20, height = LENS_SIZE + 46
    const left = px + gap + LENS_SIZE > (m.x + m.width) / scale ? px - gap - LENS_SIZE : px + gap
    const top = py + gap + height > (m.y + m.height) / scale ? py - gap - height : py + gap
    this.lens.style.translate = `${left}px ${top}px`
  }

  private colourAt(p: Point): string {
    const g = this.frame!.picture.getContext('2d') as OffscreenCanvasRenderingContext2D
    const [r, green, b] = g.getImageData(p.x, p.y, 1, 1).data
    return rgbToHex(r!, green!, b!)
  }

  private beginTyping(s: CaptureSession): void {
    this.typing.value = s.typingOver?.text ?? ''
    this.typing.hidden = false
    this.styleTyping(s)
    this.typing.focus()
    this.typing.select()
  }

  /** Makes the text field look like the mark it will become. */
  private styleTyping(s: CaptureSession): void {
    const style = s.shownStyle, scale = devicePixelRatio, pad = textPadding(style), at = s.typingAt!
    // Turned about its top left corner, which is the point that stays put as the text grows.
    const over = s.typingOver, angle = over?.angle ?? 0
    const box = over ? bounds(over) : null, corner = box ? turned({ x: at.x - pad, y: at.y - pad }, centre(box), angle) : { x: at.x - pad, y: at.y - pad }
    Object.assign(this.typing.style, {
      translate: `${corner.x / scale}px ${corner.y / scale}px`, rotate: `${angle}rad`, transformOrigin: '0 0', padding: `${pad / scale}px`,
      font: textFont(style, style.textSize / scale), lineHeight: String(LINE_HEIGHT), color: style.colour,
      background: style.textFill ?? 'transparent', borderRadius: `${Math.min(style.textSize * 0.2, 12) / scale}px`,
      boxShadow: style.textBorder ? `0 0 0 ${Math.max(2, style.textSize / 14) / 2 / scale}px ${style.textBorder}` : 'none',
    })
  }

  private endTyping(): void {
    if (!this.session?.typingAt) return
    this.session.finishText(this.typing.value.replace(/\s+$/, ''))
    this.typing.hidden = true
    this.changed()
  }
}
