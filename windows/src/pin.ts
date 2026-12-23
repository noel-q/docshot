import type { Point } from './core/geometry.ts'
import { ICONS, button, element, icon } from './dom.ts'

/** A picture that stays on top. Drag to move, scroll to resize, Ctrl+scroll to fade, double-click to close. */
export function pinImage(image: HTMLCanvasElement, at: Point, scale: number): HTMLElement {
  const root = element('pin', image)
  let { x, y } = at, zoom = 1, opacity = 1
  const place = (): void => {
    root.style.translate = `${Math.round(x)}px ${Math.round(y)}px`
    image.style.width = `${image.width / scale * zoom}px`
    image.style.opacity = String(opacity)
  }
  root.append(button('Unpin', icon(ICONS.close), () => root.remove()))
  root.title = 'Drag to move, scroll to resize, Ctrl+scroll to fade, double-click to close'
  let grab: Point | null = null
  image.addEventListener('pointerdown', e => { if (e.button === 0) { grab = { x: e.clientX - x, y: e.clientY - y }; image.setPointerCapture(e.pointerId) } })
  image.addEventListener('pointermove', e => { if (grab) { x = e.clientX - grab.x; y = e.clientY - grab.y; place() } })
  image.addEventListener('pointerup', () => { grab = null })
  image.addEventListener('dblclick', () => root.remove())
  root.addEventListener('wheel', e => {
    e.preventDefault()
    const up = e.deltaY < 0
    if (e.ctrlKey) opacity = Math.max(0.2, Math.min(opacity + (up ? 0.1 : -0.1), 1))
    else {
      // Grows round the pointer, so what is being looked at stays put.
      const next = Math.max(0.2, Math.min(zoom * (up ? 1.1 : 1 / 1.1), 5))
      x = e.clientX - (e.clientX - x) * next / zoom; y = e.clientY - (e.clientY - y) * next / zoom
      zoom = next
    }
    place()
  }, { passive: false })
  place()
  return root
}
