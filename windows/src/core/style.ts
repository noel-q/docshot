import type { MarkKind } from './marks.ts'

export const DASHES = ['solid', 'dash', 'dot', 'dashdot'] as const
export const HEADS = ['end', 'both', 'open'] as const
export const STEP_LABELS = ['numbers', 'letters'] as const

/** Everything that can be set on a mark. Each mark carries all of it and uses what applies to its kind. */
export interface Style {
  /** Line and border colour, text colour, and the disc of a step. */
  colour: string
  width: number
  dash: (typeof DASHES)[number]
  /** Rectangles and ellipses only: false leaves just the fill. */
  border: boolean
  fill: string | null
  fillOpacity: number
  corner: number
  shadow: boolean
  heads: (typeof HEADS)[number]
  textSize: number
  bold: boolean
  italic: boolean
  textFill: string | null
  textBorder: string | null
  stepLabels: (typeof STEP_LABELS)[number]
  /** How strongly blur and pixelate hide what is under them. */
  strength: number
}

export const DEFAULT_STYLE: Style = {
  colour: '#e63333', width: 4, dash: 'solid', border: true, fill: null, fillOpacity: 1, corner: 0, shadow: false,
  heads: 'end', textSize: 26, bold: true, italic: false, textFill: null, textBorder: null, stepLabels: 'numbers', strength: 6,
}

export const LIMITS = {
  width: [1, 40], corner: [0, 60], textSize: [10, 120], strength: [2, 20], fillOpacity: [0.1, 1],
} as const satisfies Partial<Record<keyof Style, readonly [number, number]>>
export type NumberOption = keyof typeof LIMITS

export type Option =
  | 'colour' | 'width' | 'dash' | 'border' | 'fill' | 'corner' | 'shadow' | 'heads'
  | 'textSize' | 'textStyle' | 'textFill' | 'textBorder' | 'stepLabels' | 'strength'

/** The options worth showing for each kind of mark, in order. */
export const OPTIONS: Record<MarkKind, readonly Option[]> = {
  rectangle: ['colour', 'border', 'fill', 'width', 'dash', 'corner', 'shadow'],
  ellipse: ['colour', 'border', 'fill', 'width', 'dash', 'shadow'],
  arrow: ['colour', 'width', 'dash', 'heads', 'shadow'],
  line: ['colour', 'width', 'dash', 'shadow'],
  pen: ['colour', 'width', 'dash', 'shadow'],
  text: ['colour', 'textSize', 'textStyle', 'textFill', 'textBorder', 'shadow'],
  step: ['colour', 'width', 'stepLabels', 'shadow'],
  highlight: ['colour', 'width'],
  redact: [],
  blur: ['strength'],
  pixelate: ['strength'],
}

/** The size that [ and ] change for each kind. */
export const sizeOption = (kind: MarkKind): NumberOption | null =>
  kind === 'text' ? 'textSize' : kind === 'blur' || kind === 'pixelate' ? 'strength' : kind === 'redact' ? null : 'width'

export const clampOption = (option: NumberOption, value: number): number =>
  Math.max(LIMITS[option][0], Math.min(value, LIMITS[option][1]))

/** Applies a change, keeping a shape visible: with no border there has to be a fill, and the other way round. */
export function withStyle(style: Style, change: Partial<Style>): Style {
  const next = { ...style, ...change }
  if (!next.border && !next.fill) {
    if (change.border === false) next.fill = next.colour
    else next.border = true
  }
  return next
}

/** Reads a saved style, using the default for anything missing or damaged. */
export function readStyle(saved: unknown): Style {
  const from = (typeof saved === 'object' && saved !== null ? saved : {}) as Record<string, unknown>
  const colour = (v: unknown): v is string => typeof v === 'string' && /^#[0-9a-f]{6}$/.test(v)
  const out: Record<string, unknown> = { ...DEFAULT_STYLE }
  const choices: Record<string, readonly string[]> = { dash: DASHES, heads: HEADS, stepLabels: STEP_LABELS }
  for (const [key, fallback] of Object.entries(DEFAULT_STYLE)) {
    const v = from[key]
    const good = key in choices ? choices[key]!.includes(v as string)
      : key === 'colour' ? colour(v)
      : key === 'fill' || key === 'textFill' || key === 'textBorder' ? v === null || colour(v)
      : typeof v === typeof fallback && (typeof v !== 'number' || Number.isFinite(v))
    if (good) out[key] = key in LIMITS ? clampOption(key as NumberOption, v as number) : v
  }
  return withStyle(out as unknown as Style, {})
}
