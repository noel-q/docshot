import { mixed, readableOn } from './core/colour.ts'
import type { Settings } from './settings.ts'

const light = matchMedia('(prefers-color-scheme: light)')
export const isDark = (s: Settings): boolean => s.theme === 'dark' || (s.theme === 'system' && !light.matches)
/** What an accent starts as when none has been chosen. */
export const usualAccent = (s: Settings): string => isDark(s) ? '#f59b42' : '#bd4509'

/** Gives this page the theme and accent that the settings ask for. */
export function applyTheme(s: Settings): void {
  const root = document.documentElement
  if (s.theme === 'system') delete root.dataset.theme
  else root.dataset.theme = s.theme
  const set = (name: string, value: string | null): void => { if (value) root.style.setProperty(name, value); else root.style.removeProperty(name) }
  const ink = s.accent && readableOn(s.accent)
  set('--ember', s.accent)
  set('--ember-hover', s.accent && mixed(s.accent, ink === '#ffffff' ? '#ffffff' : '#000000', 0.14))
  set('--on-accent', ink)
}

/** Calls back when Windows changes between light and dark. */
export const onSystemTheme = (changed: () => void): void => light.addEventListener('change', changed)
