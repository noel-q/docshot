import { COLOURS, colourPicker } from './colour-picker.ts'
import type { Action, CaptureSession, Tool } from './core/session.ts'
import { LIMITS, type NumberOption, OPTIONS, type Option, type Style, applies } from './core/style.ts'
import type { Command } from './core/keys.ts'
import type { MarkKind } from './core/marks.ts'
import { ICONS, Popover, button, element, icon, slider } from './dom.ts'
import { settingsPanel } from './settings-panel.ts'
import type { Settings } from './settings.ts'

type ColourOption = 'colour' | 'fill' | 'textFill' | 'textBorder'

const TOOLS: [Tool, string, string][] = [
  ['region', 'Region', '<path d="M3 7V3h4M13 3h4v4M17 13v4h-4M7 17H3v-4"/>'],
  ['select', 'Select', '<path d="M5 3l10 6-4.4 1.2L8 15z"/>'],
  ['rectangle', 'Rectangle', '<rect x="3" y="5" width="14" height="10"/>'],
  ['ellipse', 'Ellipse', '<ellipse cx="10" cy="10" rx="7" ry="5.5"/>'],
  ['arrow', 'Arrow', '<path d="M4 16L16 4M9 4h7v7"/>'],
  ['line', 'Line', '<path d="M4 16L16 4"/>'],
  ['pen', 'Pen', '<path d="M3 14c3-9 5-9 6-4s3 5 8-4"/>'],
  ['text', 'Text', '<path d="M4 6V4h12v2M10 4v12M8 16h4"/>'],
  ['step', 'Step number', '<circle cx="10" cy="10" r="7"/><path d="M8.5 8L10.5 6.7V13.5"/>'],
  ['highlight', 'Highlight', '<path d="M6 11l6-7 4 3.5-6 7H6zM3 17h14"/>'],
  ['redact', 'Redact', '<rect x="3" y="6" width="14" height="8" fill="currentColor"/>'],
  ['blur', 'Blur (can sometimes be undone; use Redact to hide secrets)', '<path d="M10 3c3 4 5 6 5 9a5 5 0 01-10 0c0-3 2-5 5-9z"/>'],
  ['pixelate', 'Pixelate (can sometimes be undone; use Redact to hide secrets)', '<path d="M3 3h5v5H3zM12 3h5v5h-5zM8 8h4v4H8zM3 12h5v5H3zM12 12h5v5h-5z"/>'],
  ['eyedropper', 'Pick a colour from the screen', ICONS.dropper],
]

const line = (dash: string): string => `<path d="M2 10h16" stroke-width="2.4" ${dash}/>`
const CHOICES: { [K in 'shape' | 'dash' | 'heads' | 'stepLabels']: [Style[K], string, string][] } = {
  shape: [
    ['outline', 'Outline', `${icon('<rect x="3" y="5" width="14" height="10" rx="1"/>')}Outline`],
    ['filled', 'Filled', `${icon('<rect x="3" y="5" width="14" height="10" rx="1" fill="currentColor"/>')}Filled`],
    ['both', 'Outline and fill', `${icon('<rect x="3" y="5" width="14" height="10" rx="1"/><path d="M6.5 8.5h7v3h-7z" fill="currentColor"/>')}Both`],
  ],
  dash: [
    ['solid', 'Solid line', icon(line(''))],
    ['dash', 'Dashed line', icon(line('stroke-linecap="butt" stroke-dasharray="4.4 1.4"'))],
    ['dot', 'Dotted line', icon(line('stroke-dasharray="0 4"'))],
    ['dashdot', 'Dash and dot line', icon(line('stroke-linecap="butt" stroke-dasharray="6 2 2 2"'))],
  ],
  heads: [
    ['end', 'Solid arrowhead', icon('<path d="M2 10h9"/><path d="M11 6l7 4-7 4z" fill="currentColor"/>')],
    ['both', 'Arrowhead at both ends', icon('<path d="M7 10h6"/><path d="M13 6.5l5 3.5-5 3.5zM7 6.5L2 10l5 3.5z" fill="currentColor"/>')],
    ['open', 'Open arrowhead', icon('<path d="M2 10h16M12 5l6 5-6 5"/>')],
  ],
  stepLabels: [['numbers', 'Numbers', '<b>1 2</b>'], ['letters', 'Letters', '<b>A B</b>']],
}

/** The tools, with the options for the tool or mark in use on a second row. */
export class Toolbar {
  private readonly root: HTMLElement
  private readonly session: () => CaptureSession | null
  private readonly changed: () => void
  private readonly popover = new Popover()
  private readonly options = element('bar options')
  private readonly doneGroup: HTMLElement[] = []
  private readonly refresh: ((s: CaptureSession) => void)[] = []
  private readonly labels: (() => void)[] = []
  private readonly settings: Settings
  private optionRefresh: ((style: Style) => void)[] = []
  private shownKind: MarkKind | null = null
  /** Which colour the eyedropper sets. */
  private target: ColourOption = 'colour'

  constructor(root: HTMLElement, session: () => CaptureSession | null, changed: () => void, settings: Settings, saveSettings: () => void) {
    this.root = root
    this.session = session
    this.changed = changed
    this.settings = settings
    const bar = element('bar')
    this.options.hidden = true
    root.append(bar, this.options)
    const act = (title: string, html: string, press: (s: CaptureSession) => void, command?: Command, shown = true, className = 'tool'): HTMLButtonElement => {
      const b = button(title, html, () => this.act(press), className)
      if (command) this.label(b, title, command, shown)
      bar.append(b)
      return b
    }
    const gap = (): HTMLElement => { const g = element('gap'); bar.append(g); return g }

    for (const [tool, name, paths] of TOOLS) {
      const b = act(name, icon(paths), s => {
        if (tool === 'eyedropper') this.target = 'colour'
        s.setTool(tool)
      }, tool)
      this.refresh.push(s => b.setAttribute('aria-pressed', String(s.tool === tool)))
      if (tool === 'select' || tool === 'pixelate') gap()
    }
    gap()
    const undo = act('Undo', icon(ICONS.undo), s => s.undo(), 'undo', false), redo = act('Redo', icon(ICONS.redo), s => s.redo(), 'redo', false)
    const back = act('Bring back the last drawings', icon(ICONS.back), s => s.bringBack(), 'bringBack')
    this.refresh.push(s => { undo.disabled = !s.canUndo; redo.disabled = !s.canRedo; back.hidden = !s.canBringBack })

    const more = button('Settings', icon(ICONS.settings), b => this.popover.toggle(b, () => settingsPanel(settings, () => {
      saveSettings()
      this.act(s => { s.keepRegion = settings.keepRegion })
    })), 'tool')
    bar.append(more)
    act('Cancel this capture', icon(ICONS.close), s => s.cancel())

    this.doneGroup.push(gap())
    const done = (action: Action & Command, name: string, className: string): void => {
      this.doneGroup.push(act(name, name, s => s.finish(action), action, true, className))
    }
    done('pin', 'Pin', 'done'); done('save', 'Save', 'done'); done('copy', 'Copy', 'done primary')
  }

  /** Names a button's shortcut in its tooltip and, with `shown`, under it. */
  private label(b: HTMLButtonElement, title: string, command: Command, shown: boolean): void {
    const key = document.createElement('kbd')
    if (shown) b.append(key)
    const show = (): void => {
      b.title = this.settings.keys.titled(title, command)
      key.textContent = this.settings.keys.label(command)
      key.hidden = !key.textContent
    }
    this.labels.push(show)
    show()
  }

  relabel(): void { for (const show of this.labels) show() }

  contains(node: EventTarget | null): boolean {
    return node instanceof Element && !!node.closest('#toolbar, .popover')
  }

  /** True when there was a panel to close. */
  closePopover(): boolean {
    const open = this.popover.open
    this.popover.close()
    return open
  }

  /** The eyedropper found a colour. */
  picked(colour: string): void {
    this.act(s => { s.setStyle({ [this.target]: colour }); s.leaveEyedropper() })
    this.target = 'colour'
  }

  /** Out of the way during a drag. Set at once, not with the next frame, or a quick click would go through it. */
  setAway(away: boolean): void { this.root.classList.toggle('away', away) }

  private act(press: (s: CaptureSession) => void): void {
    const s = this.session()
    if (s) { press(s); this.changed() }
  }

  private set(change: Partial<Style>, group: string | null = null): void { this.act(s => s.setStyle(change, group)) }

  private buildOptions(kind: MarkKind | null): void {
    this.popover.close()
    this.optionRefresh = []
    this.options.replaceChildren()
    for (const option of kind ? OPTIONS[kind] : []) {
      if (this.options.childElementCount) this.options.append(element('gap'))
      const controls = this.control(option, kind!)
      this.options.append(...controls)
      this.optionRefresh.push(style => { for (const c of controls) c.inert = !applies(option, kind!, style) })
    }
    this.options.hidden = !this.options.childElementCount
  }

  private control(option: Option, kind: MarkKind): HTMLElement[] {
    switch (option) {
      case 'colour': return [this.colourButton('colour', 'Any colour', ''), ...COLOURS.map(([name, value]) => {
        const b = button(name, '<i></i>', () => this.set({ colour: value }), 'colour')
        b.style.setProperty('--swatch', value)
        this.optionRefresh.push(s => b.setAttribute('aria-pressed', String(s.colour === value)))
        return b
      })]
      case 'fill': return [this.colourButton('fill', 'Fill', 'Fill')]
      case 'textFill': return [this.colourButton('textFill', 'Fill behind the text', 'Fill')]
      case 'textBorder': return [this.colourButton('textBorder', 'Border round the text', 'Border')]
      case 'shadow': return [this.toggle('shadow', 'Shadow', 'Shadow')]
      case 'textStyle': return [this.toggle('bold', 'Bold', '<b>B</b>'), this.toggle('italic', 'Italic', '<em>I</em>')]
      case 'shape': case 'dash': case 'heads': case 'stepLabels': return CHOICES[option].map(([value, title, html]) => {
        const b = button(title, html, () => this.set({ [option]: value }), 'choice')
        this.optionRefresh.push(s => b.setAttribute('aria-pressed', String(s[option] === value)))
        return b
      })
      case 'width': return [this.number('width', kind === 'step' ? 'Size' : 'Thickness', ['smaller', 'bigger'])]
      case 'corner': return [this.number('corner', 'Corners')]
      case 'textSize': return [this.number('textSize', 'Size', ['textSmaller', 'textBigger'])]
      case 'strength': return [this.number('strength', 'Strength', ['smaller', 'bigger'])]
    }
  }

  private number(option: NumberOption, label: string, by?: [Command, Command]): HTMLElement {
    const s = slider(label, LIMITS[option], 1, String, (v, group) => this.set({ [option]: v }, group))
    const keys = by?.map(c => this.settings.keys.label(c))
    if (keys?.every(Boolean)) s.element.title = `${label} (${keys.join(' and ')})`
    this.optionRefresh.push(style => s.show(style[option]))
    return s.element
  }

  private toggle(option: 'shadow' | 'bold' | 'italic', title: string, html: string): HTMLElement {
    const b = button(title, html, () => this.act(s => s.setStyle({ [option]: !s.shownStyle[option] })), 'choice')
    this.optionRefresh.push(s => b.setAttribute('aria-pressed', String(s[option])))
    return b
  }

  private colourButton(option: ColourOption, title: string, label: string): HTMLElement {
    const b = button(title, `<i></i>${label}${icon(ICONS.chevron)}`, anchor => this.popover.toggle(anchor, () => {
      const style = this.session()!.shownStyle
      return colourPicker({
        pickTitle: this.settings.keys.titled('Pick from the screen', 'eyedropper'),
        value: style[option], allowNone: option === 'textFill' || option === 'textBorder',
        change: (value, group) => { if (value || option === 'textFill' || option === 'textBorder') this.set({ [option]: value }, group) },
        pick: () => { this.target = option; this.popover.close(); this.act(s => s.setTool('eyedropper')) },
        // Opacity goes with whichever colour does the filling.
        ...((option === 'fill' || (option === 'colour' && style.shape === 'filled' && this.shownKind && OPTIONS[this.shownKind].includes('shape'))) && { opacity: { value: style.fillOpacity, change: (v: number, g: string) => this.set({ fillOpacity: v }, g) } }),
      })
    }), 'colour chip')
    this.optionRefresh.push(s => {
      b.style.setProperty('--swatch', s[option] ?? 'transparent')
      b.classList.toggle('none', s[option] === null)
    })
    return b
  }

  /** Top centre of the active monitor, or beside an open region with its finishing buttons added. */
  update(s: CaptureSession, scale: number): void {
    for (const r of this.refresh) r(s)
    const kind = s.styledKind
    if (kind !== this.shownKind) { this.shownKind = kind; this.buildOptions(kind) }
    for (const r of this.optionRefresh) r(s.shownStyle)
    const open = !!s.region && !s.drawingRegion
    for (const e of this.doneGroup) e.hidden = !open
    // Moving it mid-drag would slide it under the pointer, and an open panel would come away from its button.
    if (s.dragging || this.popover.open) return
    const { offsetWidth: w, offsetHeight: h } = this.root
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
    this.root.style.translate = `${Math.round(left)}px ${Math.round(top)}px`
  }
}
