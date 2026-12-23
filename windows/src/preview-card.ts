import { ICONS, button, element, icon } from './dom.ts'
import type { Settings } from './settings.ts'

export type CardAction = 'copy' | 'save' | 'edit' | 'pin' | 'again' | 'close' | 'settings'

/** With Ctrl, the same keys as on the capture screen. */
export const CARD_KEYS: Record<string, CardAction> = { c: 'copy', e: 'edit', p: 'pin', s: 'save', r: 'again' }

const BUTTONS: [CardAction, string, string, string][] = [
  ['copy', 'Copy', 'Copy to the clipboard', 'Ctrl+C'], ['edit', 'Edit', 'Change the drawings', 'Ctrl+E'],
  ['pin', 'Pin', 'Keep on top of other windows', 'Ctrl+P'],
  ['save', 'Save', 'Save as a file', 'Ctrl+S'], ['again', 'Recapture', 'Choose the region again and keep your drawings', 'Ctrl+R'],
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

  /** `held` keeps the card up, such as while its settings are open. */
  constructor(image: HTMLElement, settings: Settings, held: () => boolean, press: (action: CardAction, from: HTMLElement) => void) {
    this.settings = settings
    this.held = held
    image.classList.add('shot')
    this.press = press
    const buttons = element('buttons', ...BUTTONS.map(([action, name, title, key]) =>
      button(`${title} (${key})`, `${icon(ICONS[action as keyof typeof ICONS])}<span>${name}</span><kbd>${key}</kbd>`, b => press(action, b))))
    this.element = element('card', image, element('line', this.status,
      button('Settings', icon(ICONS.settings), b => press('settings', b)), button('Close (Esc)', icon(ICONS.close), b => press('close', b))), buttons)
    this.element.setAttribute('role', 'group')
    this.element.setAttribute('aria-label', 'Screenshot')
    this.status.setAttribute('role', 'status')
    this.element.addEventListener('pointerenter', () => clearTimeout(this.timer))
    this.element.addEventListener('pointerleave', () => this.wait())
  }

  /** `safe` says the picture has been copied, saved or pinned, so the card may go. */
  say(text: string, safe: boolean): void {
    this.status.textContent = text
    this.safe ||= safe
    if (!this.element.matches(':hover')) this.wait()
  }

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
