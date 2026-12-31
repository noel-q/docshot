import assert from 'node:assert/strict'
import { describe, test } from 'node:test'
import type { Point } from '../src/core/geometry.ts'
import { corners, markHandles, stepLabel, stepNumber } from '../src/core/marks.ts'
import { CaptureSession, type Mods, type Setup } from '../src/core/session.ts'
import { DEFAULT_STYLE, OPTIONS, type Style, applies, readStyle } from '../src/core/style.ts'
import { type Command, ENTRIES, Keymap, chordOf, parseChord, shown, types } from '../src/core/keys.ts'
import { readSettings } from '../src/settings.ts'
import { hexToHsv, hsvToHex, mixed, parseHex } from '../src/core/colour.ts'

const desktop = { x: 0, y: 0, width: 3840, height: 1080 }
const left = { x: 0, y: 0, width: 1920, height: 1080 }, right = { ...left, x: 1920 }
const front = { x: 100, y: 100, width: 800, height: 600 }, back = { x: 50, y: 50, width: 1000, height: 900 }
const at = (x: number, y: number): Point => ({ x, y })

const start = (over: Partial<Setup> = {}): CaptureSession =>
  new CaptureSession({ desktop, monitors: [left, right], windows: [front, back], keepRegion: false, pointer: at(3000, 500), measure: (text, style) => ({ width: text.length * style.textSize, height: style.textSize }), ...over })

function drag(s: CaptureSession, a: Point, b: Point, mods: Mods = {}): void {
  s.press(a, mods); s.move(b, mods); s.release(b, mods)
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
  test('a new colour restyles the selected mark, and nothing once it is deselected', () => {
    const s = start()
    s.key('r'); drag(s, at(10, 10), at(90, 90))
    s.setStyle({ colour: '#ffffff' })
    assert.equal(s.marks[0]!.style.colour, '#ffffff')
    s.key('Escape'); s.setStyle({ colour: '#000000' })
    assert.equal(s.marks[0]!.style.colour, '#ffffff')
  })
  test('typing owns the keyboard, and empty text is dropped', () => {
    const s = start()
    s.key('t'); s.press(at(50, 50))
    assert.equal(s.key('r'), false)
    s.finishText('  ')
    assert.equal(s.marks.length, 0)
    s.press(at(50, 50)); s.finishText('Hi')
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

describe('style', () => {
  test('one slider drag is one undo, and the next is another', () => {
    const s = start()
    s.key('r'); drag(s, at(10, 10), at(90, 90))
    s.key('v'); drag(s, at(50, 50), at(50, 50))
    for (const width of [5, 6, 7]) s.setStyle({ width }, 'first')
    for (const width of [8, 9]) s.setStyle({ width }, 'second')
    s.undo(); assert.equal(s.marks[0]!.style.width, 7)
    s.undo(); assert.equal(s.marks[0]!.style.width, 4)
  })
  test('options that would do nothing are greyed out', () => {
    const off = (shape: Style['shape']) => OPTIONS.rectangle.filter(o => !applies(o, 'rectangle', { ...DEFAULT_STYLE, shape })).join(' ')
    assert.equal(off('outline'), 'fill')
    assert.equal(off('filled'), 'fill width dash')
    assert.equal(off('both'), '')
    assert.ok(applies('width', 'arrow', { ...DEFAULT_STYLE, shape: 'filled' }))
  })
  test('text is measured again when its size changes', () => {
    const s = start()
    s.key('t'); s.press(at(50, 50)); s.finishText('Hi')
    s.key('v'); drag(s, at(55, 55), at(55, 55)); s.setStyle({ textSize: 50 })
    const m = s.marks[0]!
    assert.deepEqual(m.kind === 'text' && m.box, { width: 100, height: 50 })
  })
  test('[ and ] change the size that fits the tool, within limits', () => {
    const s = start()
    assert.equal(s.key(']'), false)
    s.key('a'); s.key(']'); assert.equal(s.style.width, 5)
    for (let i = 0; i < 20; i++) s.key('[')
    assert.equal(s.style.width, 1)
    s.key('b'); s.key(']'); assert.equal(s.style.strength, DEFAULT_STYLE.strength + 1)
  })
  test('a damaged saved style falls back piece by piece', () => {
    assert.deepEqual(readStyle(null), DEFAULT_STYLE)
    assert.deepEqual(readStyle({ colour: 'red', width: 9999, dash: 'wavy', fill: '#00ff00', shape: 'round', bold: 1 }), { ...DEFAULT_STYLE, width: 40, fill: '#00ff00' })
  })
  test('the eyedropper keeps the selection and returns to the tool before it', () => {
    const s = start()
    s.key('r'); drag(s, at(10, 10), at(90, 90))
    s.key('v'); drag(s, at(50, 50), at(50, 50))
    s.key('i'); s.key('i')
    assert.equal(s.selected?.kind, 'rectangle')
    s.key('Escape')
    assert.equal(s.tool, 'select')
    assert.equal(s.selected?.kind, 'rectangle')
  })
  test('colours survive the trip through the picker', () => {
    for (const hex of ['#e63333', '#000000', '#ffffff', '#123456', '#00ff7f', '#8040c0']) assert.equal(hsvToHex(hexToHsv(hex)), hex)
    assert.equal(parseHex(' #ABC '), '#aabbcc')
    assert.equal(parseHex('12345'), null)
  })
  test('steps can be lettered', () => {
    assert.deepEqual([1, 26, 27, 52, 53].map(n => stepLabel(n, 'letters')), ['A', 'Z', 'AA', 'AZ', 'BA'])
  })
})

describe('capture again', () => {
  const finished = (): CaptureSession => {
    const s = start()
    s.key('a'); drag(s, at(10, 10), at(200, 100))
    s.key('r'); drag(s, at(300, 300), at(400, 400))
    s.key('Tab'); drag(s, at(1000, 0), at(1200, 300))
    return s
  }
  test('keeps every mark, still editable and undoable', () => {
    const old = finished(), s = start()
    s.resume(old.snapshot(), 'reselect')
    assert.equal(s.region, null)
    assert.equal(s.tool, 'region')
    s.key('v'); drag(s, at(350, 350), at(360, 350))
    const box = s.marks[1]!
    assert.equal(box.kind === 'rectangle' && box.rect.x, 310)
    s.undo(); s.undo()
    assert.equal(s.marks.length, 1)
    s.key('Tab'); drag(s, at(0, 0), at(500, 500))
    assert.equal(ended(s), 'done')
  })
  test('new marks never share an id with old ones', () => {
    const s = start()
    s.resume(finished().snapshot(), 'reselect')
    s.key('l'); drag(s, at(600, 600), at(700, 700))
    assert.equal(new Set(s.marks.map(m => m.id)).size, 3)
  })
  test('leaves the finished capture alone, so cancelling loses nothing', () => {
    const before = finished().snapshot(), s = start()
    s.resume(before, 'reselect')
    s.key('v'); drag(s, at(350, 350), at(350, 350)); s.key('Delete')
    assert.equal(s.marks.length, 1)
    assert.equal(before.marks.length, 2)
  })
  test('Edit keeps the region', () => {
    const s = start()
    s.resume(finished().snapshot(), 'edit')
    assert.equal(s.region?.x, 1000)
    assert.equal(s.tool, 'select')
    assert.equal(s.key('Enter'), true)
  })
  test('G brings the last drawings onto a new capture, once', () => {
    const s = start({ previous: finished().marks })
    s.key('g'); s.key('g')
    assert.equal(s.marks.length, 2)
    s.undo()
    assert.equal(s.marks.length, 0)
  })
  test('text can be changed, and clearing it removes it', () => {
    const s = start()
    s.key('t'); s.press(at(50, 50)); s.finishText('Hi')
    s.key('Escape'); assert.equal(s.editText(at(55, 55)), false)
    s.key('v'); assert.equal(s.editText(at(55, 55)), true)
    s.finishText('Hello')
    const m = s.marks[0]!
    assert.equal(m.kind === 'text' && m.text, 'Hello')
    s.editText(at(55, 55)); s.finishText('')
    assert.equal(s.marks.length, 0)
  })
})

test('settings: copying is on unless it was turned off, and damage is ignored', () => {
  for (const text of [null, '', '{oops', '5', '{"copyAutomatically":"no"}']) assert.equal(readSettings(text).copyAutomatically, true)
  assert.equal(readSettings('{"copyAutomatically":false}').copyAutomatically, false)
})

test('settings: the card shows for 8 seconds unless a sensible time was set', () => {
  for (const text of [null, '{"cardSeconds":0}', '{"cardSeconds":"5"}', '{"cardSeconds":9999}']) assert.equal(readSettings(text).cardSeconds, 8)
  assert.equal(readSettings('{"cardSeconds":20}').cardSeconds, 20)
})

describe('the mark just drawn', () => {
  const box = (s: CaptureSession, i = 0) => { const m = s.marks[i]!; return 'rect' in m ? m.rect : assert.fail() }
  test('is selected, and the next one takes over', () => {
    const s = start()
    s.key('r'); drag(s, at(100, 100), at(300, 300)); assert.equal(s.selectedId, s.marks[0]!.id)
    drag(s, at(500, 500), at(600, 600))
    assert.equal(s.marks.length, 2)
    assert.equal(s.selectedId, s.marks[1]!.id)
    assert.equal(s.tool, 'rectangle')
  })
  test('is resized by its handle and moved by its edge', () => {
    const s = start()
    s.key('r'); drag(s, at(100, 100), at(300, 300))
    drag(s, at(300, 300), at(400, 350)); assert.deepEqual(box(s), { x: 100, y: 100, width: 300, height: 250 })
    drag(s, at(100, 180), at(110, 180)); assert.deepEqual(box(s), { x: 110, y: 100, width: 300, height: 250 })
    assert.equal(s.marks.length, 1)
  })
  test('leaves room to draw inside an outline, but a filled one moves', () => {
    const s = start()
    s.key('r'); drag(s, at(100, 100), at(300, 300)); drag(s, at(150, 150), at(200, 200))
    assert.equal(s.marks.length, 2)
    s.setStyle({ shape: 'filled' }); drag(s, at(175, 175), at(185, 175))
    assert.equal(s.marks.length, 2)
    assert.equal(box(s, 1).x, 160)
    drag(s, at(185, 175), at(230, 230), { ctrl: true })
    assert.equal(s.marks.length, 3)
  })
  test('does not catch the next pen stroke', () => {
    const s = start()
    s.key('f'); drag(s, at(100, 100), at(150, 150)); drag(s, at(125, 125), at(180, 100))
    assert.equal(s.marks.length, 2)
  })
  test('a click elsewhere only deselects', () => {
    const s = start()
    s.key('r'); drag(s, at(100, 100), at(300, 300)); drag(s, at(600, 600), at(600, 600))
    assert.equal(s.selectedId, null)
    assert.equal(s.marks.length, 1)
  })
})

describe('rotation', () => {
  const near = (a: Point, b: Point): void => assert.ok(Math.hypot(a.x - b.x, a.y - b.y) < 0.01, `${JSON.stringify(a)} is not ${JSON.stringify(b)}`)
  const quarter = (): CaptureSession => {
    const s = start()
    s.key('r'); drag(s, at(200, 200), at(400, 300))
    drag(s, at(300, 172), at(500, 252))
    return s
  }
  test('the handle turns a box, and undo turns it back in one step', () => {
    const s = quarter()
    near(corners(s.marks[0]!)[0], at(350, 150))
    s.undo()
    near(corners(s.marks[0]!)[0], at(200, 200))
  })
  test('Shift turns in steps of 15 degrees', () => {
    const s = start()
    s.key('r'); drag(s, at(200, 200), at(400, 300)); drag(s, at(300, 172), at(345, 180), { shift: true })
    const m = s.marks[0]!
    assert.equal('angle' in m && Math.round(m.angle * 180 / Math.PI), 30)
  })
  test('resizing a turned box keeps the opposite corner still', () => {
    const s = start()
    s.key('r'); drag(s, at(200, 200), at(400, 300)); drag(s, at(300, 172), at(340, 180))
    const before = corners(s.marks[0]!)
    drag(s, before[2], at(500, 450))
    const after = corners(s.marks[0]!)
    near(after[0], before[0])
    near(after[2], at(500, 450))
  })
  test('a turned box is picked up where it is seen', () => {
    const s = quarter()
    s.key('v'); drag(s, at(210, 210), at(210, 210)); assert.equal(s.selectedId, null)
    drag(s, at(300, 340), at(300, 340)); assert.notEqual(s.selectedId, null)
  })
  test('the handle goes below a box at the top of the screen', () => {
    const s = start()
    s.key('r'); drag(s, at(200, 5), at(400, 105))
    assert.deepEqual(markHandles(s.marks[0]!).at(-1), ['turn', at(300, 133)])
  })
  test('turned text keeps its corner when its size changes', () => {
    const s = start()
    s.key('t'); s.press(at(500, 500)); s.finishText('Hello')
    const [, turn] = markHandles(s.marks[0]!)[0]!
    drag(s, turn, at(turn.x + 60, turn.y + 20))
    const before = corners(s.marks[0]!)[0]
    s.key('.', { ctrl: true, shift: true })
    near(corners(s.marks[0]!)[0], before)
  })
})

test('Ctrl+> and Ctrl+< step through the sizes in Word, for text only', () => {
  const s = start()
  s.key('r'); assert.equal(s.key('.', { ctrl: true, shift: true }), false)
  s.key('t'); s.press(at(50, 50)); s.finishText('Hi')
  const size = () => s.marks[0]!.style.textSize
  s.key('.', { ctrl: true, shift: true }); assert.equal(size(), 28)
  s.key('.', { ctrl: true }); assert.equal(size(), 36)
  s.key(',', { ctrl: true, shift: true }); s.key(',', { ctrl: true }); assert.equal(size(), 26)
  for (let i = 0; i < 40; i++) s.key('.', { ctrl: true })
  assert.equal(size(), 120)
})

describe('shortcuts', () => {
  const k = (text: string) => parseChord(text) ?? assert.fail(text)
  const check = (c: Command, text: string) => Keymap.usual.check(c, k(text))
  const find = (text: string, map = Keymap.usual) => map.find('capture', k(text))
  test('read back as they are written', () => {
    for (const text of ['PrtScn', 'Ctrl+Shift+Alt+S', 'Esc', 'Space', '`', 'Ctrl+.', 'F5', 'Ctrl++', '+', 'Shift+Page Up', 'Del']) assert.equal(shown(k(text)), text)
    for (const text of ['', 'Ctrl+', 'Ctrl+Shift+', 'Banana', 'F25']) assert.equal(parseChord(text), null)
  })
  test('the usual ones are allowed and never clash', () => {
    for (const e of ENTRIES) assert.equal(Keymap.usual.check(e.command, e.usual), null)
  })
  test('a card can use a key by itself, even one a tool uses', () => {
    assert.equal(check('cardCopy', 'C'), null); assert.equal(check('cardAgain', 'R'), null)
    for (const text of ['C', 'Shift+C', 'Space']) assert.ok(types(k(text)), text)
    for (const text of ['Ctrl+C', 'Esc', 'F5', 'PrtScn', 'Alt+C']) assert.ok(!types(k(text)), text)
  })
  test('a key already in use says what for, and moves only when told to', () => {
    const problem = check('arrow', 'R')
    assert.equal(problem?.other, 'rectangle'); assert.equal(problem.blocked, false)
    const map = Keymap.usual.with('arrow', k('R'))
    assert.equal(map.label('arrow'), 'R'); assert.equal(map.label('rectangle'), '')
  })
  test('one that works anywhere clashes with the capture screen and the card', () => {
    for (const c of ['cardCopy', 'blur'] as const) assert.equal(check(c, 'Ctrl+Shift+Alt+S')?.other, 'takeRegionToo')
    const map = Keymap.usual.with('takeRegion', k('Ctrl+C'))
    assert.equal(map.get('copy'), null); assert.equal(map.get('cardCopy'), null)
  })
  test('taking a screenshot never steals a key people type with', () => {
    for (const text of ['C', 'Shift+C', 'Space', 'Enter', 'Esc', 'Left']) assert.ok(check('takeRegion', text)?.blocked, text)
    for (const text of ['Ctrl+Q', 'F5', 'Alt+Q']) assert.equal(check('takeRegion', text)?.blocked, false, text)
    for (const text of ['Pause', 'Ctrl+Shift+4', 'Ctrl+Alt+Q', 'Ctrl+F5']) assert.equal(check('takeRegion', text), null, text)
    assert.equal(Keymap.usual.with('takeRegion', k('C')), Keymap.usual)
  })
  test("Windows' keys and the ways out stay put", () => {
    for (const c of ['takeRegion', 'arrow', 'cardCopy'] as const) for (const text of ['Alt+Tab', 'Alt+F4', 'Ctrl+Alt+Del', 'Ctrl+Shift+Esc']) assert.ok(check(c, text)?.blocked, text)
    assert.ok(check('arrow', 'Esc')?.blocked); assert.ok(check('arrow', 'Shift+Up')?.blocked); assert.ok(check('takeRegion', 'F12')?.blocked)
    assert.equal(check('cardClose', 'Esc'), null)
  })
  test('changed keys work on the capture screen, and the old ones stop', () => {
    const s = start({ keys: Keymap.usual.with('arrow', k('Q')).with('undo', k('Ctrl+U')) })
    assert.equal(s.key('a'), false); s.key('q'); assert.equal(s.tool, 'arrow')
    drag(s, at(10, 10), at(200, 100)); assert.equal(s.key('z', { ctrl: true }), false); s.key('u', { ctrl: true }); assert.equal(s.marks.length, 0)
  })
  test('spare keys give way to anything they are set for', () => {
    assert.equal(find('E'), 'ellipse'); assert.equal(find('Ctrl+Shift+Z'), 'redo')
    assert.equal(find('E', Keymap.usual.with('eyedropper', k('E'))), 'eyedropper')
    assert.equal(find('E', Keymap.usual.with('ellipse', null)), null)
  })
  test('Shift makes no difference unless a shortcut asks for it', () => {
    assert.equal(find('Shift+R'), 'rectangle')
    const map = Keymap.usual.with('arrow', k('Shift+R'))
    assert.equal(find('Shift+R', map), 'arrow'); assert.equal(find('R', map), 'rectangle')
  })
  test('changes survive being saved, even a swap', () => {
    const map = Keymap.usual.with('arrow', k('R')).with('rectangle', k('A')).with('cardCopy', k('C')).with('takeMonitor', null)
    const back = readSettings(JSON.stringify({ keys: map })).keys
    for (const e of ENTRIES) assert.equal(back.label(e.command), map.label(e.command))
    assert.equal(Object.keys(map.toJSON()).length, 4)
  })
  test('damaged or clashing saved keys do no harm', () => {
    const map = readSettings('{"keys":{"arrow":"Banana","line":5,"takeRegion":"C","blur":"Q","redact":"Q","nonsense":"X"}}').keys
    assert.deepEqual([map.label('arrow'), map.label('line'), map.label('takeRegion')], ['A', 'L', 'PrtScn'])
    assert.equal((['blur', 'redact'] as const).filter(c => map.label(c) === 'Q').length, 1)
    assert.equal(chordOf('Q').key, 'q')
  })
})

describe('appearance', () => {
  test('the theme follows Windows and the accent is our own, unless changed', () => {
    for (const text of [null, '{}', '{"theme":"blue","accent":"red"}', '{"theme":5,"accent":7}']) {
      const s = readSettings(text)
      assert.deepEqual([s.theme, s.accent, s.cardTakesKeyboard], ['system', null, false])
    }
    const s = readSettings('{"theme":"dark","accent":"#1aa7ff","cardTakesKeyboard":true}')
    assert.deepEqual([s.theme, s.accent, s.cardTakesKeyboard], ['dark', '#1aa7ff', true])
  })
  test('colours mix part of the way', () => {
    assert.equal(mixed('#000000', '#ffffff', 0.5), '#808080'); assert.equal(mixed('#123456', '#ffffff', 0), '#123456')
  })
})
