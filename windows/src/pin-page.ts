import { invoke } from '@tauri-apps/api/core'
import { getCurrentWindow } from '@tauri-apps/api/window'
import { ICONS, button, icon } from './dom.ts'

/** One pinned picture in its own window. Drag to move, scroll to resize, Ctrl+scroll to fade, double-click to close. */
const image = new Image()
image.src = `http://docshot.localhost/${getCurrentWindow().label}`
image.alt = 'Pinned screenshot'; image.draggable = false
document.body.classList.add('pin')
document.body.append(image, button('Unpin', icon(ICONS.close), () => void invoke('pin_close')))

let opacity = 1, pressed: { x: number; y: number } | null = null
image.addEventListener('pointerdown', e => { if (e.button === 0) pressed = { x: e.clientX, y: e.clientY } })
image.addEventListener('pointermove', e => {
  // Windows takes the drag over from here, so a double-click has to get through first.
  if (pressed && Math.hypot(e.clientX - pressed.x, e.clientY - pressed.y) > 3) { pressed = null; void invoke('pin_drag') }
})
addEventListener('pointerup', () => { pressed = null })
image.addEventListener('dblclick', () => void invoke('pin_close'))
addEventListener('wheel', e => {
  e.preventDefault()
  const up = e.deltaY < 0
  if (e.ctrlKey) { opacity = Math.max(0.2, Math.min(opacity + (up ? 0.1 : -0.1), 1)); image.style.opacity = String(opacity) }
  else void invoke('pin_zoom', { factor: up ? 1.1 : 1 / 1.1 })
}, { passive: false })
addEventListener('contextmenu', e => e.preventDefault())
