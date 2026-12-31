import type { Command } from './core/keys.ts'
import { ICONS, button, element, icon } from './dom.ts'
import type { Settings } from './settings.ts'

export type CardAction = 'copy' | 'save' | 'edit' | 'pin' | 'again' | 'close' | 'settings'

/** How many of a card's keys DocShot holds. Those people type with are held for as short a time as possible. */
export type HeldKeys = 'none' | 'notTyped' | 'all'

const BUTTONS: [keyof typeof ICONS & CardAction, string, Command][] = [
  ['copy', 'Copy to the clipboard', 'cardCopy'], ['edit', 'Change the drawings', 'cardEdit'], ['pin', 'Keep on top of other windows', 'cardPin'],
  ['save', 'Save as a file', 'cardSave'], ['again', 'Choose the region again and keep your drawings', 'cardAgain'],
]

/** What shows in the corner after a capture. It leaves by itself only once the picture is safe somewhere. */
export class PreviewCard {
  readonly element: HTMLElement
  private readonly status = element('status')
  private timer: ReturnType<typeof setTimeout> | undefined
  private safe = false
  private readonly press: (action: CardAction, from: HTMLElement) => void
  private readonly settings: Settings
  private readonly held: () => boolean
  private readonly labels: (() => void)[] = []

  /** `held` keeps the card up, such as while its settings are open. */
  constructor(image: HTMLElement, settings: Settings, held: () => boolean, press: (action: CardAction, from: HTMLElement) => void) {
    this.settings = settings
    this.held = held
    image.classList.add('shot')
    this.press = press
    const labelled = (action: keyof typeof ICONS & CardAction, title: string, command: Command, className = ''): HTMLElement => {
      const b = button(title, icon(ICONS[action]), at => press(action, at), className)
      this.labels.push(() => { b.title = settings.keys.titled(title, command) })
      return b
    }
    this.status.hidden = true
    this.element = element('card', image, this.status, element('line',
      ...BUTTONS.map(([action, title, command]) => labelled(action, title, command, 'tile')), element('space'),
      button('Settings', icon(ICONS.settings), b => press('settings', b)), labelled('close', 'Close', 'cardClose')))
    this.relabel()
    this.element.setAttribute('role', 'group')
    this.element.setAttribute('aria-label', 'Screenshot')
    this.status.setAttribute('role', 'status')
    this.element.addEventListener('pointerenter', () => clearTimeout(this.timer))
    this.element.addEventListener('pointerleave', () => this.wait())
  }

  /**
   * Only news that someone couldn't guess, such as a copy that failed. `safe` says the picture has been copied, saved or
   * pinned, so the card may go.
   */
  say(text: string, safe: boolean): void {
    this.status.textContent = text
    this.status.hidden = !text
    this.safe ||= safe
    if (!this.element.matches(':hover')) this.wait()
  }

  /** Names the shortcuts in the tooltips, as they are set now. */
  relabel(): void { for (const show of this.labels) show() }

  hide(): void { clearTimeout(this.timer); this.element.hidden = true }
  show(): void { this.element.hidden = false; this.wait() }
  remove(): void { clearTimeout(this.timer); this.element.remove() }

  /** Starts the time again, for when the settings change too. */
  wait(): void {
    clearTimeout(this.timer)
    if (!this.safe || this.element.hidden || this.settings.cardStays) return
    // Time spent behind a capture doesn't count: nobody could see the card then.
    this.timer = setTimeout(() => {
      if (this.element.checkVisibility() && !this.held() && !this.element.matches(':hover')) this.press('close', this.element)
      else this.wait()
    }, this.settings.cardSeconds * 1000)
  }
}
