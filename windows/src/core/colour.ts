export interface Hsv { h: number; s: number; v: number }

/** `#rrggbb` from what someone typed, with or without the #, short or long. Null when it isn't a colour. */
export function parseHex(text: string): string | null {
  const t = text.trim().replace(/^#/, '').toLowerCase()
  if (/^[0-9a-f]{3}$/.test(t)) return '#' + [...t].map(c => c + c).join('')
  return /^[0-9a-f]{6}$/.test(t) ? '#' + t : null
}

export const rgbToHex = (r: number, g: number, b: number): string =>
  '#' + [r, g, b].map(v => Math.round(v).toString(16).padStart(2, '0')).join('')

export const hexToRgb = (hex: string): [number, number, number] =>
  [1, 3, 5].map(i => parseInt(hex.slice(i, i + 2), 16)) as [number, number, number]

/** Hue in degrees, saturation and value from 0 to 1. */
export function hexToHsv(hex: string): Hsv {
  const [r, g, b] = hexToRgb(hex).map(v => v / 255) as [number, number, number]
  const v = Math.max(r, g, b), d = v - Math.min(r, g, b)
  const h = d === 0 ? 0 : v === r ? ((g - b) / d + 6) % 6 : v === g ? (b - r) / d + 2 : (r - g) / d + 4
  return { h: h * 60, s: v === 0 ? 0 : d / v, v }
}

export function hsvToHex({ h, s, v }: Hsv): string {
  const part = (n: number): number => {
    const k = (n + h / 60) % 6
    return 255 * (v - v * s * Math.max(0, Math.min(k, 4 - k, 1)))
  }
  return rgbToHex(part(5), part(3), part(1))
}

/** A colour moved part of the way to another, from 0 to 1. */
export function mixed(hex: string, other: string, part: number): string {
  const a = hexToRgb(hex), b = hexToRgb(other)
  return rgbToHex(...a.map((v, i) => v + (b[i]! - v) * part) as [number, number, number])
}

/** Black or white, whichever reads better on the colour. */
export function readableOn(hex: string): string {
  const [r, g, b] = hexToRgb(hex)
  return (r * 0.299 + g * 0.587 + b * 0.114) / 255 > 0.6 ? '#000000' : '#ffffff'
}
