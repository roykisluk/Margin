import { expect, mock, test } from 'claude-code/testing'

// The world beneath the plugin: files in memory, a clock the test moves, a `typst watch` the test speaks for, and a
// session that records the prompts it is given.
const START = 'mcp__margin-live__margin_start', REPLY = 'mcp__margin-live__margin_reply'

function world($: any, on: any) {
  const files = new Map<string, { text: string; at: number }>()
  const clock = mock.clock(on, { now: Date.parse('2026-12-23T10:00:00Z') })
  mock.env(on, { HOME: '/h/me' })
  const w = {
    files, clock, prompts: [] as any[], toasts: [] as string[], spawned: [] as any[], ran: [] as string[][],
    refuse: false, drop: false, hold: null as null | Promise<void>, refuseCommand: false, killed: 0,
    say: (_: string) => {}, dir: '',
    put(path: string, value: unknown) {
      files.set(path, { text: typeof value === 'string' ? value : JSON.stringify(value), at: clock.now() + files.size })
    },
    mark(id: string, messages: [string, string, string?][], more = {}) {
      w.put(`${w.dir}/marks/${id}.json`, {
        id, page: 11, label: '12', click: 2, shape: 'arrow', strokes: [[{ x: 0.1, y: 0.2 }, { x: 0.8, y: 0.7 }]],
        words: 'arrow from 10%, 20% to 80%, 70%', under: 'wage = p A', pageText: 'Wages\nwage = p A',
        messages: messages.map(([id, text, at]) => ({ id, text, at: at ?? '2026-12-23T10:00:01.000Z' })), ...more,
      })
    },
    json: (path: string) => { const f = files.get(`${w.dir}/${path}`); return f && JSON.parse(f.text) },
    texts: () => w.prompts.map(p => p.text),
    async start(input = {}) {
      const r = await $.tool.call({ tool: START, main: '/repo/talk/main.typ', root: '/repo', fonts: [], inputs: [], ...input })
      w.dir = [...files.keys()].find(f => f.endsWith('/live.json'))!.replace('/live.json', '')
      return r
    },
    async good() { w.put(`${w.dir}/build.pdf`, 'PDF'); w.say('[10:00:01] compiled successfully in 2 ms\n'); await clock.settle() },
  }
  const missing = (path: string) => { throw new Error(`ENOENT ${path}`) }
  on('fs.read', (_: any, e: any) => ({ value: (files.get(e.path) ?? missing(e.path)).text }))
  on('fs.write', (_: any, e: any) => { w.put(e.path, e.text); return { value: undefined } })
  on('fs.exists', (_: any, e: any) => ({ value: files.has(e.path) }))
  on('fs.copy', (_: any, e: any) => { w.put(e.to, (files.get(e.from) ?? missing(e.from)).text); return { value: undefined } })
  on('fs.rename', (_: any, e: any) => {
    w.put(e.to, (files.get(e.from) ?? missing(e.from)).text)
    files.delete(e.from)
    return { value: undefined }
  })
  on('fs.list', (_: any, e: any) => ({
    value: [...files].filter(([p]) => p.startsWith(e.path + '/') && !p.slice(e.path.length + 1).includes('/'))
      .map(([p, f]) => ({ name: p.slice(e.path.length + 1), kind: 'file', size: f.text.length, mtimeMs: f.at, isLink: false })),
  }))
  on('process.run', (_: any, e: any) => {
    w.ran.push([...e.argv])
    const gone = e.argv[0] === 'realpath' && e.argv[1].includes('missing')
    return { value: { exitCode: gone ? 1 : 0, stdout: e.argv[0] === 'realpath' ? e.argv[1] + '\n' : '', stderr: '',
                      isStdoutTruncated: false, isStderrTruncated: false } }
  })
  on('process.spawn', async function* (_: any, e: any, next: any) {
    w.spawned.push({ argv: [...e.argv], cwd: e.cwd })
    const said: string[] = []
    let wake = () => {}
    w.say = text => { said.push(text); wake() }
    let over = false
    next.signal.addEventListener('abort', () => { over = true; wake() })
    try {
      while (!over) {
        while (said.length) yield { stream: 'stderr' as const, text: said.shift()! }
        await new Promise<void>(r => { wake = r })
      }
      return { value: { code: null, signal: 'SIGTERM' } }
    } finally { w.killed += 1 }
  })
  on('prompt.submit', async (_: any, e: any) => {
    if (w.refuse) return { drop: 'a Stop stands' }
    w.prompts.push(e)
    if (w.hold) await w.hold
    if (w.drop) { w.drop = false; return { drop: 'a Stop stands' } }
    return { text: e.text }
  })
  on('tool.register', (_: any, e: any) => ({ value: { tool: `mcp__margin-live__${e.name}` } }))
  on('command.register', (_: any, e: any) => {
    if (w.refuseCommand) throw new Error('that name is taken')
    return { value: { command: e.name } }
  })
  on('ui.toast', (_: any, e: any) => { w.toasts.push(e.text); return { value: undefined } })
  on('session.id', () => ({ value: 'session-1' }))
  on('session.cwd', () => ({ value: '/repo' }))
  on('session.start', (_: any, e: any) => ({ cwd: e.cwd }))
  on('turn.complete', (_: any, e: any) => ({ text: e.answer }))
  return w
}

const boot = ($: any) => $.session.start({ cwd: '/repo', surface: 'terminal', isInteractive: true })
const ended = ($: any, reason = 'answer', more = {}) =>
  $.turn.complete({ answer: '', durationMs: 1, isAborted: reason === 'aborted', turnId: 't', reason, ...more })
const reply = ($: any, mark: string, state: string, text: string) => $.tool.call({ tool: REPLY, mark, state, text })

test('/live asks Claude how the deck is built, and to edit nothing', async ($: any, on: any) => {
  const w = world($, on)
  await boot($)
  await $.command.run({ command: 'live', args: 'deck.typ' })
  await w.clock.advance(200)
  expect(w.prompts).toHaveLength(1)
  for (const part of ['/repo/deck.typ', 'root', 'fonts', 'inputs', 'margin_start', 'Do not edit']) expect(w.texts()[0]).toContain(part)
})

test('margin_start watches the deck outside its repository', async ($: any, on: any) => {
  const w = world($, on)
  await boot($)
  await w.start({ fonts: ['fonts'], inputs: ['handout=true'] })
  expect(w.spawned).toEqual([{
    argv: ['typst', 'watch', '--no-serve', '--root', '/repo', '--font-path', '/repo/fonts', '--input', 'handout=true',
      '/repo/talk/main.typ', `${w.dir}/build.pdf`],
    cwd: '/repo/talk',
  }])
  expect(w.dir).toMatch(/^\/h\/me\/Library\/Application Support\/Margin\/Live\/doc-[0-9a-f]{32}$/)
  expect(w.ran).toContainEqual(['mkdir', '-p', '-m', '700', w.dir])
  expect(w.json('live.json')).toMatchObject({ main: '/repo/talk/main.typ', root: '/repo', beat: '2026-12-23T10:00:00.000Z' })
  await w.clock.advance(2000)
  expect(w.json('live.json').beat).toBe('2026-12-23T10:00:02.000Z')
  expect(w.files.has(`${w.dir}/deck.pdf`)).toBe(false)
  await w.good()
  expect(w.files.get(`${w.dir}/deck.pdf`)?.text).toBe('PDF')
})

test('a main file that is not there is refused', async ($: any, on: any) => {
  const w = world($, on)
  await boot($)
  const r = await $.tool.call({ tool: START, main: 'missing.typ', root: '/repo', fonts: [], inputs: [] })
  expect(r.text).toContain('missing.typ')
  expect(w.spawned).toHaveLength(0)
})

test('a deck another session listens to is left to it', async ($: any, on: any) => {
  const w = world($, on)
  await boot($)
  await w.start()
  w.put(`${w.dir}/live.json`, { main: '/repo/talk/main.typ', root: '/repo', session: 'other', beat: '2026-12-23T10:00:00.000Z' })
  const r = await $.tool.call({ tool: START, main: '/repo/talk/main.typ', root: '/repo', fonts: [], inputs: [] })
  expect(r.text).toContain('Another session')
})

test('a new mark is sent once, and each later message once', async ($: any, on: any) => {
  const w = world($, on)
  await boot($)
  await w.start()
  w.mark('m1', [['a', 'שלום "move"\nthis']])
  await w.clock.advance(500)
  expect(w.prompts).toHaveLength(1)
  for (const part of ['m1', 'slide 12', 'page 2 of', 'arrow from 10%, 20% to 80%, 70%', 'wage = p A', 'שלום "move"\nthis',
    `${w.dir}/marks/m1.png`, `${w.dir}/marks/m1-marked.png`, 'margin_reply']) expect(w.texts()[0]).toContain(part)
  expect(w.json('replies/m1.json')).toEqual({ state: 'working', turns: [] })
  w.mark('m1', [['a', 'שלום "move"\nthis']], { page: 12 })   // moved by a rebuild: nothing new to say
  await w.clock.advance(1500)
  expect(w.prompts).toHaveLength(1)
  w.mark('m1', [['a', 'move'], ['b', 'and make it red']])
  await w.clock.advance(1000)
  expect(w.prompts).toHaveLength(2)
  // the whole mark again: after /clear or a compaction the session no longer has it
  for (const part of ['and make it red', 'The person: move', 'wage = p A', 'arrow from 10%, 20%']) expect(w.texts()[1]).toContain(part)
})

test('marks that wait together go in one prompt, in the order they were made', async ($: any, on: any) => {
  const w = world($, on)
  await boot($)
  await w.start()
  w.mark('a', [['1', 'second', '2026-12-23T10:00:02.000Z']])
  w.mark('b', [['2', 'first', '2026-12-23T10:00:01.000Z']])
  await w.clock.advance(500)
  expect(w.prompts).toHaveLength(1)
  expect(w.texts()[0].indexOf('first')).toBeLessThan(w.texts()[0].indexOf('second'))
})

test('a damaged mark waits until it is whole', async ($: any, on: any) => {
  const w = world($, on)
  await boot($)
  await w.start()
  w.put(`${w.dir}/marks/m1.json`, '{"id":')
  w.put(`${w.dir}/marks/m2.json`, '{"id":"m2"}')
  await w.clock.advance(1000)
  expect(w.prompts).toHaveLength(0)
  w.mark('m1', [['a', 'move']])
  await w.clock.advance(500)
  expect(w.prompts).toHaveLength(1)
})

test('a refused prompt is tried again and is not a failure', async ($: any, on: any) => {
  const w = world($, on)
  await boot($)
  await w.start()
  w.refuse = true
  w.mark('m1', [['a', 'move']])
  await w.clock.advance(1500)
  await ended($, 'aborted')
  expect(w.json('replies/m1.json')?.state).not.toBe('failed')
  expect(w.json('replies/m1.json')?.state).not.toBe('working')
  w.refuse = false
  await w.clock.advance(500)
  expect(w.prompts).toHaveLength(1)
  expect(w.json('replies/m1.json').state).toBe('working')
})

test('margin_reply answers the newest message sent', async ($: any, on: any) => {
  const w = world($, on)
  await boot($)
  await w.start()
  w.mark('m1', [['a', 'move']])
  await w.clock.advance(500)
  await reply($, 'm1', 'done', 'Moved.')
  expect(w.json('replies/m1.json')).toEqual({ state: 'done', turns: [{ to: 'a', text: 'Moved.' }] })
  w.mark('m1', [['a', 'move'], ['b', 'why?']])
  await w.clock.advance(500)
  await reply($, 'm1', 'answer', 'Because.')
  expect(w.json('replies/m1.json')).toEqual({ state: 'answer', turns: [{ to: 'a', text: 'Moved.' }, { to: 'b', text: 'Because.' }] })
  expect((await reply($, 'nope', 'done', 'x')).text).toContain('nope')
  expect((await reply($, 'm1', 'maybe', 'x')).text).toContain('state')
})

test('an answer goes to the message Claude has, not to one still on its way', async ($: any, on: any) => {
  const w = world($, on)
  await boot($)
  await w.start()
  w.mark('m1', [['a', 'is this right?']])
  await w.clock.advance(500)
  let enter = () => {}
  w.hold = new Promise<void>(r => { enter = r })
  w.mark('m1', [['a', 'is this right?'], ['b', 'also cut the table']])
  await w.clock.advance(500)
  await reply($, 'm1', 'answer', 'Yes.')
  expect(w.json('replies/m1.json').turns).toEqual([{ to: 'a', text: 'Yes.' }])
  enter()
  await w.clock.settle()
  await ended($, 'aborted')   // Escape: the second message was not done, and says so
  expect(w.json('replies/m1.json')).toEqual({ state: 'failed', turns: [{ to: 'a', text: 'Yes.' }, { to: 'b', text: 'Claude ended its turn without answering this mark.' }] })
})

test('a turn that ends without an answer fails the mark', async ($: any, on: any) => {
  const w = world($, on)
  await boot($)
  await w.start()
  w.mark('m1', [['a', 'move']])
  w.mark('m2', [['b', 'cut']])
  await w.clock.advance(500)
  await reply($, 'm2', 'done', 'Cut.')
  await ended($, 'answer', { agentId: 'helper' })   // a subagent's end is not the turn's
  expect(w.json('replies/m1.json').state).toBe('working')
  await ended($)
  expect(w.json('replies/m1.json')).toEqual({
    state: 'failed', turns: [{ to: 'a', text: 'Claude ended its turn without answering this mark.' }],
  })
  expect(w.json('replies/m2.json').state).toBe('done')
  await reply($, 'm1', 'done', 'Moved after all.')   // a late answer takes the failure's place
  expect(w.json('replies/m1.json')).toEqual({ state: 'done', turns: [{ to: 'a', text: 'Moved after all.' }] })
})

test('a mark that waits for the next turn does not fail with this one', async ($: any, on: any) => {
  const w = world($, on)
  await boot($)
  await w.start()
  let enter = () => {}
  w.hold = new Promise<void>(r => { enter = r })
  w.mark('m1', [['a', 'move']])
  await w.clock.advance(500)
  await ended($)
  expect(w.json('replies/m1.json')?.state).not.toBe('failed')
  enter()
  await w.clock.settle()
  await ended($)
  expect(w.json('replies/m1.json').state).toBe('failed')
})

test('marks from before are not sent, until Send Again adds a message', async ($: any, on: any) => {
  const w = world($, on)
  await boot($)
  await w.start()
  await $.command.run({ command: 'live', args: 'stop' })
  await w.clock.advance(200)
  w.prompts.length = 0
  w.mark('old', [['a', 'move']])
  await w.start()
  await w.clock.advance(1000)
  expect(w.prompts).toHaveLength(0)
  w.mark('old', [['a', 'move'], ['b', 'Send again.']])
  await w.clock.advance(500)
  expect(w.prompts).toHaveLength(1)
  expect(w.texts()[0]).toContain('move')   // this session has not seen what the mark said before
})

test('starting again in the same session loses no mark', async ($: any, on: any) => {
  const w = world($, on)
  await boot($)
  await w.start()
  w.mark('m1', [['a', 'move']])
  await w.start({ fonts: ['fonts'] })
  await w.clock.advance(500)
  expect(w.prompts).toHaveLength(1)
  expect(w.killed).toBe(1)
})

const broken = '[10:00:03] compiled with errors\n\nerror: unclosed delimiter\n  main.typ:11:4\n'

test('a build that breaks is told once, and kept until one works', async ($: any, on: any) => {
  const w = world($, on)
  await boot($)
  await w.start()
  await w.good()
  w.say(broken)
  await w.clock.advance(1000)
  expect(w.json('live.json').error).toContain('unclosed delimiter')
  expect(w.prompts).toHaveLength(0)   // nobody's edit: the person's own typing
  w.mark('m1', [['a', 'move']])
  await w.clock.advance(500)
  w.say(broken)
  await w.clock.advance(1000)
  w.say(broken.replace('10:00:03', '10:00:09'))
  await w.clock.advance(1000)
  expect(w.texts().filter(t => t.includes('unclosed delimiter'))).toHaveLength(1)
  await w.good()
  expect(w.json('live.json').error).toBeUndefined()
  w.say(broken)
  await w.clock.advance(1000)
  expect(w.texts().filter(t => t.includes('unclosed delimiter'))).toHaveLength(2)
})

test('an edit answered before its build broke is told too', async ($: any, on: any) => {
  const w = world($, on)
  await boot($)
  await w.start()
  await w.good()
  w.mark('m1', [['a', 'move']])
  await w.clock.advance(500)
  await reply($, 'm1', 'done', 'Moved.')
  w.say(broken)
  await w.clock.advance(1000)
  expect(w.texts().filter(t => t.includes('unclosed delimiter'))).toHaveLength(1)
})

test('a first build that fails is told: the root or the fonts may be wrong', async ($: any, on: any) => {
  const w = world($, on)
  await boot($)
  await w.start()
  w.say('[10:00:01] compiled with er')   // the pieces end where they like
  w.say('rors\n\nerror: file not found\n')
  await w.clock.advance(1000)
  expect(w.texts()).toHaveLength(1)
  expect(w.texts()[0]).toContain('file not found')
})

test('/live stop ends the watch and asks for the commit', async ($: any, on: any) => {
  const w = world($, on)
  await boot($)
  await w.start()
  await $.command.run({ command: 'live', args: 'stop' })
  await w.clock.advance(200)
  expect(w.killed).toBe(1)
  expect(w.json('live.json').beat).toBe('1970-01-01T00:00:00.000Z')
  expect(w.texts().at(-1)).toContain('ommit')
  w.mark('m1', [['a', 'move']])
  await w.clock.advance(5000)
  expect(w.prompts).toHaveLength(1)
  expect(w.json('live.json').beat).toBe('1970-01-01T00:00:00.000Z')
})

test('/live stop lets Claude finish the marks it has, and takes no new ones', async ($: any, on: any) => {
  const w = world($, on)
  await boot($)
  await w.start()
  w.mark('m1', [['a', 'move']])
  await w.clock.advance(500)
  const { text } = await $.command.run({ command: 'live', args: 'stop' })
  expect(text).toContain('answered')
  w.mark('m2', [['b', 'cut']])
  await w.clock.advance(2000)
  expect(w.killed).toBe(0)   // its change is still to be built
  expect(w.prompts).toHaveLength(1)
  await reply($, 'm1', 'done', 'Moved.')
  expect(w.json('replies/m1.json').state).toBe('done')
  await ended($)
  await w.clock.advance(200)
  expect(w.killed).toBe(1)
  expect(w.json('live.json').beat).toBe('1970-01-01T00:00:00.000Z')
  expect(w.texts().at(-1)).toContain('ommit')
  expect(w.json('replies/m2.json')).toBeUndefined()
})

test('/live stop twice ends it at once, and a mark Claude had fails', async ($: any, on: any) => {
  const w = world($, on)
  await boot($)
  await w.start()
  w.mark('m1', [['a', 'move']])
  await w.clock.advance(500)
  await $.command.run({ command: 'live', args: 'stop' })
  await $.command.run({ command: 'live', args: 'stop' })
  await w.clock.advance(200)
  expect(w.killed).toBe(1)
  expect(w.json('replies/m1.json').state).toBe('failed')
})

test('/live stop with a mark the session refuses ends all the same', async ($: any, on: any) => {
  const w = world($, on)
  await boot($)
  await w.start()
  let answer = () => {}
  w.hold = new Promise<void>(r => { answer = r })
  w.mark('m1', [['a', 'move']])
  await w.clock.advance(500)
  await $.command.run({ command: 'live', args: 'stop' })
  await w.clock.advance(200)
  expect(w.killed).toBe(0)
  w.drop = true
  answer()
  await w.clock.advance(200)
  expect(w.killed).toBe(1)
  expect(w.json('replies/m1.json')).toBeUndefined()   // still waiting: Send Again takes it to a later session
})

test('a refused command name leaves the tools, and says so', async ($: any, on: any) => {
  const w = world($, on)
  w.refuseCommand = true
  await boot($)
  expect(w.toasts.join()).toContain('/live')
  await w.start()
  expect(w.spawned).toHaveLength(1)
})
