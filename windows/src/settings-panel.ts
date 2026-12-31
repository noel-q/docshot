import { button, element, slider } from './dom.ts'
import { CARD_SECONDS, type Settings } from './settings.ts'

type Flag = 'copyAutomatically' | 'keepRegion' | 'cardTakesKeyboard' | 'cardStays'

/**
 * The settings, for the panel that opens from the toolbar and from a card. `changed` saves and applies them.
 * With `openAll` there is a way to the window with every setting.
 */
export function settingsPanel(settings: Settings, changed: () => void, openAll?: () => void): HTMLElement {
  const check = (label: string, key: Flag): HTMLElement => {
    const row = document.createElement('label'), box = document.createElement('input')
    row.className = 'check'; box.type = 'checkbox'; box.checked = settings[key]; row.append(box, label)
    box.addEventListener('change', () => { settings[key] = box.checked; show(); changed(); box.blur() })
    return row
  }
  const seconds = slider('Card stays for', CARD_SECONDS, 1, v => `${v} s`, v => { settings.cardSeconds = v; changed() })
  const show = (): void => { seconds.element.hidden = settings.cardStays }
  seconds.show(settings.cardSeconds)
  show()
  const panel = element('checks',
    check('Copy to the clipboard automatically', 'copyAutomatically'),
    check('Keep the region open after selecting it', 'keepRegion'),
    check('Give the card the keyboard after a screenshot', 'cardTakesKeyboard'),
    check('Keep the card until I close it', 'cardStays'),
    seconds.element)
  if (openAll) panel.append(button('Every setting, with shortcuts', 'All settings and shortcuts…', openAll, 'choice more'))
  return panel
}
