export const $ = <T extends HTMLElement>(id: string): T => document.getElementById(id) as T

export const icon = (paths: string): string => `<svg viewBox="0 0 20 20" aria-hidden="true">${paths}</svg>`

export const ICONS = {
  copy: '<rect x="7" y="7" width="10" height="10" rx="2"/><path d="M13 7V5a2 2 0 00-2-2H5a2 2 0 00-2 2v6a2 2 0 002 2h2"/>',
  save: '<path d="M10 3v9M6 9l4 4 4-4M3 16h14"/>',
  edit: '<path d="M4 16l1-4 8.5-8.5 3 3L8 15z"/>',
  pin: '<path d="M7 3h6l-1 5 3 3H5l3-3zM10 11v6"/>',
  again: '<path d="M3 7V3h4M13 3h4v4M17 13v4h-4M7 17H3v-4"/><path d="M7.5 10h5M10 7.5v5"/>',
  close: '<path d="M5 5l10 10M15 5L5 15"/>',
  undo: '<path d="M7 4L3 8l4 4M3 8h9a5 5 0 010 10H9"/>',
  redo: '<path d="M13 4l4 4-4 4M17 8H8a5 5 0 000 10h3"/>',
  back: '<path d="M4 10a6 6 0 116 6M4 10l-2-2.5M4 10l2.5-2M10 7v3.5l2 1.5"/>',
  settings: '<path d="M3 6h8M15 6h2M3 14h2M9 14h8"/><circle cx="13" cy="6" r="2"/><circle cx="7" cy="14" r="2"/>',
  chevron: '<path d="M5 8l5 5 5-5"/>',
  dropper: '<path d="M11 6l3 3M12.5 4.5a2 2 0 013 3L13 10l-3-3zM10.5 7.5L4 14v2h2l6.5-6.5"/>',
}

/** A button that never takes the keyboard, so tool keys still work after a click. */
export function button(title: string, html: string, press: (b: HTMLButtonElement) => void, className = ''): HTMLButtonElement {
  const b = document.createElement('button')
  b.type = 'button'; b.title = title; b.innerHTML = html; b.className = className; b.tabIndex = -1
  b.setAttribute('aria-label', title)
  b.addEventListener('mousedown', e => e.preventDefault())
  b.addEventListener('click', () => press(b))
  return b
}

export function element(className: string, ...children: (Node | string)[]): HTMLDivElement {
  const e = document.createElement('div')
  e.className = className
  e.append(...children)
  return e
}

let gestures = 0
/** A labelled slider. Every value from one drag comes with the same group, so it can undo as one change. */
export function slider(label: string, [min, max]: readonly [number, number], step: number, format: (v: number) => string,
  change: (value: number, group: string) => void): { element: HTMLElement; show(value: number): void } {
  const root = document.createElement('label'), input = document.createElement('input'), out = document.createElement('output')
  root.className = 'slider'; root.append(element('name', label), input, out)
  Object.assign(input, { type: 'range', min: String(min), max: String(max), step: String(step), tabIndex: -1 })
  let group = ''
  input.addEventListener('pointerdown', () => { group = `slider-${++gestures}` })
  input.addEventListener('input', () => { out.value = format(input.valueAsNumber); change(input.valueAsNumber, group ||= `slider-${++gestures}`) })
  input.addEventListener('change', () => { group = ''; input.blur() })
  return { element: root, show(value) { if (input.valueAsNumber !== value) input.value = String(value); out.value = format(value) } }
}

/** A panel by its button, on whichever side has room. A press anywhere else closes it. */
export class Popover {
  private panel: HTMLElement | null = null
  private anchor: HTMLElement | null = null

  constructor() {
    addEventListener('pointerdown', e => {
      const t = e.target as Node
      if (this.panel && !this.panel.contains(t) && !this.anchor?.contains(t)) this.close()
    }, true)
  }

  get open(): boolean { return this.panel !== null }

  toggle(anchor: HTMLElement, content: () => HTMLElement): void {
    const same = this.anchor === anchor
    this.close()
    if (same) return
    this.anchor = anchor
    this.panel = element('popover', content())
    document.body.append(this.panel)
    const a = anchor.getBoundingClientRect(), p = this.panel.getBoundingClientRect()
    const left = Math.max(8, Math.min(a.left + a.width / 2 - p.width / 2, innerWidth - p.width - 8))
    const top = a.bottom + 10 + p.height <= innerHeight ? a.bottom + 10 : Math.max(8, a.top - 10 - p.height)
    this.panel.style.translate = `${Math.round(left)}px ${Math.round(top)}px`
  }

  close(): void { this.panel?.remove(); this.panel = this.anchor = null }
}
