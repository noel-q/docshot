import type { Action, CaptureSession, Tool } from './core/session.ts'

export const COLOURS = [
  ['Red', '#e63333'], ['Green', '#33cc4d'], ['Blue', '#3380e6'], ['Yellow', '#f2cc1a'], ['Orange', '#f2801a'], ['White', '#ffffff'], ['Black', '#000000'],
] as const
export const WIDTHS = [2, 4, 7, 12] as const

const TOOLS: [Tool, string, string, string][] = [
  ['region', 'Region', 'Tab', '<path d="M3 7V3h4M13 3h4v4M17 13v4h-4M7 17H3v-4"/>'],
  ['select', 'Select', 'V', '<path d="M5 3l10 6-4.4 1.2L8 15z"/>'],
  ['rectangle', 'Rectangle', 'R', '<rect x="3" y="5" width="14" height="10"/>'],
  ['ellipse', 'Ellipse', 'O', '<ellipse cx="10" cy="10" rx="7" ry="5.5"/>'],
  ['arrow', 'Arrow', 'A', '<path d="M4 16L16 4M9 4h7v7"/>'],
  ['line', 'Line', 'L', '<path d="M4 16L16 4"/>'],
  ['pen', 'Pen', 'F', '<path d="M3 14c3-9 5-9 6-4s3 5 8-4"/>'],
  ['text', 'Text', 'T', '<path d="M4 6V4h12v2M10 4v12M8 16h4"/>'],
  ['step', 'Step number', 'N', '<circle cx="10" cy="10" r="7"/><path d="M8.5 8L10.5 6.7V13.5"/>'],
  ['highlight', 'Highlight', 'H', '<path d="M6 11l6-7 4 3.5-6 7H6zM3 17h14"/>'],
  ['redact', 'Redact', 'X', '<rect x="3" y="6" width="14" height="8" fill="currentColor"/>'],
  ['blur', 'Blur (can sometimes be undone; use Redact to hide secrets)', 'B', '<path d="M10 3c3 4 5 6 5 9a5 5 0 01-10 0c0-3 2-5 5-9z"/>'],
  ['pixelate', 'Pixelate (can sometimes be undone; use Redact to hide secrets)', 'P', '<path d="M3 3h5v5H3zM12 3h5v5h-5zM8 8h4v4H8zM3 12h5v5H3zM12 12h5v5h-5z"/>'],
]

export class Toolbar {
  readonly element: HTMLElement
  private readonly buttons: { button: HTMLButtonElement; pressed?: () => boolean; enabled?: () => boolean }[] = []
  private readonly doneGroup: HTMLElement[] = []
  private readonly session: () => CaptureSession | null
  private readonly changed: () => void

  constructor(element: HTMLElement, session: () => CaptureSession | null, changed: () => void) {
    this.element = element
    this.session = session
    this.changed = changed
    for (const [tool, name, key, icon] of TOOLS) {
      this.add(`${name} (${key})`, `<svg viewBox="0 0 20 20">${icon}</svg><kbd>${key}</kbd>`, s => s.setTool(tool), { pressed: s => s.tool === tool })
      if (tool === 'region' || tool === 'select') this.gap()
    }
    this.gap()
    for (const [name, value] of COLOURS) {
      this.add(name, '<i></i>', s => s.setStyle({ colour: value }), { pressed: s => s.colour === value, className: 'colour' }).style.setProperty('--swatch', value)
    }
    this.gap()
    for (const width of WIDTHS) {
      const size = 3 + width
      this.add(`${width} px`, `<i style="width:${size}px;height:${size}px"></i>`, s => s.setStyle({ width }), { pressed: s => s.width === width, className: 'width' })
    }
    this.gap()
    this.add('Undo (Ctrl+Z)', '<svg viewBox="0 0 20 20"><path d="M7 4L3 8l4 4M3 8h9a5 5 0 010 10H9"/></svg>', s => s.undo(), { enabled: s => s.canUndo })
    this.add('Redo (Ctrl+Y)', '<svg viewBox="0 0 20 20"><path d="M13 4l4 4-4 4M17 8H8a5 5 0 000 10h3"/></svg>', s => s.redo(), { enabled: s => s.canRedo })
    this.doneGroup.push(this.gap())
    const done = (action: Action, name: string, key: string, className = 'primary'): void => {
      this.doneGroup.push(this.add(`${name} (${key})`, `${name}<kbd>${key}</kbd>`, s => s.finish(action), { className }))
    }
    done('copy', 'Copy', 'Ctrl+C'); done('save', 'Save', 'Ctrl+S')
  }

  private add(title: string, html: string, press: (s: CaptureSession) => void,
    options: { pressed?: (s: CaptureSession) => boolean; enabled?: (s: CaptureSession) => boolean; className?: string } = {}): HTMLButtonElement {
    const button = document.createElement('button')
    button.type = 'button'; button.title = title; button.innerHTML = html; button.tabIndex = -1
    button.setAttribute('aria-label', title)
    if (options.className) button.className = options.className
    // Keeps the keyboard with the capture screen, so tool keys still work after a click.
    button.addEventListener('mousedown', e => e.preventDefault())
    button.addEventListener('click', () => { const s = this.session(); if (s) { press(s); this.changed() } })
    const ask = (test?: (s: CaptureSession) => boolean) => test && (() => { const s = this.session(); return !!s && test(s) })
    const pressed = ask(options.pressed), enabled = ask(options.enabled)
    this.buttons.push({ button, ...(pressed && { pressed }), ...(enabled && { enabled }) })
    this.element.append(button)
    return button
  }

  private gap(): HTMLElement {
    const gap = document.createElement('div')
    gap.className = 'gap'
    this.element.append(gap)
    return gap
  }

  /** Top centre of the active monitor, or beside an open region with Copy and Save added. */
  update(s: CaptureSession, scale: number): void {
    for (const b of this.buttons) {
      if (b.pressed) b.button.setAttribute('aria-pressed', String(b.pressed()))
      if (b.enabled) b.button.disabled = !b.enabled()
    }
    const open = !!s.region && !s.drawingRegion
    for (const e of this.doneGroup) e.hidden = !open
    this.element.classList.toggle('away', s.dragging)
    // Moving it mid-drag would slide it under the pointer.
    if (s.dragging) return
    const { offsetWidth: w, offsetHeight: h } = this.element
    const region = open ? s.region! : null
    const near = region ? { x: region.x + region.width / 2, y: region.y + region.height / 2 } : null
    const m = (near && s.setup.monitors.find(r => near.x >= r.x && near.x < r.x + r.width && near.y >= r.y && near.y < r.y + r.height)) || s.activeMonitor
    const screen = { left: m.x / scale, top: m.y / scale, right: (m.x + m.width) / scale, bottom: (m.y + m.height) / scale }
    let left = (screen.left + screen.right - w) / 2, top = screen.top + 12
    if (region) {
      const below = (region.y + region.height) / scale + 12, above = region.y / scale - h - 12
      left = (region.x + region.width / 2) / scale - w / 2
      top = below + h <= screen.bottom ? below : above >= screen.top ? above : screen.bottom - h - 12
    }
    left = Math.max(screen.left + 8, Math.min(left, screen.right - w - 8))
    this.element.style.translate = `${Math.round(left)}px ${Math.round(top)}px`
  }
}
