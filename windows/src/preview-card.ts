import { ICONS, button, element, icon } from './dom.ts'

export type CardAction = 'copy' | 'save' | 'edit' | 'pin' | 'again' | 'close'

const BUTTONS: [CardAction, string, string][] = [
  ['copy', 'Copy', 'Copy to the clipboard'], ['edit', 'Edit', 'Change the drawings'], ['pin', 'Pin', 'Keep on top of other windows'],
  ['save', 'Save', 'Save as a file'], ['again', 'Recapture', 'Choose the region again and keep your drawings'],
]

/** What shows in the corner after a capture. It leaves by itself only once the picture is safe somewhere. */
export class PreviewCard {
  static readonly SECONDS = 8
  readonly element: HTMLElement
  private readonly status = element('status')
  private timer: ReturnType<typeof setTimeout> | undefined
  private safe = false
  private readonly press: (action: CardAction) => void

  constructor(image: HTMLCanvasElement, press: (action: CardAction) => void) {
    this.press = press
    const buttons = element('buttons', ...BUTTONS.map(([action, name, title]) =>
      button(title, `${icon(ICONS[action])}<span>${name}</span>`, () => press(action))))
    this.element = element('card', image, element('line', this.status, button('Close', icon(ICONS.close), () => press('close'))), buttons)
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

  private wait(): void {
    clearTimeout(this.timer)
    if (!this.safe || this.element.hidden) return
    // Time spent behind a capture doesn't count: nobody could see the card then.
    this.timer = setTimeout(() => this.element.checkVisibility() ? this.press('close') : this.wait(), PreviewCard.SECONDS * 1000)
  }
}
