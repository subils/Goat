import type { EngineInterface } from 'claude-code'

// Goat's own task tools, for sessions inside Goat. Claude Code's built-in task tools
// (TaskCreate and the rest, on with CLAUDE_CODE_ENABLE_TODO_TOOLS=1) draw a checklist in
// the terminal that no mod can hide; Goat's Tasks card shows the list instead. These
// tools keep the same list in the same files the built-ins write, which the card reads:
// `~/.claude/tasks/<session>/<id>.json`, one task per file,
// `{ id, subject, description, activeForm?, status, owner?, blocks, blockedBy, metadata? }`.

export type Task = {
  id: string
  subject: string
  description: string
  activeForm?: string
  status: 'pending' | 'in_progress' | 'completed'
  owner?: string
  blocks: string[]
  blockedBy: string[]
  metadata?: Record<string, unknown>
}

export const TASK_TOOLS = ['TaskCreate', 'TaskUpdate', 'TaskList', 'TaskGet'] as const
export type TaskTool = typeof TASK_TOOLS[number]

/** The standing instruction each Goat conversation carries (beside its first prompt). */
export const STANDING = `Goat task list. The user follows your work in Goat's Tasks panel, fed only by TaskCreate/TaskUpdate. Keep it true at every moment:
- Any request that takes more than one step becomes task(s) before you start.
- Background agents are added to the list by Goat on their own, in_progress until they report: don't create tasks for them, but keep your own tasks for the work around them current.
- Mark a task in_progress the moment you start it and completed the moment it is done; delete tasks that no longer apply.
- Before ending a turn, check that no task is stale: nothing in_progress that nobody is working on, nothing done that is still open.`

const WHEN = `## When to use it

Use the task list proactively, as your working plan, whenever:
- the work needs more than one step, or careful planning;
- the user asks for a todo list or gives you several things to do (numbered or comma-separated);
- new instructions arrive: capture them as tasks right away;
- you start a task: mark it in_progress before beginning;
- you finish a task: mark it completed at once and add follow-up tasks you discovered.

Skip it for a single, trivial or purely conversational request.

The user follows this list in Goat's Tasks panel beside the terminal, and it is the only place they see your plan: a stale task misleads them. Keep subjects short and accurate, and don't repeat the list in your replies.`

export const SPECS: Record<TaskTool, { description: string; inputSchema: Record<string, unknown>; isReadOnly?: true }> = {
  TaskCreate: {
    description: `Create a task in the session's task list, to plan and track multi-step work and show the user your progress.

${WHEN}

## Fields
- subject: a brief title in imperative form ("Fix the login redirect").
- description: what needs to be done, with enough detail to pick it up later.
- activeForm: present continuous form shown while it is in_progress ("Fixing the login redirect").

Tasks start as pending. Create all the steps you can foresee, then mark the first in_progress with TaskUpdate. Use TaskUpdate's addBlockedBy for dependencies.`,
    inputSchema: {
      type: 'object',
      properties: {
        subject: { type: 'string', description: 'A brief title for the task' },
        description: { type: 'string', description: 'What needs to be done' },
        activeForm: { type: 'string', description: 'Present continuous form shown while in_progress (e.g., "Running tests")' },
        metadata: { type: 'object', description: 'Arbitrary metadata to attach to the task' }
      },
      required: ['subject', 'description'],
      additionalProperties: false
    }
  },
  TaskUpdate: {
    description: `Update a task in the session's task list: its status, details or dependencies.

## Status workflow
pending → in_progress → completed. Use "deleted" to remove a task that is no longer relevant or was created in error.
- Mark a task in_progress BEFORE you start working on it.
- Mark it completed as soon as it is FULLY done; never batch several completions.
- Background agents get their own task automatically (in_progress until they report); leave those to Goat.
- Before ending your turn, leave no stale task: nothing in_progress that nobody is working on.
- Never mark completed if tests are failing, the implementation is partial, or errors are unresolved: keep it in_progress and create a task for what blocks you.
- After completing a task, call TaskList to pick the next one (lowest id first among unblocked pending tasks).

## Fields you can update
status, subject, description, activeForm, owner, metadata (keys set to null are removed), addBlocks (ids this task blocks), addBlockedBy (ids that must be completed first).`,
    inputSchema: {
      type: 'object',
      properties: {
        taskId: { type: 'string', description: 'The ID of the task to update' },
        status: { type: 'string', enum: ['pending', 'in_progress', 'completed', 'deleted'], description: 'New status for the task' },
        subject: { type: 'string', description: 'New subject for the task' },
        description: { type: 'string', description: 'New description for the task' },
        activeForm: { type: 'string', description: 'Present continuous form shown while in_progress (e.g., "Running tests")' },
        owner: { type: 'string', description: 'New owner for the task (agent name)' },
        addBlocks: { type: 'array', items: { type: 'string' }, description: 'Task IDs that this task blocks' },
        addBlockedBy: { type: 'array', items: { type: 'string' }, description: 'Task IDs that block this task' },
        metadata: { type: 'object', description: 'Metadata keys to merge into the task. Set a key to null to delete it.' }
      },
      required: ['taskId'],
      additionalProperties: false
    }
  },
  TaskList: {
    description: `List all tasks in the session's task list: id, subject, status, owner and open blockers.

Use it after completing a task to find the next one (prefer the lowest id among pending, unowned, unblocked tasks), to check overall progress, or to find blocked tasks. Use TaskGet for one task's full description.`,
    inputSchema: { type: 'object', properties: {}, additionalProperties: false },
    isReadOnly: true
  },
  TaskGet: {
    description: `Get one task from the session's task list with its full description, status and dependencies. Use it before starting a task whose description you have not read, such as one another agent created.`,
    inputSchema: {
      type: 'object',
      properties: { taskId: { type: 'string', description: 'The ID of the task to retrieve' } },
      required: ['taskId'],
      additionalProperties: false
    },
    isReadOnly: true
  }
}

type Reply = { text: string; isError?: true }

const isId = (id: unknown): id is string => typeof id === 'string' && /^[0-9]+$/.test(id)
const strings = (value: unknown) => (Array.isArray(value) ? value.filter((v): v is string => typeof v === 'string') : [])

/** The session's task folder: `<home>/.claude/tasks/<session>`, or GOAT_TASKS_DIR/<session>. */
async function folderOf ($: EngineInterface, root: string) {
  return `${root}/${await $.session.id()}`
}

async function readTask ($: EngineInterface, folder: string, id: string): Promise<Task | undefined> {
  try {
    return JSON.parse(await $.fs.read(`${folder}/${id}.json`)) as Task
  } catch {
    return undefined
  }
}

async function readAll ($: EngineInterface, folder: string): Promise<Task[]> {
  let names: string[] = []
  try {
    names = (await $.fs.list(folder)).map(entry => entry.name).filter(name => /^[0-9]+\.json$/.test(name))
  } catch {
    return []
  }
  const tasks = await Promise.all(names.map(name => readTask($, folder, name.slice(0, -5))))
  return tasks.filter((task): task is Task => task !== undefined).sort((a, b) => Number(a.id) - Number(b.id))
}

/** Writes a task whole: a temp file renamed over it, so a reader never sees half of it. */
async function writeTask ($: EngineInterface, folder: string, task: Task) {
  const temp = `${folder}/.${task.id}.json.${Math.random().toString(36).slice(2, 8)}`
  await $.fs.write(temp, JSON.stringify(task, null, 2))
  await $.fs.rename(temp, `${folder}/${task.id}.json`)
}

/** The next id: one past the highest ever given in this folder (`.highwatermark`) or on disk. */
async function nextId ($: EngineInterface, folder: string, tasks: Task[]) {
  let mark = 0
  try {
    mark = Number((await $.fs.read(`${folder}/.highwatermark`)).trim()) || 0
  } catch {}
  const id = Math.max(mark, ...tasks.map(task => Number(task.id))) + 1
  await $.fs.write(`${folder}/.highwatermark`, String(id))
  return String(id)
}

function line (task: Task, tasks: Task[]) {
  const open = task.blockedBy.filter(id => tasks.find(t => t.id === id)?.status !== 'completed' && tasks.some(t => t.id === id))
  return `#${task.id} [${task.status}] ${task.subject}${task.owner ? ` (owner: ${task.owner})` : ''}${open.length > 0 ? ` (blocked by ${open.map(id => `#${id}`).join(', ')})` : ''}`
}

/** The session's tasks, read whole; none when the folder is missing. */
export async function listTasks ($: EngineInterface, root: string) {
  return readAll($, await folderOf($, root))
}

/** Adds a background agent's task, in_progress, keyed by its id in `metadata.goatAgentId`. */
export async function trackAgent ($: EngineInterface, root: string, agentId: string, description: string, prompt: string) {
  const folder = await folderOf($, root)
  const tasks = await readAll($, folder)
  if (tasks.some(task => task.metadata?.goatAgentId === agentId)) return
  const subject = description.trim() || 'Background agent'
  await writeTask($, folder, {
    id: await nextId($, folder, tasks),
    subject,
    description: prompt.length > 500 ? `${prompt.slice(0, 500)}…` : prompt,
    activeForm: `Agent: ${subject}`,
    status: 'in_progress',
    blocks: [],
    blockedBy: [],
    metadata: { goatAgentId: agentId }
  })
}

/** Completes the tasks of the agents given, when still open. */
export async function finishAgents ($: EngineInterface, root: string, agentIds: readonly string[]) {
  const folder = await folderOf($, root)
  for (const task of await readAll($, folder)) {
    const id = task.metadata?.goatAgentId
    if (typeof id === 'string' && agentIds.includes(id) && task.status !== 'completed') {
      await writeTask($, folder, { ...task, status: 'completed' })
    }
  }
}

/** Runs one call of a task tool against the folder under `root`. */
export async function runTaskTool ($: EngineInterface, root: string, tool: TaskTool, input: Record<string, unknown>): Promise<Reply> {
  const folder = await folderOf($, root)
  if (tool === 'TaskList') {
    const tasks = await readAll($, folder)
    if (tasks.length === 0) return { text: 'No tasks found' }
    return { text: tasks.map(task => line(task, tasks)).join('\n') }
  }
  if (tool === 'TaskGet') {
    if (!isId(input.taskId)) return { text: 'taskId is required', isError: true }
    const task = await readTask($, folder, input.taskId)
    if (!task) return { text: `Task #${input.taskId} not found`, isError: true }
    const tasks = await readAll($, folder)
    return {
      text: [
        line(task, tasks),
        task.activeForm ? `Active form: ${task.activeForm}` : '',
        task.blocks.length > 0 ? `Blocks: ${task.blocks.map(id => `#${id}`).join(', ')}` : '',
        task.blockedBy.length > 0 ? `Blocked by: ${task.blockedBy.map(id => `#${id}`).join(', ')}` : '',
        '',
        task.description
      ].filter((part, i) => part !== '' || i === 4).join('\n')
    }
  }
  if (tool === 'TaskCreate') {
    const subject = typeof input.subject === 'string' ? input.subject.trim() : ''
    if (subject === '') return { text: 'subject is required', isError: true }
    const tasks = await readAll($, folder)
    const task: Task = {
      id: await nextId($, folder, tasks),
      subject,
      description: typeof input.description === 'string' ? input.description : '',
      ...(typeof input.activeForm === 'string' && input.activeForm !== '' ? { activeForm: input.activeForm } : {}),
      status: 'pending',
      blocks: [],
      blockedBy: [],
      ...(input.metadata && typeof input.metadata === 'object' ? { metadata: input.metadata as Record<string, unknown> } : {})
    }
    await writeTask($, folder, task)
    return { text: `Task #${task.id} created successfully: ${task.subject}` }
  }

  // TaskUpdate
  if (!isId(input.taskId)) return { text: 'taskId is required', isError: true }
  const task = await readTask($, folder, input.taskId)
  if (!task) return { text: `Task #${input.taskId} not found`, isError: true }
  if (input.status === 'deleted') {
    await $.fs.remove(`${folder}/${task.id}.json`)
    for (const other of await readAll($, folder)) {
      if (other.blocks.includes(task.id) || other.blockedBy.includes(task.id)) {
        await writeTask($, folder, { ...other, blocks: other.blocks.filter(id => id !== task.id), blockedBy: other.blockedBy.filter(id => id !== task.id) })
      }
    }
    return { text: `Task #${task.id} deleted` }
  }
  const changed: string[] = []
  const next: Task = { ...task, blocks: [...task.blocks], blockedBy: [...task.blockedBy] }
  if (input.status === 'pending' || input.status === 'in_progress' || input.status === 'completed') {
    next.status = input.status
    changed.push('status')
  }
  for (const key of ['subject', 'description', 'activeForm', 'owner'] as const) {
    if (typeof input[key] === 'string') {
      next[key] = input[key] as string
      changed.push(key)
    }
  }
  if (input.metadata && typeof input.metadata === 'object') {
    const merged: Record<string, unknown> = { ...(next.metadata ?? {}) }
    for (const [key, value] of Object.entries(input.metadata as Record<string, unknown>)) {
      if (value === null) delete merged[key]
      else merged[key] = value
    }
    next.metadata = merged
    changed.push('metadata')
  }
  // Dependencies are kept on both tasks, as the built-ins keep them.
  const links: { other: string; side: 'blocks' | 'blockedBy' }[] = [
    ...strings(input.addBlocks).filter(isId).map(other => ({ other, side: 'blocks' as const })),
    ...strings(input.addBlockedBy).filter(isId).map(other => ({ other, side: 'blockedBy' as const }))
  ]
  for (const { other, side } of links) {
    if (other === task.id) continue
    const peer = await readTask($, folder, other)
    if (!peer) return { text: `Task #${other} not found`, isError: true }
    if (!next[side].includes(other)) next[side].push(other)
    const back = side === 'blocks' ? 'blockedBy' : 'blocks'
    if (!peer[back].includes(task.id)) await writeTask($, folder, { ...peer, [back]: [...peer[back], task.id] })
    if (!changed.includes(side)) changed.push(side)
  }
  await writeTask($, folder, next)
  return { text: changed.length > 0 ? `Updated task #${task.id} ${changed.join(', ')}` : `Task #${task.id} unchanged` }
}
