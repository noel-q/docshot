import type { Rect } from './core/geometry.ts'
import type { Frame, Host } from './host.ts'

/** Runs the capture screen in a plain browser against a made-up desktop: `npm run dev`. Add `?keep` to keep regions open. */
export function demoHost(): Host {
  let start: (frame: Frame) => void = () => {}
  const again = (): void => start(fakeFrame())
  return {
    onCapture(begin) { start = begin; again() },
    async finish(action, picture) {
      const url = URL.createObjectURL(await picture.convertToBlob())
      const card = document.createElement('div')
      card.id = 'demo-result'
      card.style.cssText = 'position:fixed;right:16px;bottom:16px;padding:12px;background:var(--surface);color:var(--ink);border-radius:14px;z-index:9'
      card.innerHTML = `<p>${action}: ${picture.width} × ${picture.height}</p><img src="${url}" style="max-width:320px;max-height:220px;display:block">`
      document.querySelector('#demo-result')?.remove()
      document.body.append(card)
      again()
    },
    cancel() { document.querySelector('#demo-result')?.remove(); again() },
  }
}

function fakeFrame(): Frame {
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
  return {
    picture, monitors: [{ x: 0, y: 0, width, height }], windows: [front, back],
    pointer: { x: width / 2, y: height / 2 }, keepRegion: new URLSearchParams(location.search).has('keep'),
  }
}
