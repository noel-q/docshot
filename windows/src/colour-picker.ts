import { type Hsv, hexToHsv, hsvToHex, parseHex } from './core/colour.ts'
import { ICONS, button, element, icon, slider } from './dom.ts'

export const COLOURS = [
  ['Red', '#e63333'], ['Orange', '#f2801a'], ['Yellow', '#f2cc1a'], ['Green', '#33cc4d'], ['Blue', '#3380e6'], ['White', '#ffffff'], ['Black', '#000000'],
] as const

interface Options {
  value: string | null
  allowNone: boolean
  pickTitle?: string
  opacity?: { value: number; change(value: number, group: string): void }
  change(value: string | null, group: string | null): void
  /** Hands over to the eyedropper, where there is one. */
  pick?(): void
}

let gestures = 0

/** Any colour: shade square, hue, hex code, the usual colours, or one from the screen. */
export function colourPicker(o: Options): HTMLElement {
  let hsv: Hsv = hexToHsv(o.value ?? '#e63333'), group = ''
  const dot = document.createElement('i'), shades = element('shades', dot)
  const hue = document.createElement('input'), hex = document.createElement('input')
  Object.assign(hue, { type: 'range', min: '0', max: '359', className: 'hue', tabIndex: -1 })
  Object.assign(hex, { type: 'text', className: 'hex', maxLength: 7, spellcheck: false })
  hue.setAttribute('aria-label', 'Hue'); hex.setAttribute('aria-label', 'Hex code')

  const show = (): void => {
    shades.style.setProperty('--hue', String(hsv.h))
    dot.style.left = `${hsv.s * 100}%`; dot.style.top = `${(1 - hsv.v) * 100}%`
    hue.value = String(Math.round(hsv.h))
    if (document.activeElement !== hex) hex.value = hsvToHex(hsv).toUpperCase()
  }
  const send = (): void => { show(); o.change(hsvToHex(hsv), group) }
  const shade = (e: PointerEvent): void => {
    const r = shades.getBoundingClientRect(), part = (v: number): number => Math.max(0, Math.min(v, 1))
    hsv = { h: hsv.h, s: part((e.clientX - r.left) / r.width), v: 1 - part((e.clientY - r.top) / r.height) }
    send()
  }
  shades.addEventListener('pointerdown', e => { group = `colour-${++gestures}`; shades.setPointerCapture(e.pointerId); shade(e); e.preventDefault() })
  shades.addEventListener('pointermove', e => { if (shades.hasPointerCapture(e.pointerId)) shade(e) })
  hue.addEventListener('pointerdown', () => { group = `colour-${++gestures}` })
  hue.addEventListener('input', () => { hsv = { ...hsv, h: hue.valueAsNumber }; send() })
  hue.addEventListener('change', () => hue.blur())
  const typed = (): void => { const c = parseHex(hex.value); if (c && c !== hsvToHex(hsv)) { hsv = hexToHsv(c); o.change(c, null) } }
  hex.addEventListener('input', () => { if (hex.value.replace('#', '').length === 6) { typed(); show() } })
  hex.addEventListener('keydown', e => { if (e.key === 'Enter') { typed(); hex.blur() } })
  hex.addEventListener('blur', show)

  const swatches = element('swatches')
  if (o.allowNone) swatches.append(button('None', '<i></i>', () => o.change(null, null), 'colour none'))
  for (const [name, value] of COLOURS) {
    const b = button(name, '<i></i>', () => { hsv = hexToHsv(value); show(); o.change(value, null) }, 'colour')
    b.style.setProperty('--swatch', value)
    swatches.append(b)
  }
  const root = element('picker', shades, hue, element('row', hex, ...(o.pick ? [button(o.pickTitle ?? 'Pick from the screen', icon(ICONS.dropper), o.pick, 'tool')] : [])), swatches)
  if (o.opacity) {
    const s = slider('Opacity', [10, 100], 5, v => `${v}%`, (v, g) => o.opacity!.change(v / 100, g))
    s.show(Math.round(o.opacity.value * 100))
    root.append(s.element)
  }
  show()
  return root
}
