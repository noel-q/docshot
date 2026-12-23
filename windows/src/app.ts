import { type Capture, CaptureScreen } from './capture-screen.ts'
import type { Mark } from './core/marks.ts'
import { $ } from './dom.ts'
import type { Host } from './host.ts'
import { pinImage } from './pin.ts'
import { type CardAction, PreviewCard } from './preview-card.ts'
import { loadSettings } from './settings.ts'

/** Ties a capture to what happens after it. */
export class App {
  private readonly host: Host
  private readonly settings = loadSettings()
  private readonly screen: CaptureScreen
  /** The last drawings, from a finished or cancelled capture, for bringing back onto a new one. */
  private lastMarks: readonly Mark[] = []
  /** The card whose capture is open again. It comes back if that is cancelled. */
  private reopened: PreviewCard | null = null
  private starting = false

  constructor(host: Host) {
    this.host = host
    this.screen = new CaptureScreen(this.settings, (capture, marks) => this.ended(capture, marks))
    host.onShortcut(() => void this.take())
  }

  private async take(): Promise<void> {
    if (this.screen.active || this.starting) return
    this.starting = true
    try { this.screen.open(await this.host.capture(), { previous: this.lastMarks }) } finally { this.starting = false }
  }

  private ended(capture: Capture | null, marks: readonly Mark[]): void {
    if (marks.length) this.lastMarks = marks
    const old = this.reopened
    this.reopened = null
    if (!capture) { old?.show(); return }
    old?.remove()
    const card = new PreviewCard(copyOf(capture.image), action => this.after(action, capture, card))
    $('cards').append(card.element)
    card.say('Not copied', false)
    if (capture.action === 'save' || capture.action === 'pin') void this.after(capture.action, capture, card)
    if (capture.action === 'copy' || (this.settings.copyAutomatically && capture.action === 'finish')) void this.after('copy', capture, card)
  }

  private async after(action: CardAction, capture: Capture, card: PreviewCard): Promise<void> {
    switch (action) {
      case 'close': card.remove(); return
      case 'edit': case 'again':
        if (this.screen.active) return
        card.hide()
        this.reopened = card
        this.screen.open(capture.frame, { resume: { from: capture.snapshot, mode: action === 'edit' ? 'edit' : 'reselect' } })
        return
      case 'pin':
        $('pins').append(pinImage(copyOf(capture.image), { x: capture.region.x / devicePixelRatio, y: capture.region.y / devicePixelRatio }, devicePixelRatio))
        card.say('Pinned', true)
        return
    }
    try {
      const png = await capture.image.convertToBlob({ type: 'image/png' })
      if (action === 'copy') { await this.host.copy(png); card.say('Copied to the clipboard', true) }
      else if (await this.host.save(png, fileName(new Date()))) card.say('Saved', true)
    } catch {
      card.say(action === 'copy' ? 'Couldn’t copy. Try the Copy button' : 'Couldn’t save. Try again', false)
    }
  }
}

function copyOf(image: OffscreenCanvas): HTMLCanvasElement {
  const c = document.createElement('canvas')
  c.width = image.width; c.height = image.height
  c.getContext('2d')!.drawImage(image, 0, 0)
  return c
}

function fileName(d: Date): string {
  const two = (n: number): string => String(n).padStart(2, '0')
  return `DocShot ${d.getFullYear()}-${two(d.getMonth() + 1)}-${two(d.getDate())} ${two(d.getHours())}.${two(d.getMinutes())}.${two(d.getSeconds())}.png`
}
