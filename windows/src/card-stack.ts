import type { Command } from './core/keys.ts'
import { $, Popover } from './dom.ts'
import { type CardAction, type HeldKeys, PreviewCard } from './preview-card.ts'
import { chordFrom } from './key-names.ts'
import { settingsPanel } from './settings-panel.ts'
import { saveSettings, sharedSettings } from './settings.ts'

/** The cards on this page. The demo shows them over its desktop; the app gives them a window. */
export class CardStack {
  private readonly cards = new Map<string, PreviewCard>()
  private readonly popover = new Popover()
  private readonly settings = sharedSettings(() => { this.restart(); this.relabel() })
  private held: HeldKeys = 'none'
  /** Opens the window with every setting, where there is one. */
  openAll: (() => void) | undefined
  private readonly act: (id: string, action: CardAction) => void
  private readonly changed: () => void

  constructor(act: (id: string, action: CardAction) => void, changed: () => void = () => {}) {
    this.act = act
    this.changed = changed
  }

  add(id: string, image: HTMLElement): void {
    const card = new PreviewCard(image, this.settings, () => this.popover.open, (action, from) => this.press(id, action, from))
    this.cards.set(id, card)
    card.relabel(this.held)
    $('cards').append(card.element)
    this.changed()
  }

  say(id: string, text: string, safe: boolean): void { this.cards.get(id)?.say(text, safe) }
  hide(id: string): void { this.popover.close(); this.cards.get(id)?.hide(); this.changed() }
  show(id: string): void { this.cards.get(id)?.show(); this.changed() }
  remove(id: string): void {
    this.popover.close()
    this.cards.get(id)?.remove()
    this.cards.delete(id)
    this.changed()
  }

  /** Acts on the card under the pointer, or on the newest. False when there is nothing to do. */
  key(action: CardAction): boolean {
    if (action === 'close' && this.popover.open) { this.popover.close(); return true }
    const all = [...this.cards].filter(([, c]) => c.element.checkVisibility())
    const target = all.find(([, c]) => c.element.matches(':hover')) ?? all.at(-1)
    if (target) this.press(target[0], action, target[1].element)
    return !!target
  }

  /** The same, from a key pressed on this page. */
  keydown(e: KeyboardEvent): void {
    // The key that finished a capture arrives here too, already handled.
    if (e.defaultPrevented || e.repeat || e.target instanceof HTMLInputElement) return
    const command = this.settings.keys.find('card', chordFrom(e))
    if (command && this.key(cardAction(command))) e.preventDefault()
  }

  private press(id: string, action: CardAction, from: HTMLElement): void {
    if (action !== 'settings') { this.act(id, action); return }
    this.popover.toggle(from, () => settingsPanel(this.settings, () => { saveSettings(this.settings); this.restart() },
      this.openAll && (() => { this.popover.close(); this.openAll?.() })))
  }

  relabel(held = this.held): void {
    this.held = held
    for (const c of this.cards.values()) c.relabel(held)
  }

  /** Gives every card its full time again. */
  restart(): void { for (const c of this.cards.values()) c.wait() }
}

/** `cardCopy` is `copy`, and so on. */
export const cardAction = (command: Command): CardAction => command.slice(4).toLowerCase() as CardAction

export function canvasOf(image: OffscreenCanvas): HTMLCanvasElement {
  const c = document.createElement('canvas')
  c.width = image.width; c.height = image.height
  c.getContext('2d')!.drawImage(image, 0, 0)
  return c
}
