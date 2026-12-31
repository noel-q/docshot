import type { Rect } from './core/geometry.ts'
import { CardStack, canvasOf } from './card-stack.ts'
import { $ } from './dom.ts'
import type { Frame, Host } from './host.ts'
import { pinImage } from './pin.ts'
import type { CardAction } from './preview-card.ts'

/** Runs DocShot in a plain browser against a made-up desktop: `npm run dev`. */
export function demoHost(): Host {
  const desktop = document.createElement('div')
  desktop.id = 'demo-desktop'
  desktop.innerHTML = '<button type="button">Take a screenshot (F8)</button>'
  document.body.prepend(desktop)
  const show = (): void => {
    desktop.querySelector('canvas')?.remove()
    const { picture } = fakeFrame(), canvas = document.createElement('canvas')
    canvas.width = picture.width; canvas.height = picture.height
    canvas.style.width = `${innerWidth}px`
    canvas.getContext('2d')!.drawImage(picture, 0, 0)
    desktop.prepend(canvas)
  }
  show()
  addEventListener('resize', show)
  let act: (id: string, action: CardAction) => void = () => {}
  const stack = new CardStack((id, action) => act(id, action))
  return {
    cards: {
      add: async (id, image) => stack.add(id, canvasOf(image)),
      say: (id, text, safe) => stack.say(id, text, safe),
      hide: id => stack.hide(id),
      show: id => stack.show(id),
      remove: id => stack.remove(id),
      // The page has the keyboard as it is.
      focus: () => {},
      onAction: next => { act = next },
    },
    onShortcut(press) {
      desktop.querySelector('button')!.addEventListener('click', () => press('region'))
      addEventListener('keydown', e => {
        if (e.key === 'F8') { e.preventDefault(); press(e.shiftKey ? 'edit' : e.ctrlKey ? 'monitor' : 'region') } else stack.keydown(e)
      })
    },
    // A page only hears its own keys.
    useKeys: () => {},
    // The page itself shows and hides the capture screen.
    reveal: async () => {},
    conceal: async () => {},
    giveBackKeyboard: async () => {},
    capture: async () => fakeFrame(),
    copy: async image => navigator.clipboard.write([new ClipboardItem({ 'image/png': await image.convertToBlob() })]),
    async pin(image, at) {
      $('pins').append(pinImage(canvasOf(image), { x: at.x / devicePixelRatio, y: at.y / devicePixelRatio }, devicePixelRatio))
    },
    async save(image, name) {
      const link = document.createElement('a')
      link.href = URL.createObjectURL(await image.convertToBlob()); link.download = name; link.click()
      setTimeout(() => URL.revokeObjectURL(link.href), 10_000)
      return true
    },
  }
}

function fakeFrame(): Frame & { picture: OffscreenCanvas } {
  const width = Math.round(innerWidth * devicePixelRatio), height = Math.round(innerHeight * devicePixelRatio)
  const picture = new OffscreenCanvas(width, height), g = picture.getContext('2d')!
  const sky = g.createLinearGradient(0, 0, width, height)
  sky.addColorStop(0, '#24405e'); sky.addColorStop(1, '#8a5a7a')
  g.fillStyle = sky; g.fillRect(0, 0, width, height)
  const front: Rect = { x: Math.round(width * 0.36), y: Math.round(height * 0.2), width: Math.round(width * 0.5), height: Math.round(height * 0.6) }
  const back: Rect = { x: Math.round(width * 0.08), y: Math.round(height * 0.12), width: Math.round(width * 0.45), height: Math.round(height * 0.55) }
  for (const [r, title] of [[back, 'Notes'], [front, 'Release checklist']] as const) {
    g.fillStyle = '#fff'; g.fillRect(r.x, r.y, r.width, r.height)
    g.fillStyle = '#e4e4e4'; g.fillRect(r.x, r.y, r.width, 32)
    g.fillStyle = '#222'; g.font = '14px "Segoe UI"'; g.fillText(title, r.x + 12, r.y + 21)
    for (let i = 0; i < 12; i++) g.fillText(`Line ${i + 1}: sample text for trying the tools`, r.x + 20, r.y + 64 + i * 26)
  }
  return { picture, monitors: [{ x: 0, y: 0, width, height }], windows: [front, back], pointer: { x: width / 2, y: height / 2 } }
}
