import { expect, mock, test } from 'claude-code/testing'
import type { Engine } from 'claude-code/testing'
import type { On } from 'claude-code'

const SUPPORT = '/Users/me/Library/Application Support/HerdrM'
const PANEL = `${SUPPORT}/claude-panel.json`
const USAGE = `${SUPPORT}/claude-usage.json`
const HOUR = 3_600_000

/** What reached the engine beneath the mod, and the files it holds. */
const seen: { isHidden?: boolean; hint?: string } = {}
let files: Record<string, { text: string; mtimeMs: number }> = {}

/** The world beneath the mod: its environment, files and rate limits. */
function world (on: On, env: Record<string, string>, rateLimits: unknown[] = []) {
  files = {}
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('session.usage', () => ({ value: { rateLimits } as never }))
  on('session.measure', (_, e) => ({ changed: e.changed }) as never)
  on('env.get', (_, e) => ({ value: env[e.name] }))
  on('fs.stat', (_, e) => {
    const file = files[e.path]
    if (!file) return { deny: 'ENOENT' }
    return { value: { kind: 'file' as const, size: file.text.length, mtimeMs: file.mtimeMs, isLink: false } }
  })
  on('fs.read', (_, e) => (files[e.path] ? { value: files[e.path]!.text } : { deny: 'ENOENT' }))
  on('fs.write', (_, e) => {
    files[e.path] = { text: e.text, mtimeMs: 1 }
    return { value: undefined }
  })
  on('fs.rename', (_, e) => {
    const file = files[e.from]
    if (!file) return { deny: 'ENOENT' }
    files[e.to] = file
    delete files[e.from]
    return { value: undefined }
  })
  on('ui.render', { component: 'AgentRow' }, (_, e, next) => {
    seen.isHidden = e.props.isHidden
    return next(e)
  })
  on('ui.render', { component: 'PromptHint' }, (_, e, next) => {
    seen.hint = e.props.hint
    return next(e)
  })
}

const AGENT = {
  id: 'a1',
  description: 'Drill',
  type: 'general-purpose',
  status: 'running',
  kind: 'local_agent',
  taskStatus: 'running',
  label: '',
  startTime: 0,
  cwd: '/tmp',
  tokenCount: 0,
  tokenSamples: [],
  hasRow: true,
  concurrent: 1,
  depth: 0,
  isBackgroundEnabled: true,
  rowIds: ['a1'],
  isHidden: false
} as const

const start = ($: Engine) => $.session.start({ cwd: '/tmp', surface: 'terminal', isInteractive: true })

/** Mounts one agent row and answers whether it reached the engine hidden. */
async function rowIsHidden ($: Engine, surface: 'terminal' | 'desktop' = 'terminal') {
  seen.isHidden = undefined
  const ui = await $.ui.mount({ plugin: 'goat-panel', surface, component: 'AgentRow', requestId: 'a1', props: AGENT } as never)
  await ui.unmount()
  return seen.isHidden
}

/** The footer's right end as drawn, as text. */
async function footer ($: Engine) {
  const ui = await $.ui.mount({ plugin: 'goat-panel', surface: 'terminal', component: 'SessionMode', props: { modes: [] }, viewport: { columns: 140, rows: 40 } } as never)
  const text = JSON.stringify(await ui.drawn())
  await ui.unmount()
  return text
}

test('inside Goat with the panel on, agent rows are hidden; off, they come back', async ($, on) => {
  const clock = mock.clock(on)
  world(on, { HERDR_ENV: '1', HOME: '/Users/me' })
  files[PANEL] = { text: '{ "enabled": true }', mtimeMs: 1 }
  await start($)

  expect(await rowIsHidden($)).toBe(true)
  expect(await rowIsHidden($, 'desktop')).toBe(false)

  files[PANEL] = { text: '{ "enabled": false }', mtimeMs: 2 }
  await clock.advance(2000)
  expect(await rowIsHidden($)).toBe(false)
})

test('a missing panel file counts as off', async ($, on) => {
  mock.clock(on)
  world(on, { HERDR_ENV: '1', HOME: '/Users/me' })
  await start($)
  expect(await rowIsHidden($)).toBe(false)
})

test('outside Goat the rows stay, whatever the file says', async ($, on) => {
  mock.clock(on)
  world(on, { HOME: '/Users/me' })
  files[PANEL] = { text: '{ "enabled": true }', mtimeMs: 1 }
  await start($)
  expect(await rowIsHidden($)).toBe(false)
})

test('the usage windows go to the file Goat reads, only when they change', async ($, on) => {
  const clock = mock.clock(on, { now: Date.parse('2026-12-17T12:00:00Z') })
  world(on, { HERDR_ENV: '1', HOME: '/Users/me' }, [
    { kind: 'five_hour', percentUsed: 36, resetsAt: '2026-12-17T15:40:00Z' },
    { kind: 'seven_day', percentUsed: 72.5, resetsAt: '2026-12-20T07:00:00Z' }
  ])
  await start($)
  expect(JSON.parse(files[USAGE]!.text)).toEqual({
    fiveHour: { percent: 36, resetsAt: '2026-12-17T15:40:00Z' },
    week: { percent: 72.5, resetsAt: '2026-12-20T07:00:00Z' },
    updatedAt: '2026-12-17T12:00:00.000Z'
  })
  expect(Object.keys(files).filter(path => path.endsWith('.tmp'))).toEqual([])

  await clock.advance(HOUR)
  const measure = (percent: number) => $.session.measure({
    changed: ['rateLimits'],
    rateLimits: [{ kind: 'five_hour', percentUsed: percent, resetsAt: '2026-12-17T15:40:00Z' }]
  } as never)
  await measure(36)
  expect(JSON.parse(files[USAGE]!.text).updatedAt).toBe('2026-12-17T12:00:00.000Z')
  await measure(40)
  expect(JSON.parse(files[USAGE]!.text)).toMatchObject({ fiveHour: { percent: 40 }, week: { percent: 72.5 }, updatedAt: '2026-12-17T13:00:00.000Z' })
})

test('the meter shows outside Goat', async ($, on) => {
  mock.clock(on, { now: Date.parse('2026-12-17T12:00:00Z') })
  world(on, { HOME: '/Users/me' }, [{ kind: 'seven_day', percentUsed: 72, resetsAt: '2026-12-20T07:00:00Z' }])
  await start($)
  const outside = await footer($)
  expect(outside).toContain('week')
  expect(outside).toContain(' 72%')
  expect(outside).toContain(' ↻ 2d 19h')
})

test('inside Goat the footer has no meter', async ($, on) => {
  mock.clock(on, { now: Date.parse('2026-12-17T12:00:00Z') })
  world(on, { HERDR_ENV: '1', HOME: '/Users/me' }, [{ kind: 'seven_day', percentUsed: 72, resetsAt: '2026-12-20T07:00:00Z' }])
  await start($)
  expect(await footer($)).not.toContain('72%')
})

test('the cycle and interrupt hints are dropped', async ($, on) => {
  mock.clock(on)
  world(on, { HOME: '/Users/me' })
  await start($)
  const ui = await $.ui.mount({ plugin: 'goat-panel', surface: 'terminal', component: 'PromptHint', props: { isDraft: false, isWorking: true, hint: '(shift+tab to cycle) · esc to interrupt · ctrl+t to hide tasks' } } as never)
  await ui.unmount()
  expect(seen.hint).toBe('ctrl+t to hide tasks')
})
