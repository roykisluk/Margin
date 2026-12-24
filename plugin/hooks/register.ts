import type { EngineInterface, Register } from 'claude-code'

// The Claude Code half of Margin's live slides. It shares a folder of small files with the app (app/Core's Live.swift has
// their formats): it runs `typst watch`, sends each new mark to this session as a prompt, and writes Claude's answers.

type Message = { id: string; text: string; at: string }
type Mark = {
  id: string; page: number; label: string; click: number; words: string; under: string; pageText: string
  messages: Message[]; cleared?: boolean
}
type Reply = { state: 'working' | 'done' | 'answer' | 'failed'; turns: { to: string; text: string }[] }
type Live = {
  dir: string; main: string; root: string; session: string
  seen: Set<string>            // the messages that need no sending: sent, or there before this session began
  read: Map<string, string>    // a mark file's name to its size and time when it was last read well
  newest: Map<string, string>  // a mark Claude has had, to the last message of it that reached Claude
  sending: Map<string, string> // the same for a prompt that has not entered a turn yet
  open: Set<string>            // the ones Claude has now and has not answered
  answered: number             // when it last answered one: its edit may still be building
  looking: boolean
  stopping: boolean            // /live stop was typed: no new marks, and the end comes with the last answer
  watch?: AsyncGenerator<{ text: string }, unknown>
  built: boolean               // a build has worked
  error?: string
  toldError?: string
}

const START = 'margin_start', REPLY = 'margin_reply'
const UNANSWERED = 'Claude ended its turn without answering this mark.'
let live: Live | null = null
let saving: Promise<unknown> = Promise.resolve()

const folder = (path: string) => path.slice(0, path.lastIndexOf('/')) || '/'
const iso = (ms: number) => new Date(ms).toISOString()
const words = (e: unknown) => (e instanceof Error ? e.message : String(e))

/** `documentID` in MarginCore: the name both sides give the deck's folder. */
async function documentID(path: string) {
  const hash = new Uint8Array(await crypto.subtle.digest('SHA-256', new TextEncoder().encode(path)))
  return 'doc-' + [...hash.slice(0, 16)].map(b => b.toString(16).padStart(2, '0')).join('')
}

/** One write at a time, each put in place whole: Margin reads these files whenever it likes. */
function save($: EngineInterface, path: string, value: unknown) {
  const next = saving.then(async () => {
    await $.fs.write(`${path}.tmp`, JSON.stringify(value))
    await $.fs.rename(`${path}.tmp`, path)
  })
  saving = next.catch(() => {})
  return next
}

async function load<T>($: EngineInterface, path: string): Promise<T | undefined> {
  try { return JSON.parse(await $.fs.read(path)) as T } catch { return undefined }
}

async function saveInfo($: EngineInterface, l: Live, beat?: number) {
  if (beat === undefined && live !== l) return   // stopped meanwhile
  await save($, `${l.dir}/live.json`, { main: l.main, root: l.root, session: l.session, beat: iso(beat ?? await $.clock.now()), error: l.error })
}

function isMark(m: any): m is Mark {
  return !!m && typeof m.id === 'string' && typeof m.words === 'string' && Array.isArray(m.messages) &&
    m.messages.every((x: any) => typeof x?.id === 'string' && typeof x.text === 'string' && typeof x.at === 'string')
}

/** The marks whose files changed since they were last read. A damaged one is read again at the next look. */
async function changed($: EngineInterface, l: Live): Promise<{ mark: Mark; done: () => void }[]> {
  const files = await $.fs.list(`${l.dir}/marks`).catch(() => [])
  const out: { mark: Mark; done: () => void }[] = []
  for (const f of files) {
    const stamp = `${f.size} ${f.mtimeMs}`
    if (!f.name.endsWith('.json') || l.read.get(f.name) === stamp) continue
    const mark = await load<Mark>($, `${l.dir}/marks/${f.name}`)
    if (isMark(mark) && `${mark.id}.json` === f.name) out.push({ mark, done: () => l.read.set(f.name, stamp) })
  }
  return out
}

function describe(l: Live, m: Mark, thread: Reply['turns']) {
  const say = (x: Message) => {
    const answer = thread.find(t => t.to === x.id)?.text
    return (x.text.trim() ? `The person: ${x.text}` : 'The person wrote no note: the shape says it.') + (answer ? `\nYou: ${answer}` : '')
  }
  return [
    `Mark ${m.id}, on slide ${m.label}, page ${m.click} of that slide (page ${m.page + 1} of the PDF)`,
    `Shape: ${m.words}`,
    `Text under it: ${m.under.trim() || '(none)'}`,
    ...m.messages.map(say),
    `Pictures: ${l.dir}/marks/${m.id}.png (the page), ${l.dir}/marks/${m.id}-marked.png (the page with the mark)`,
    `The page's text:\n${m.pageText.slice(0, 3000)}`,
  ].join('\n')
}

/** One look at the folder: every message not sent yet goes to Claude, all in one prompt. */
async function look($: EngineInterface, l: Live) {
  if (l.looking) return
  l.looking = true
  try {
    const found = await changed($, l)
    const fresh = found.filter(({ mark }) => !mark.cleared && mark.messages.some(x => !l.seen.has(x.id)))
    for (const f of found) if (!fresh.includes(f)) f.done()
    if (!fresh.length || live !== l) return
    const first = (m: Mark) => m.messages.find(x => !l.seen.has(x.id))!.at
    fresh.sort((a, b) => first(a.mark).localeCompare(first(b.mark)))

    const parts: string[] = []
    for (const { mark } of fresh) {
      const r = await load<Reply>($, `${l.dir}/replies/${mark.id}.json`)
      parts.push(describe(l, mark, r?.turns ?? []))
    }
    l.sending = new Map(fresh.map(({ mark }) => [mark.id, mark.messages.at(-1)!.id]))   // Claude may answer before the call returns
    const sent = await $.prompt.submit({ text: `Marks I made in Margin on the live deck ${l.main}:\n\n${parts.join('\n\n')}\n\n` + RULES, asUser: true, wait: false })
      .catch(e => ({ drop: words(e) }))
    const last = l.sending
    l.sending = new Map()
    if (sent.drop !== undefined) return   // not taken now: the next look tries again
    for (const [mark, to] of last) l.newest.set(mark, to)
    for (const f of fresh) {
      f.done()
      for (const x of f.mark.messages) l.seen.add(x.id)
      const path = `${l.dir}/replies/${f.mark.id}.json`, r = await load<Reply>($, path)
      if (r?.turns.some(t => t.to === l.newest.get(f.mark.id))) continue   // answered already
      l.open.add(f.mark.id)
      await save($, path, { state: 'working', turns: r?.turns ?? [] })
    }
  } finally {
    l.looking = false
    await finish($, l)
  }
}

const RULES = `For each mark: change the Typst source as it asks, then call ${REPLY} with its id. The deck rebuilds by itself. \
A mark that only asks something, or asks for advice, changes nothing: answer it with state "answer". If you can't tell what a \
mark means, ask with state "answer" and change nothing; if you can't do it, say why with state "failed". Keep the text short: \
it shows in a small bubble at the mark. Do not commit.`

/** A command's hook may not submit a prompt itself: its own turn would wait on it. */
function askSoon($: EngineInterface, text: string) {
  $.clock.after(100, () => {
    void $.prompt.submit({ text, asUser: true, wait: false })
      .then(sent => { if (sent.drop !== undefined) $.ui.toast(`Margin: ${sent.drop}`) })
      .catch(e => $.ui.toast(`Margin: ${words(e)}`))
  })
}

async function answer($: EngineInterface, l: Live, mark: string, state: Reply['state'], text: string) {
  // while Claude has the mark open, the answer is to what it has, not to a message still on its way
  const to = (l.open.has(mark) ? undefined : l.sending.get(mark)) ?? l.newest.get(mark)!, path = `${l.dir}/replies/${mark}.json`
  l.open.delete(mark)
  const r = await load<Reply>($, path)
  await save($, path, { state, turns: [...(r?.turns ?? []).filter(t => t.to !== to), { to, text }] })
}

/** What typst says, piece by piece. The PDF is copied into place after a build that worked, so Margin never reads half of one. */
async function follow($: EngineInterface, l: Live, argv: string[]) {
  const watch = $.process.spawn({ argv, cwd: folder(l.main) })
  l.watch = watch
  let said = '', quiet = { cancel() {} }
  try {
    for await (const { text } of watch) {
      said += text
      const at = said.lastIndexOf('] compiled ')
      if (at < said.lastIndexOf('] compiling')) { quiet.cancel(); said = said.slice(said.lastIndexOf('] compiling')); continue }
      const status = /^\] compiled (successfully|with warnings|with errors)/.exec(said.slice(at))?.[1]
      if (at < 0 || !status) continue
      quiet.cancel()
      if (status === 'with errors') {   // the errors come after this line, in pieces: once it is quiet they are all here
        said = said.slice(at)
        quiet = $.clock.after(300, () => { void broke($, l, said.split('\n').slice(1).join('\n').trim()).catch(() => {}) })
      } else {
        said = ''
        await $.fs.copy(`${l.dir}/build.pdf`, `${l.dir}/deck.pdf.tmp`)
        await $.fs.rename(`${l.dir}/deck.pdf.tmp`, `${l.dir}/deck.pdf`)
        l.built = true
        l.error = l.toldError = undefined
        await saveInfo($, l)
      }
    }
    if (l.watch === watch) await broke($, l, 'typst watch ended.')
  } catch (e) {
    if (l.watch === watch) await broke($, l, `typst watch stopped: ${words(e)}`)
  }
}

/** Claude is told when it may be its doing: a mark is open or just answered, or the deck has never built. */
async function broke($: EngineInterface, l: Live, error: string) {
  if (live !== l) return
  l.error = error
  await saveInfo($, l)
  const mine = l.open.size > 0 || !l.built || (await $.clock.now()) - l.answered < 20_000
  if (!mine || l.toldError === error) return
  l.toldError = error
  const hint = l.built ? 'Repair it, whichever edit broke it.' : `It has not built yet: the root, fonts or inputs given to ${START} may be wrong.`
  const sent = await $.prompt.submit({ text: `The live deck ${l.main} does not build. ${hint}\n\n${error.slice(0, 4000)}`, asUser: true, wait: false })
    .catch(e => ({ drop: words(e) }))
  if (sent.drop !== undefined) l.toldError = undefined
}

function stop($: EngineInterface) {
  const l = live
  live = null
  if (!l) return
  const watch = l.watch
  l.watch = undefined
  void watch?.return(undefined).catch(() => {})
  return l
}

/** Ends live mode once /live stop was typed and Claude has no mark left: until then its changes are still built and shown. */
async function finish($: EngineInterface, l: Live) {
  if (live !== l || !l.stopping || l.open.size || l.sending.size) return
  stop($)
  await saveInfo($, l, 0)
  askSoon($, `Live mode on ${l.main} has ended. Commit the deck's changes as this repository's rules say, if there are any.`)
}

async function start($: EngineInterface, input: { main: string; root: string; fonts?: string[]; inputs?: string[] }) {
  const cwd = await $.session.cwd(), full = (p: string) => (p.startsWith('/') ? p : `${cwd}/${p}`)
  const found = await $.process.run(['realpath', full(input.main)])
  const main = found.stdout.trim()
  if (found.exitCode !== 0 || !main) return { deny: `There is no file ${full(input.main)}.` }
  const root = (await $.process.run(['realpath', full(input.root)])).stdout.trim() || full(input.root)
  const dir = `${await $.env.get('HOME')}/Library/Application Support/Margin/Live/${await documentID(main)}`
  const session = await $.session.id(), now = await $.clock.now()
  const there = await load<{ session: string; beat: string }>($, `${dir}/live.json`)
  if (there && there.session !== session && now - Date.parse(there.beat) < 6000) {
    return { deny: 'Another session listens to this deck. End it there with /live stop, or wait a few seconds if it has just closed.' }
  }
  const last = stop($)
  if (last && last.dir !== dir) await saveInfo($, last, 0)
  // what is waiting in a folder this session did not listen to is not sent by itself
  const again = last?.dir === dir ? last : undefined
  const l: Live = {
    dir, main, root, session, seen: new Set(), read: new Map(), newest: new Map(), sending: new Map(), open: new Set(), answered: 0,
    ...again, looking: false, stopping: false, watch: undefined, built: false, error: undefined, toldError: undefined,
  }
  await $.process.run(['mkdir', '-p', '-m', '700', dir])
  if (!again) for (const { mark, done } of await changed($, l)) { mark.messages.forEach(x => l.seen.add(x.id)); done() }
  live = l
  await saveInfo($, l)
  void follow($, l, ['typst', 'watch', '--no-serve', '--root', root, ...(input.fonts ?? []).flatMap(f => ['--font-path', full(f)]),
    ...(input.inputs ?? []).flatMap(i => ['--input', i]), main, `${dir}/build.pdf`]).catch(() => {})
  return { result: 'The deck is live. Margin lists it first under Edit a Document. Marks come here as prompts, and so does a build that fails.' }
}

export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    await $.tool.register({
      name: START, isDeferred: false,
      description: 'Starts live mode for a Typst deck shown in Margin: rebuilds it as its source changes and brings the marks made on it here. Only when /live asks for it.',
      inputSchema: {
        type: 'object', required: ['main', 'root'],
        properties: {
          main: { type: 'string', description: "The deck's main .typ file, as an absolute path" },
          root: { type: 'string', description: "Typst's --root, as an absolute path" },
          fonts: { type: 'array', items: { type: 'string' }, description: 'Each --font-path, as an absolute path' },
          inputs: { type: 'array', items: { type: 'string' }, description: 'Each --input, as key=value' },
        },
      },
    })
    await $.tool.register({
      name: REPLY, isDeferred: false,
      description: 'Answers a mark made in Margin on a live deck. Call it once for each mark, after its change is in the source.',
      inputSchema: {
        type: 'object', required: ['mark', 'state', 'text'],
        properties: {
          mark: { type: 'string', description: "The mark's id" },
          state: { type: 'string', enum: ['done', 'answer', 'failed'], description: 'done: changed. answer: an answer or a question, nothing changed. failed: could not' },
          text: { type: 'string', description: 'What changed, the answer, or why not. One or two sentences.' },
        },
      },
    })
    try {
      await $.command.register({ name: 'live', description: 'Mark a Typst deck in Margin and have it changed here', argumentHint: '<main.typ> | stop' })
    } catch (err) { $.ui.toast(`Margin: the command /live was refused (${words(err)}). Ask Claude to call ${START} instead.`) }
    $.clock.every(500, () => { if (live && !live.stopping) void look($, live).catch(() => {}) })
    $.clock.every(2000, () => { if (live) void saveInfo($, live).catch(() => {}) })
    return next(e)
  })

  on('command.run', { command: 'live' }, async ($, e) => {
    const arg = e.args.trim()
    if (!arg) return { text: 'Usage: /live <main.typ> to start, /live stop to end.' }
    if (arg === 'stop') {
      const l = live
      if (!l) return { text: 'No deck is live.' }
      if (l.stopping) {   // asked twice: now
        l.sending.clear()
        for (const mark of [...l.open]) await answer($, l, mark, 'failed', UNANSWERED)
      }
      l.stopping = true
      await finish($, l)
      return { text: live ? 'Live mode ends when Claude has answered the marks it has. /live stop again ends it now.' : 'Live mode ended.' }
    }
    const main = arg.startsWith('/') || arg.startsWith('~') ? arg : `${await $.session.cwd()}/${arg}`
    askSoon($, `Start live mode for the Typst deck ${main}. Find how it is built (a comment at its top, the repository's notes, a Makefile or a script): \
the root, the fonts folders and the inputs of its own build command. Then call ${START} with them. Do not edit anything.`)
    return { text: `Making ${main} live…` }
  })

  on('tool.run', { tool: 'mcp__margin-live__margin_start' }, async ($, e) => start($, e as any))

  on('tool.run', { tool: 'mcp__margin-live__margin_reply' }, async ($, e) => {
    const { mark, state, text } = e as any
    if (!live) return { deny: 'No deck is live.' }
    if (!live.newest.has(mark) && !live.sending.has(mark)) return { deny: `No mark ${mark} was sent to this session.` }
    if (!['done', 'answer', 'failed'].includes(state)) return { deny: 'state is done, answer or failed.' }
    await answer($, live, mark, state, String(text))
    live.answered = await $.clock.now()
    return { result: 'Shown at the mark.' }
  })

  on('turn.complete', async ($, e, next) => {
    const l = live
    if (l && e.agentId === undefined) {
      for (const mark of [...l.open]) await answer($, l, mark, 'failed', UNANSWERED)
      await finish($, l)
    }
    return next(e)
  })
}
