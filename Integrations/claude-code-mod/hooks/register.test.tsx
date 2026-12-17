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
let registered: string[] = []

/** The world beneath the mod: its environment, files and rate limits. */
function world (on: On, env: Record<string, string>, rateLimits: unknown[] = []) {
  files = {}
  registered = []
  on('session.start', (_, e) => ({ cwd: e.cwd }))
  on('session.id', () => ({ value: 's1' }))
  on('tool.register', (_, e) => {
    registered.push(e.name)
    return { value: { tool: `mcp__goat-panel__${e.name}` } as never }
  })
  on('fs.list', (_, e) => ({
    value: Object.keys(files)
      .filter(path => path.startsWith(`${e.path}/`) && !path.slice(e.path.length + 1).includes('/'))
      .map(path => ({ name: path.slice(e.path.length + 1), kind: 'file' as const, size: 0, mtimeMs: 0, isLink: false }))
  }))
  on('fs.remove', (_, e) => {
    if (!files[e.path]) return { deny: 'ENOENT' }
    delete files[e.path]
    return { value: undefined }
  })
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

/** The band above the prompt, mounted with what the slot has left: what the mod hears. */
async function slotLeft ($: Engine, maxRows: number) {
  const ui = await $.ui.mount({
    plugin: 'goat-panel', surface: 'terminal', component: 'AbovePrompt',
    props: { hasSurvey: false, isCollapsed: false, isWorking: true, maxRows, bodyColumns: 115, scroll: { offset: 0, bodyRows: maxRows }, view: {} },
    viewport: { columns: 120, rows: 33 }
  } as never)
  await ui.unmount()
}

test('with the panel off, agent rows step aside while the prompt fills the slot', async ($, on) => {
  const clock = mock.clock(on)
  world(on, { HERDR_ENV: '1', HOME: '/Users/me' })
  files[PANEL] = { text: '{ "enabled": false }', mtimeMs: 1 }
  await start($)
  await clock.advance(2000)

  await slotLeft($, 4)
  expect(await rowIsHidden($)).toBe(false)
  await slotLeft($, 0) // the prompt grew into the last free row
  expect(await rowIsHidden($)).toBe(true)
  await slotLeft($, 3) // its row, `● main` and the blank above them would leave none to spare
  expect(await rowIsHidden($)).toBe(true)
  await slotLeft($, 4) // the prompt shrank: back
  expect(await rowIsHidden($)).toBe(false)
})

test('outside Goat the slot is not watched', async ($, on) => {
  mock.clock(on)
  world(on, { HOME: '/Users/me' })
  await start($)
  await rowIsHidden($)
  await slotLeft($, 0)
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

const TASKS = '/Users/me/.claude/tasks/s1'
const task = (id: string) => JSON.parse(files[`${TASKS}/${id}.json`]!.text)
async function call ($: Engine, tool: string, input: Record<string, unknown>) {
  const answer = await $.tool.call({ tool: `mcp__goat-panel__${tool}`, ...input } as never) as { result?: unknown; text?: string }
  return { text: typeof answer.result === 'string' ? answer.result : answer.text }
}

test('inside Goat the task tools keep the list in the files Goat reads', async ($, on) => {
  mock.clock(on)
  world(on, { HERDR_ENV: '1', HOME: '/Users/me' })
  await start($)
  expect(registered).toEqual(['TaskCreate', 'TaskUpdate', 'TaskList', 'TaskGet'])

  expect((await call($, 'TaskCreate', { subject: 'Read the code', description: 'Find the bug', activeForm: 'Reading the code' })).text)
    .toBe('Task #1 created successfully: Read the code')
  await call($, 'TaskCreate', { subject: 'Fix it', description: 'Patch and test' })
  expect(task('1')).toEqual({ id: '1', subject: 'Read the code', description: 'Find the bug', activeForm: 'Reading the code', status: 'pending', blocks: [], blockedBy: [] })

  await call($, 'TaskUpdate', { taskId: '2', addBlockedBy: ['1'] })
  await call($, 'TaskUpdate', { taskId: '1', status: 'in_progress' })
  expect(task('1')).toMatchObject({ status: 'in_progress', blocks: ['2'] })
  expect(task('2')).toMatchObject({ status: 'pending', blockedBy: ['1'] })
  expect((await call($, 'TaskList', {})).text).toBe('#1 [in_progress] Read the code\n#2 [pending] Fix it (blocked by #1)')

  await call($, 'TaskUpdate', { taskId: '1', status: 'deleted' })
  expect(files[`${TASKS}/1.json`]).toBeUndefined()
  expect(task('2').blockedBy).toEqual([])
  await call($, 'TaskCreate', { subject: 'Ship', description: '' })
  expect(task('3').subject).toBe('Ship')
  expect(Object.keys(files).filter(path => path.startsWith(TASKS) && /\.json\.[a-z0-9]+$/.test(path))).toEqual([])
})

test('outside Goat there are no task tools', async ($, on) => {
  mock.clock(on)
  world(on, { HOME: '/Users/me' })
  await start($)
  expect(registered).toEqual([])
})

/** The world plus what the engine below would compose, run and send. */
function nudgeWorld (on: On, env: Record<string, string>, agents: { list: unknown[] }, sent: { context?: readonly string[] }) {
  world(on, env)
  on('agent.list', () => ({ value: agents.list as never }))
  on('prompt.submit', (_, e) => {
    sent.context = e.context
    return { text: e.text }
  })
}

const submit = ($: Engine, text: string) => $.prompt.submit({ text, wait: false } as never)
const agent = (id: string, taskStatus: string) => ({ ...AGENT, id, description: `Agent ${id}`, taskStatus, rowIds: [id] })

test('inside Goat the first prompt of a conversation carries the task-list instruction', async ($, on) => {
  mock.clock(on)
  const sent: { context?: readonly string[] } = {}
  nudgeWorld(on, { HERDR_ENV: '1', HOME: '/Users/me' }, { list: [] }, sent)
  on('session.compact', (_, e) => ({ messages: e.messages }) as never)
  await start($)
  await submit($, 'first')
  expect(sent.context?.[0]).toStartWith('Goat task list.')
  await submit($, 'second')
  expect(sent.context).toBeUndefined()
  await $.session.compact({ trigger: 'manual', messages: [{ role: 'user', text: 'earlier', toolUses: [], toolResults: [] }] } as never)
  await submit($, 'after compaction')
  expect(sent.context?.[0]).toStartWith('Goat task list.')
})

test('outside Goat prompts are untouched', async ($, on) => {
  mock.clock(on)
  const sent: { context?: readonly string[] } = {}
  nudgeWorld(on, { HOME: '/Users/me' }, { list: [agent('b1', 'running')] }, sent)
  await start($)
  await submit($, 'go on')
  expect(sent.context).toBeUndefined()
})

const launch = ($: Engine, agentId: string, description: string) =>
  $.tool.call({ tool: 'Agent', description, prompt: `Do ${description}` } as never)

test('inside Goat a background agent gets a task until it reports', async ($, on) => {
  mock.clock(on)
  const agents = { list: [] as unknown[] }
  nudgeWorld(on, { HERDR_ENV: '1', HOME: '/Users/me' }, agents, {})
  on('tool.call', { tool: 'Agent' }, (_, e) => ({
    result: { status: 'async_launched', agentId: e.description === 'Scan the repo' ? 'b1' : 'b2', description: e.description, prompt: e.prompt, outputFile: '/tmp/out' }
  }) as never)
  on('agent.report', (_, e) => ({ text: e.text }) as never)
  await start($)
  await submit($, 'start')

  await launch($, 'b1', 'Scan the repo')
  expect(task('1')).toMatchObject({ subject: 'Scan the repo', status: 'in_progress', metadata: { goatAgentId: 'b1' } })

  await $.agent.report({ agentId: 'b1', subagentType: 'general-purpose', status: 'completed', text: 'Found 3 files' } as never)
  expect(task('1').status).toBe('completed')

  // One that ends without a report is completed at the next prompt.
  await launch($, 'b2', 'Run the tests')
  expect(task('2').status).toBe('in_progress')
  agents.list = [agent('b2', 'running')]
  await submit($, 'still going?')
  expect(task('2').status).toBe('in_progress')
  agents.list = [agent('b2', 'killed')]
  await submit($, 'and now?')
  expect(task('2').status).toBe('completed')
})

test('outside Goat a background agent gets no task', async ($, on) => {
  mock.clock(on)
  nudgeWorld(on, { HOME: '/Users/me' }, { list: [] }, {})
  on('tool.call', { tool: 'Agent' }, () => ({ result: { status: 'async_launched', agentId: 'b1', description: 'x', prompt: 'y', outputFile: '/tmp/out' } }) as never)
  await start($)
  await launch($, 'b1', 'Scan the repo')
  expect(Object.keys(files).filter(path => path.startsWith(TASKS))).toEqual([])
})
