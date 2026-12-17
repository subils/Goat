import type { EngineInterface, Register, RenderViewport, SessionRateLimit } from 'claude-code'

import { finishAgents, listTasks, runTaskTool, SPECS, STANDING, TASK_TOOLS, trackAgent } from './tasks'
import type { TaskTool } from './tasks'

// Goat (a macOS workspace over herdr) shows a Claude session's tasks, agents and the
// subscription usage in its own window. This mod keeps Claude Code's prompt area from
// showing the same things twice:
//
// - Inside Goat (HERDR_ENV=1) with its right-hand panel on, Claude's agent rows under the
//   prompt (`● main`, each subagent or teammate) are hidden; the Agents card lists them.
//   With the panel off they show, until the prompt fills the room under the transcript:
//   then they step aside, so the prompt's end and the footer stay on screen (see ROOM).
// - Every session writes the 5-hour and weekly usage windows to a file Goat reads, and
//   draws a usage meter at the right of the footer only outside Goat.
// - The footer's "(shift+tab to cycle)" and "esc to interrupt" hints are dropped.
//
// - Inside Goat the task list is the mod's own: TaskCreate, TaskUpdate, TaskList and TaskGet
//   (tasks.ts) write the files Goat's Tasks card reads, and their calls draw nothing in
//   the transcript. Claude Code's built-in task tools stay off (no
//   CLAUDE_CODE_ENABLE_TODO_TOOLS), because their checklist above the prompt can't be
//   hidden by a mod. To keep that list current, the first prompt of each conversation
//   (again after /clear or a compaction) carries a short standing instruction
//   (STANDING), unseen by the user; and the mod itself gives each background agent the
//   main conversation launches a task, in_progress, completed when the agent reports
//   (agent.report; checked again against $.agent.list() at each prompt). The engine
//   offers no system-prompt hook that fires for a mod in 2.1.351 interactive sessions
//   (prompt.compose and prompt.context never ran in tests), hence the prompt context.
//
// Claude Code 2.1.351 gives mods no hook for the permission-mode label (`⏵⏵ bypass
// permissions on`) either, so it stays.
//
// Goat writes `{ "enabled": true|false }` to PANEL_FILE when the panel is turned on or off
// (⌥⌘I, the bar's button) and `false` when it quits. Sessions inside Goat stat it every
// couple of seconds and read it only when it changed. A missing file is "off".

const SUPPORT = 'Library/Application Support/HerdrM'
const PANEL_FILE = `${SUPPORT}/claude-panel.json`
const USAGE_FILE = `${SUPPORT}/claude-usage.json`
const CHECK_MS = 2000
const TICK_MS = 60_000

let inGoat = false
let panelFile: string | undefined
let usageFile: string | undefined
let isPanelOn = false
let seenMtime = -1
let tasksRoot: string | undefined
let taskQueue: Promise<unknown> = Promise.resolve()
let standingFor: string | undefined // the conversation that has the standing instruction
let panelTimer: { cancel: () => void } | undefined
let room = Infinity // rows the bottom slot has left above the prompt (AbovePrompt maxRows)
let agentRows = 0 // the agents with a row under the prompt (`● main` and a blank come with them)
let isCrowded = false // agent rows stepped aside for the prompt
let tickTimer: { cancel: () => void } | undefined

// ---- the panel signal --------------------------------------------------------------

/** Reads the panel state when the file changed; a missing or broken file is "off". */
async function checkPanel ($: EngineInterface) {
  if (panelFile === undefined) return
  let next = false
  try {
    const { mtimeMs, kind } = await $.fs.stat(panelFile)
    if (kind === 'file' && mtimeMs === seenMtime) return
    seenMtime = kind === 'file' ? mtimeMs : -1
    if (kind === 'file') next = (JSON.parse(await $.fs.read(panelFile)) as { enabled?: unknown }).enabled === true
  } catch {
    seenMtime = -1
  }
  if (next !== isPanelOn) {
    isPanelOn = next
    // Turned off over a tall prompt, the rows wait until they fit.
    isCrowded = !next && room < agentRows + AROUND + 1
    $.ui.invalidate('ui.render')
  }
}

// ---- room for the prompt -----------------------------------------------------------

// ROOM. Claude Code 2.1.351's fullscreen layout gives the slot under the transcript (task
// list, prompt, footer, agent rows) at most half the terminal's rows, but lets the prompt
// grow to a third of them without counting what else is in the slot. Past that, the
// slot's last rows (the prompt's end, its border, the footer, the agent rows) are laid
// out under the last row and never drawn, and the line being typed is off screen.
// `AbovePrompt`'s maxRows is what the slot has left above the prompt: at 0 it is full, and
// the agent rows (with the blank and the `● main` row above them) are the part a mod can
// take out. They come back only with a row to spare, or they would take the last row and
// go again at once.
const AROUND = 2 // the blank row and `● main`, drawn with the agents' own rows

/** Agent rows out of the way while the slot is full, back once they fit again. */
function fit ($: EngineInterface) {
  const next = isCrowded
    ? room < agentRows + AROUND + 1
    : agentRows > 0 && room <= 0
  if (next !== isCrowded) {
    isCrowded = next
    $.ui.invalidate('ui.render')
  }
}

// ---- the usage windows -------------------------------------------------------------

type Window = { percent: number; resetsAt?: string }
type Usage = { fiveHour?: Window; week?: Window }

let usage: Usage = {}
let written = '' // the windows last written, to write only on a change

const KEYS: Record<string, keyof Usage> = { five_hour: 'fiveHour', seven_day: 'week' }

function usageOf (limits: readonly SessionRateLimit[]): Usage {
  const found: Usage = {}
  for (const limit of limits) {
    const key = KEYS[limit.kind]
    if (key) found[key] = limit.resetsAt ? { percent: limit.percentUsed, resetsAt: limit.resetsAt } : { percent: limit.percentUsed }
  }
  return found
}

/** Keeps a reading, redraws the meter, and writes the file when the windows changed. */
async function remember ($: EngineInterface, found: Usage) {
  if (found.fiveHour === undefined && found.week === undefined) return
  usage = { ...usage, ...found }
  if (!inGoat) $.ui.invalidate('ui.render')
  const windows = JSON.stringify(usage)
  if (windows === written || usageFile === undefined) return
  written = windows
  const now = await $.clock.now()
  const text = JSON.stringify({ ...usage, updatedAt: new Date(now).toISOString() }, null, 2) + '\n'
  const temp = `${usageFile}.${now.toString(36)}${Math.random().toString(36).slice(2, 8)}.tmp`
  try {
    await $.fs.write(temp, text)
    await $.fs.rename(temp, usageFile)
  } catch {
    written = '' // try again with the next reading
  }
}

/** The last reading any session wrote: what the meter shows until this one reports. */
async function adoptFile ($: EngineInterface) {
  if (usageFile === undefined) return
  try {
    const saved = JSON.parse(await $.fs.read(usageFile)) as Usage
    const found: Usage = {}
    if (typeof saved.fiveHour?.percent === 'number') found.fiveHour = saved.fiveHour
    if (typeof saved.week?.percent === 'number') found.week = saved.week
    if (usage.fiveHour === undefined && usage.week === undefined) {
      usage = found
      written = JSON.stringify(found)
      if (!inGoat) $.ui.invalidate('ui.render')
    }
  } catch {}
}

// ---- the meter, outside Goat -------------------------------------------------------

const CELLS = 10
// The footer row: two columns of padding at each end, the mode label at the left (up to
// `⏵⏵ accept edits on ·`) and the hint after it, two columns at least before the meter.
const FOOTER = 4 + 2 + 20
const BETWEEN = '  |  '
const CYCLE_HINT = /\s*\([^()]+ to cycle\)/
const INTERRUPT_HINT = /\s*esc to interrupt/

let hintWidth = 0
let lastHint = ''
let lastTidied = ''

const widthOf = (text: string) => [...text.replace(/[\uFE0E\uFE0F]/g, '')].length
const colorFor = (percent: number) => (percent >= 90 ? 'error' : percent >= 75 ? 'warning' : 'claude')

/** "42m", "3h 5m", "2d 4h": how long until the window resets. */
function until (ms: number) {
  const minutes = Math.max(1, Math.round(ms / 60000))
  if (minutes < 60) return `${minutes}m`
  const hours = Math.floor(minutes / 60)
  if (hours < 24) return `${hours}h ${minutes % 60}m`
  return `${Math.floor(hours / 24)}d ${hours % 24}h`
}

/** The hint line without the cycle and interrupt hints, and the empty parts they leave. */
function tidy (hint: string) {
  if (!CYCLE_HINT.test(hint) && !INTERRUPT_HINT.test(hint)) return hint
  return hint
    .replace(CYCLE_HINT, ' · ')
    .replace(INTERRUPT_HINT, ' · ')
    .split('·')
    .map(part => part.trim())
    .filter(Boolean)
    .join(' · ')
}

function roomOf (e: { surface: string; viewport?: RenderViewport }) {
  if (e.viewport === undefined) return Infinity
  return e.viewport.columns - FOOTER - (hintWidth > 0 ? 1 + hintWidth : 0)
}

// ---- start and hooks ---------------------------------------------------------------

/** Answers one call of a task tool, after the calls before it. */
function serve ($: EngineInterface, name: TaskTool, e: object) {
  const root = tasksRoot
  if (root === undefined) return { deny: 'Goat task tools work only inside Goat' }
  const { tool: _tool, tool_use_id: _id, ...input } = e as Record<string, unknown>
  const run = taskQueue.then(() => runTaskTool($, root, name, input))
  taskQueue = run.catch(() => {})
  return run
    .then(reply => (reply.isError
      ? { deny: reply.text }
      : { result: reply.text }))
    .catch(error => ({ deny: `Task list error: ${String(error)}` }))
}

/** Runs task-list work after the calls before it; a failure is dropped, never thrown. */
function queued (work: () => Promise<unknown>) {
  const run = taskQueue.then(work)
  taskQueue = run.catch(() => {})
  return run.catch(() => {})
}

/** Completes the tasks of tracked agents that have ended without a report heard. */
async function reconcile ($: EngineInterface, root: string) {
  const open = (await listTasks($, root)).filter(task => task.status !== 'completed' && typeof task.metadata?.goatAgentId === 'string')
  if (open.length === 0) return
  const agents = await $.agent.list()
  const live = new Set(agents.filter(agent => agent.taskStatus === 'running' || agent.taskStatus === 'pending').map(agent => agent.id))
  const ended = open.map(task => task.metadata!.goatAgentId as string).filter(id => !live.has(id))
  if (ended.length > 0) await finishAgents($, root, ended)
}

const isTaskTool = (tool: string) => TASK_TOOLS.some(name => tool === `mcp__goat-panel__${name}` || (inGoat && tool === name))

async function begin ($: EngineInterface, isInteractive: boolean) {
  panelTimer?.cancel()
  tickTimer?.cancel()
  panelTimer = tickTimer = undefined
  isPanelOn = false
  seenMtime = -1
  inGoat = (await $.env.get('HERDR_ENV')) === '1'
  const home = await $.env.get('HOME')
  // GOAT_PANEL_FILE and GOAT_USAGE_FILE point a test session at files of its own.
  const panel = await $.env.get('GOAT_PANEL_FILE')
  const used = await $.env.get('GOAT_USAGE_FILE')
  panelFile = panel ? panel : home ? `${home}/${PANEL_FILE}` : undefined
  usageFile = used ? used : home ? `${home}/${USAGE_FILE}` : undefined
  if (!inGoat) panelFile = undefined
  const tasksDir = await $.env.get('GOAT_TASKS_DIR')
  const configDir = await $.env.get('CLAUDE_CONFIG_DIR')
  tasksRoot = tasksDir ? tasksDir : configDir ? `${configDir}/tasks` : home ? `${home}/.claude/tasks` : undefined
  if (inGoat && tasksRoot !== undefined) {
    await $.tool.register({ name: 'TaskCreate', title: 'TaskCreate', isDeferred: false, ...SPECS.TaskCreate })
    await $.tool.register({ name: 'TaskUpdate', title: 'TaskUpdate', isDeferred: false, ...SPECS.TaskUpdate })
    await $.tool.register({ name: 'TaskList', title: 'TaskList', isDeferred: false, ...SPECS.TaskList })
    await $.tool.register({ name: 'TaskGet', title: 'TaskGet', isDeferred: false, ...SPECS.TaskGet })
  }

  await adoptFile($)
  await remember($, usageOf((await $.session.usage()).rateLimits))
  if (!isInteractive) return
  if (panelFile !== undefined) {
    await checkPanel($)
    panelTimer = $.clock.every(CHECK_MS, () => { void checkPanel($) })
  }
  // Outside Goat the meter's countdown moves once a minute.
  if (!inGoat) tickTimer = $.clock.every(TICK_MS, () => { $.ui.invalidate('ui.render') })
}

export const register: Register = on => {
  inGoat = false
  panelFile = usageFile = undefined
  isPanelOn = false
  seenMtime = -1
  usage = {}
  written = ''
  standingFor = undefined
  room = Infinity
  agentRows = 0
  isCrowded = false
  hintWidth = 0
  lastHint = lastTidied = ''

  on('session.start', async ($, e, next) => {
    await begin($, e.isInteractive)
    return next(e)
  })

  on('session.end', ($, e, next) => {
    standingFor = undefined // a cleared conversation gets the instruction again
    if (e.reason !== 'clear') {
      panelTimer?.cancel()
      tickTimer?.cancel()
      panelTimer = tickTimer = undefined
    }
    return next(e)
  })

  on('session.measure', async ($, e, next) => {
    if (e.changed.includes('rateLimits')) await remember($, usageOf(e.rateLimits))
    return next(e)
  })

  // Goat's task tools: one call at a time, so two agents never write the same id.
  on('tool.run', { tool: 'mcp__goat-panel__TaskCreate' }, ($, e) => serve($, 'TaskCreate', e))
  on('tool.run', { tool: 'mcp__goat-panel__TaskUpdate' }, ($, e) => serve($, 'TaskUpdate', e))
  on('tool.run', { tool: 'mcp__goat-panel__TaskList' }, ($, e) => serve($, 'TaskList', e))
  on('tool.run', { tool: 'mcp__goat-panel__TaskGet' }, ($, e) => serve($, 'TaskGet', e))

  // After a compaction the instruction may be gone from the conversation: send it again.
  on('session.compact', async ($, e, next) => {
    const answer = await next(e)
    if ((e as { agentId?: string }).agentId === undefined) standingFor = undefined
    return answer
  })

  // Each background agent the main conversation launches gets a task, in_progress...
  on('tool.call', { tool: 'Agent' }, async ($, e, next) => {
    const answer = await next(e)
    const root = tasksRoot
    const launched = 'result' in answer ? (answer.result as { status?: string; agentId?: string } | undefined) : undefined
    if (inGoat && root !== undefined && e.agentId === undefined && launched?.status === 'async_launched' && launched.agentId) {
      const agentId = launched.agentId
      await queued(() => trackAgent($, root, agentId, String(e.description ?? ''), String(e.prompt ?? '')))
    }
    return answer
  })

  // ...completed when it reports, whatever its outcome.
  on('agent.report', async ($, e, next) => {
    const answer = await next(e)
    const root = tasksRoot
    if (inGoat && root !== undefined) await queued(() => finishAgents($, root, [e.agentId]))
    return answer
  })

  // At each prompt: any tracked agent that ended unheard (stopped, lost) is completed, and
  // the first prompt of a conversation carries the standing instruction, unseen by the user.
  on('prompt.submit', async ($, e, next) => {
    const root = tasksRoot
    if (!inGoat || root === undefined) return next(e)
    await queued(() => reconcile($, root))
    const session = await $.session.id()
    if (standingFor === session) return next(e)
    standingFor = session
    return next({ ...e, context: [...(e.context ?? []), STANDING] })
  })

  // Their rows in the transcript draw nothing: Goat's Tasks card is the list. A failed
  // call keeps its row, and ctrl+o shows every call.
  on('ui.render', { component: 'ToolUse' }, ($, e, next) => {
    if (!isTaskTool(e.props.tool) || e.props.isErrored || e.props.isExpanded) return next(e)
    const { Box } = $.ui.resolve(e)
    return <Box />
  })
  on('ui.render', { component: 'ToolResult' }, ($, e, next) => {
    if (!isTaskTool(e.props.tool) || e.props.isErrored || e.props.isExpanded) return next(e)
    const { Box } = $.ui.resolve(e)
    return <Box />
  })

  // The agent rows under the prompt: hidden, not removed. /tasks still lists and opens
  // them, and Goat's Agents card shows them.
  // With the panel off they show, except while the prompt needs their rows (ROOM).
  on('ui.render', { component: 'AgentRow' }, ($, e, next) => {
    if (e.surface !== 'terminal') return next(e)
    if (e.props.rowIds.length !== agentRows) {
      agentRows = e.props.rowIds.length
      if (!isPanelOn) fit($)
    }
    if (!isPanelOn && !isCrowded) return next(e)
    return next({ ...e, props: { ...e.props, isHidden: true } })
  })

  // Draws nothing: it only hears how much room the slot has left above the prompt.
  on('ui.render', { component: 'AbovePrompt' }, ($, e, next) => {
    if (e.surface === 'terminal' && inGoat && e.props.view.agentId === undefined) {
      room = e.props.maxRows
      if (!isPanelOn) fit($)
    }
    return next(e)
  })

  // The hint line after the mode label, without the cycle and interrupt hints. Its width
  // tells the meter how much of the row is left.
  on('ui.render', { component: 'PromptHint' }, ($, e, next) => {
    if (e.surface !== 'terminal') return next(e)
    if (e.props.hint !== lastHint) {
      lastHint = e.props.hint
      lastTidied = tidy(e.props.hint)
      const width = widthOf(lastTidied)
      if (width !== hintWidth) {
        hintWidth = width
        if (!inGoat) $.ui.invalidate('ui.render')
      }
    }
    const hint = lastTidied
    return hint === e.props.hint ? next(e) : next({ ...e, props: { ...e.props, hint } })
  })

  // Outside Goat, the usage meter at the right of the footer, before the engine's mode
  // labels: both windows when they fit, else the fuller one, else without bars, else none.
  // Inside Goat the footer has none: Goat shows the usage itself.
  on('ui.render', { component: 'SessionMode' }, async ($, e, next) => {
    if (e.surface !== 'terminal' || inGoat) return next(e)
    const all = [['5h', usage.fiveHour], ['week', usage.week]].filter((w): w is [string, Window] => w[1] !== undefined)
    if (all.length === 0) return next(e)
    const [beneath, now] = await Promise.all([next(e), $.clock.now()])
    const modes = e.props.modes.length > 0 ? widthOf(e.props.modes.join(' & ')) + 3 : 0
    const room = roomOf(e) - modes

    const drawn = all.map(([label, w]) => {
      const left = w.resetsAt === undefined ? undefined : Date.parse(w.resetsAt) - now
      const isReset = left !== undefined && left <= 0
      const percent = isReset ? 0 : w.percent
      const filled = Math.round((Math.min(Math.max(percent, 0), 100) / 100) * CELLS)
      const reset = left !== undefined && !isReset ? ` ↻ ${until(left)}` : ''
      return { label, percent, filled, used: ` ${Math.round(percent)}%`, reset }
    })
    const widthOfAll = (ws: typeof drawn, bars: boolean) =>
      ws.reduce((sum, w) => sum + widthOf(w.label + w.used + w.reset) + (bars ? 1 + CELLS : 0), (ws.length - 1) * BETWEEN.length)
    const fuller = [...drawn].sort((a, b) => b.percent - a.percent).slice(0, 1)
    const fit = [
      { ws: drawn, bars: true },
      { ws: fuller, bars: true },
      { ws: fuller, bars: false }
    ].find(({ ws, bars }) => widthOfAll(ws, bars) <= room)
    if (!fit) return beneath

    const { Box, Text } = $.ui.resolve(e)
    return (
      <Box flexDirection="row">
        {fit.ws.map((w, i) => (
          <Box flexDirection="row" key={w.label}>
            {i > 0 ? <Text dimColor>{BETWEEN}</Text> : null}
            <Text dimColor>{w.label}</Text>
            {fit.bars ? <Text color={colorFor(w.percent)}>{' ' + '━'.repeat(w.filled)}</Text> : null}
            {fit.bars ? <Text dimColor>{'─'.repeat(CELLS - w.filled)}</Text> : null}
            <Text>{w.used}</Text>
            {w.reset ? <Text dimColor>{w.reset}</Text> : null}
          </Box>
        ))}
        {e.props.modes.length > 0 ? <Text dimColor> · </Text> : null}
        {beneath}
      </Box>
    )
  })
}
