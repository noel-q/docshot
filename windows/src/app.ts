import { type Capture, CaptureScreen } from './capture-screen.ts'
import { contains } from './core/geometry.ts'
import type { Mark } from './core/marks.ts'
import type { Host, Mode } from './host.ts'
import type { CardAction } from './preview-card.ts'
import { flatten } from './render.ts'
import { saveSettings, sharedSettings } from './settings.ts'

/** Ties a capture to what happens after it. */
export class App {
  private readonly host: Host
  private readonly settings = sharedSettings(() => { this.host.useKeys(this.settings.keys); this.screen.relabel() })
  private readonly screen: CaptureScreen
  /** The last drawings, from a finished or cancelled capture, for bringing back onto a new one. */
  private lastMarks: readonly Mark[] = []
  /** The card whose capture is open again. It comes back if that is cancelled. */
  private reopened: string | null = null
  private starting = false
  /** The capture behind each card still up. */
  private readonly captures = new Map<string, Capture>()
  private nextCard = 1

  constructor(host: Host) {
    this.host = host
    this.screen = new CaptureScreen(this.settings, (capture, marks) => void this.ended(capture, marks))
    void this.startKeys()
    host.onShortcut(mode => void this.take(mode))
    host.cards.onAction((id, action) => void this.after(action, id))
  }

  private async startKeys(): Promise<void> {
    if (await this.host.leftPrintScreen?.()) {
      for (const c of ['takeRegion', 'takeAndDraw', 'takeMonitor'] as const) this.settings.keys = this.settings.keys.with(c, null)
      saveSettings(this.settings)
    }
    this.host.useKeys(this.settings.keys)
  }

  private async take(mode: Mode): Promise<void> {
    if (this.screen.active || this.starting) return
    this.starting = true
    try {
      const frame = await this.host.capture()
      if (mode === 'monitor') {
        const region = frame.monitors.find(m => contains(m, frame.pointer)) ?? { x: 0, y: 0, width: frame.picture.width, height: frame.picture.height }
        await this.finished({ action: 'copy', frame, region, image: flatten(frame.picture, [], region), snapshot: { marks: [], undo: [], redo: [], region } })
        return
      }
      this.screen.open(frame, { previous: this.lastMarks, keepRegion: mode === 'edit' })
      await this.host.reveal()
    } finally { this.starting = false }
  }

  private async ended(capture: Capture | null, marks: readonly Mark[]): Promise<void> {
    if (marks.length) this.lastMarks = marks
    const old = this.reopened
    this.reopened = null
    await this.host.conceal()
    if (capture) {
      if (old) this.discard(old)
      await this.finished(capture)
    } else if (old) this.host.cards.show(old)
  }

  private async finished(capture: Capture): Promise<void> {
    const id = `card-${this.nextCard++}`
    this.captures.set(id, capture)
    const added = this.host.cards.add(id, capture.image)
    const copies = capture.action === 'copy' || (this.settings.copyAutomatically && capture.action === 'finish')
    const action = copies ? 'copy' : capture.action === 'save' || capture.action === 'pin' ? capture.action : null
    // The card can wait for its picture; the clipboard shouldn't.
    const done = action && this.after(action, id, added)
    await added
    if (!done) this.host.cards.say(id, 'Not copied', false)
    await done
  }

  private discard(id: string): void {
    this.host.cards.remove(id)
    this.captures.delete(id)
  }

  /** `ready` is the card appearing, for news that has to wait for it. */
  private async after(action: CardAction, id: string, ready: Promise<void> = Promise.resolve()): Promise<void> {
    const capture = this.captures.get(id)
    if (!capture) return
    const say = async (text: string, safe: boolean): Promise<void> => { await ready; this.host.cards.say(id, text, safe) }
    switch (action) {
      case 'close': this.discard(id); return
      case 'edit': case 'again':
        if (this.screen.active || this.starting) return
        this.host.cards.hide(id)
        this.reopened = id
        this.screen.open(capture.frame, { resume: { from: capture.snapshot, mode: action === 'edit' ? 'edit' : 'reselect' } })
        await this.host.reveal()
        return
    }
    try {
      if (action === 'copy') {
        void say('Copying…', false)
        await this.host.copy(capture.image)
        await say('Copied to the clipboard', true)
      } else if (action === 'pin') {
        await this.host.pin(capture.image, capture.region)
        await say('Pinned', true)
      } else if (action === 'save') {
        void say('Saving…', false)
        const saved = await this.host.save(capture.image, fileName(new Date()))
        await say(saved ? 'Saved' : 'Not saved', saved)
      }
    } catch (e) {
      console.error(e)
      await say(action === 'copy' ? 'Couldn’t copy. Try the Copy button' : action === 'pin' ? 'Couldn’t pin. Try again' : 'Couldn’t save. Try again', false)
    }
  }
}

function fileName(d: Date): string {
  const two = (n: number): string => String(n).padStart(2, '0')
  return `DocShot ${d.getFullYear()}-${two(d.getMonth() + 1)}-${two(d.getDate())} ${two(d.getHours())}.${two(d.getMinutes())}.${two(d.getSeconds())}.png`
}
