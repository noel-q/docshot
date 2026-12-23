import assert from 'node:assert/strict'
import { describe, test } from 'node:test'
import type { Point } from '../src/core/geometry.ts'
import { stepNumber } from '../src/core/marks.ts'
import { CaptureSession, type Mods, type Setup } from '../src/core/session.ts'

const desktop = { x: 0, y: 0, width: 3840, height: 1080 }
const left = { x: 0, y: 0, width: 1920, height: 1080 }, right = { ...left, x: 1920 }
const front = { x: 100, y: 100, width: 800, height: 600 }, back = { x: 50, y: 50, width: 1000, height: 900 }
const at = (x: number, y: number): Point => ({ x, y })

const start = (over: Partial<Setup> = {}): CaptureSession =>
  new CaptureSession({ desktop, monitors: [left, right], windows: [front, back], keepRegion: false, pointer: at(3000, 500), ...over })

function drag(s: CaptureSession, a: Point, b: Point, mods: Mods = {}): void {
  s.press(a); s.move(b, mods); s.release(b, mods)
}

/** Read through a call, so an earlier `outcome is null` check doesn't narrow the type. */
const ended = (s: CaptureSession): string | undefined => s.outcome?.kind

describe('region', () => {
  test('letting go finishes the capture', () => {
    const s = start()
    drag(s, at(300, 200), at(100, 50))
    assert.deepEqual(s.outcome, { kind: 'done', action: 'finish', region: { x: 100, y: 50, width: 200, height: 150 } })
  })
  test('can cross monitors', () => {
    const s = start()
    drag(s, at(1900, 10), at(1950, 60))
    assert.equal(s.outcome?.kind === 'done' && s.outcome.region.width, 50)
  })
  test('a click takes the front window', () => {
    const s = start()
    s.move(at(200, 200))
    assert.deepEqual(s.hover, front)
    drag(s, at(200, 200), at(202, 201))
    assert.deepEqual(s.outcome?.kind === 'done' && s.outcome.region, front)
  })
  test('a click on nothing keeps the capture going', () => {
    const s = start()
    drag(s, at(3000, 500), at(3000, 500))
    assert.equal(s.outcome, null)
    assert.equal(s.region, null)
  })
  test('a window partly off the desktop is cut to it', () => {
    const s = start({ windows: [{ x: -50, y: -20, width: 200, height: 100 }] })
    drag(s, at(10, 10), at(10, 10))
    assert.deepEqual(s.outcome?.kind === 'done' && s.outcome.region, { x: 0, y: 0, width: 150, height: 80 })
  })
  test('Shift makes a square, even at the edge', () => {
    const s = start({ keepRegion: true })
    drag(s, at(100, 1000), at(400, 1040), { shift: true })
    assert.deepEqual(s.region, { x: 100, y: 1000, width: 80, height: 80 })
  })
  test('Ctrl moves the region while it is being drawn', () => {
    const s = start({ keepRegion: true })
    s.press(at(100, 100)); s.move(at(200, 200)); s.move(at(250, 230), { ctrl: true })
    assert.deepEqual(s.region, { x: 150, y: 130, width: 100, height: 100 })
    s.move(at(260, 240)); s.release(at(260, 240))
    assert.deepEqual(s.region, { x: 150, y: 130, width: 110, height: 110 })
  })
  test('Alt keeps the region open, then handles, moving and Enter work', () => {
    const s = start()
    drag(s, at(100, 100), at(300, 300), { alt: true })
    assert.equal(s.outcome, null)
    drag(s, at(300, 300), at(400, 350))
    assert.deepEqual(s.region, { x: 100, y: 100, width: 300, height: 250 })
    drag(s, at(200, 200), at(0, 0))
    assert.deepEqual(s.region, { x: 0, y: 0, width: 300, height: 250 })
    s.key('ArrowRight', { shift: true })
    assert.equal(s.region?.x, 10)
    s.key('Enter')
    assert.equal(ended(s), 'done')
  })
  test('a handle grabbed off centre does not jump', () => {
    const s = start({ keepRegion: true })
    drag(s, at(100, 100), at(300, 300))
    drag(s, at(303, 298), at(303, 298))
    assert.deepEqual(s.region, { x: 100, y: 100, width: 200, height: 200 })
  })
  test('Space takes everything and ` takes the monitor under the pointer', () => {
    const all = start(); all.key(' ')
    assert.deepEqual(all.outcome?.kind === 'done' && all.outcome.region, desktop)
    const one = start(); one.key('`')
    assert.deepEqual(one.outcome?.kind === 'done' && one.outcome.region, right)
  })
  test('Ctrl+C and Ctrl+S need a region', () => {
    const s = start()
    assert.equal(s.key('c', { ctrl: true }), false)
    drag(s, at(0, 0), at(50, 50), { alt: true })
    s.key('s', { ctrl: true })
    assert.equal(s.outcome?.kind === 'done' && s.outcome.action, 'save')
  })
})

describe('marks', () => {
  test('draw first, then select: the marks stay', () => {
    const s = start()
    s.key('a'); drag(s, at(10, 10), at(200, 100))
    assert.equal(s.outcome, null)
    s.key('Tab'); drag(s, at(0, 0), at(300, 300))
    assert.equal(ended(s), 'done')
    assert.equal(s.marks.length, 1)
  })
  test('a stray click draws nothing and leaves nothing to undo', () => {
    const s = start()
    s.key('R'); drag(s, at(10, 10), at(11, 11))
    assert.equal(s.marks.length, 0)
    assert.equal(s.canUndo, false)
  })
  test('moving and repointing each undo in one step', () => {
    const s = start()
    s.key('a'); drag(s, at(100, 100), at(200, 100))
    s.key('v'); drag(s, at(150, 100), at(150, 150))
    drag(s, at(200, 150), at(300, 300))
    const arrow = () => { const m = s.marks[0]!; return m.kind === 'arrow' ? [m.from, m.to] : [] }
    assert.deepEqual(arrow(), [at(100, 150), at(300, 300)])
    s.undo(); assert.deepEqual(arrow(), [at(100, 150), at(200, 150)])
    s.undo(); assert.deepEqual(arrow(), [at(100, 100), at(200, 100)])
    s.redo(); assert.deepEqual(arrow(), [at(100, 150), at(200, 150)])
  })
  test('selecting without moving is not an edit', () => {
    const s = start()
    s.key('r'); drag(s, at(10, 10), at(90, 90))
    s.key('v'); drag(s, at(50, 50), at(50, 50))
    s.undo()
    assert.equal(s.marks.length, 0)
  })
  test('steps renumber when one goes', () => {
    const s = start()
    s.key('n')
    for (const x of [100, 200, 300]) drag(s, at(x, 100), at(x, 100))
    s.secondary(at(200, 100))
    assert.deepEqual(s.marks.map(m => stepNumber(s.marks, m.id)), [1, 2])
  })
  test('a new colour restyles the selected mark only', () => {
    const s = start()
    s.key('r'); drag(s, at(10, 10), at(90, 90))
    s.setStyle({ colour: '#000000' })
    assert.equal(s.marks[0]!.colour, '#e63333')
    s.key('v'); drag(s, at(50, 50), at(50, 50)); s.setStyle({ colour: '#ffffff' })
    assert.equal(s.marks[0]!.colour, '#ffffff')
  })
  test('typing owns the keyboard, and empty text is dropped', () => {
    const s = start()
    s.key('t'); s.press(at(50, 50))
    assert.equal(s.key('r'), false)
    s.finishText('  ', { width: 0, height: 0 })
    assert.equal(s.marks.length, 0)
    s.press(at(50, 50)); s.finishText('Hi', { width: 20, height: 20 })
    assert.equal(s.marks.length, 1)
  })
})

describe('leaving', () => {
  test('Esc goes back one step at a time', () => {
    const s = start({ keepRegion: true })
    drag(s, at(0, 0), at(300, 300))
    s.key('r'); drag(s, at(10, 10), at(90, 90))
    s.key('v'); drag(s, at(50, 50), at(50, 50))
    s.key('Escape'); assert.equal(s.selectedId, null)
    s.key('Escape'); assert.equal(s.region, null)
    s.key('Escape'); assert.equal(s.outcome?.kind, 'cancelled')
  })
  test('Esc during a drag drops only the drag', () => {
    const s = start()
    s.press(at(0, 0)); s.move(at(100, 100)); s.key('Escape')
    assert.equal(s.region, null)
    assert.equal(s.outcome, null)
    s.release(at(100, 100))
    assert.equal(s.outcome, null)
  })
  test('right-click on empty space cancels', () => {
    const s = start()
    s.secondary(at(3000, 500))
    assert.equal(s.outcome?.kind, 'cancelled')
  })
})
