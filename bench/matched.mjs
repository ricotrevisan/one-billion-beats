// One fresh protocol client process per run, invoked by matched.exs.
import assert from 'node:assert/strict'
import {once} from 'node:events'
import http from 'node:http'
import {setTimeout as sleep} from 'node:timers/promises'

const [port, engine, room, plan] = process.argv.slice(2)
assert.match(port, /^\d+$/)
assert.match(room, /^\d+$/)
assert(['dstar', 'live'].includes(engine))
const {viewers, warmup, interval_ms, offsets} = JSON.parse(plan)
const base = `http://127.0.0.1:${port}/rooms/${room}`
const now = () => Math.round(performance.now() * 1000)
const cells = Array(128).fill(false)
let revision = 0
const deadline = setTimeout(() => {
  throw Error(`${engine} room ${room} timed out at revision ${revision}`)
}, 12_000)

// Reserve one slot per expected message before sending. Timestamp complete
// messages immediately; parse and validate only after *all* have arrived.
function inbox() {
  const waiting = []
  return {
    next() {
      const {promise, resolve} = Promise.withResolvers()
      waiting.push(resolve)
      return promise
    },
    receive(body) {
      const time = now()
      assert(waiting.length, 'unexpected extra message')
      waiting.shift()({body, time})
    }
  }
}

async function open() {
  const url = engine === 'live' ? base + '?view=live' : base
  const page = await fetch(url, {redirect: 'error'})
  assert.equal(page.status, 200)
  const cookie = page.headers.get('set-cookie').split(';')[0]
  const html = await page.text()
  const csrf = html.match(/name="csrf-token"\s+content="([^"]+)"/)[1]
  return engine === 'live' ? live({url, cookie, csrf, html}) : dstar({cookie, csrf})
}

async function dstar({cookie, csrf}) {
  const [res] = await once(http.get(base + '/stream', {headers: {cookie}}), 'response')
  assert.equal(res.statusCode, 200)
  assert.match(res.headers['content-type'], /^text\/event-stream/)
  assert(!res.headers['content-encoding'])
  const messages = inbox()
  const snapshot = messages.next()
  let tail = ''
  res.setEncoding('utf8').on('data', chunk => {
    const frames = (tail + chunk).split('\n\n')
    tail = frames.pop()
    for (const frame of frames) messages.receive(frame + '\n\n')
  })
  function signals(body) {
    return JSON.parse(body.match(/^event: datastar-patch-signals\ndata: signals (.+)\n\n$/)[1])
  }
  const initial = signals((await snapshot).body)
  const {epoch} = initial
  assert(epoch)
  const empty = Object.fromEntries(cells.map((value, i) => [`c${i}`, value]))
  assert.deepEqual(initial, {...empty, epoch, count: 0, revision: 0, online: true})

  const agent = new http.Agent({keepAlive: true, maxSockets: 1})
  const headers = {cookie, 'x-csrf-token': csrf, 'content-type': 'application/json'}
  return {
    epoch,
    next: messages.next,
    edit(offset, value) {
      const body = JSON.stringify({offset, value, epoch, revision: revision - 1})
      return {
        body,
        async send() {
          const req = http.request(base + '/cells', {agent, headers, method: 'POST'})
          req.end(body)
          const [reply] = await once(req, 'response')
          reply.resume()
          await once(reply, 'end')
          const time = now()
          assert.equal(reply.statusCode, 204)
          if (revision > 1) assert(req.reusedSocket, 'cold POST connection')
          return {time, body: ''} // 204 has no body
        }
      }
    },
    check(body, offset, count) {
      assert.deepEqual(signals(body), {revision, count, [`c${offset}`]: cells[offset]})
    },
    close() { res.destroy(); agent.destroy() }
  }
}

// Pinned to the HEEx slots of Beats.Page.grid and LiveView 1.2.17.
// This grid has fixed rows and offsets: no inserts, removals or reordering.
function mergeGrid(grid, patch) {
  for (const [key, value] of Object.entries(patch)) {
    assert(Object.hasOwn(grid, key), 'unexpected grid slot ' + key)
    if (typeof value === 'object') mergeGrid(grid[key], value)
    else grid[key] = value
  }
}

function checkGrid(grid, count) {
  assert.equal(grid[8], String(count))
  assert.equal(grid[10], String(revision))
  for (const [offset, value] of cells.entries()) {
    const bank = grid[11].k[offset % 16 < 8 ? 0 : 1]
    const row = bank[1].k[Math.floor(offset / 16)]
    const button = row[1].k[offset % 8]
    assert.equal(button[0], String(offset))
    assert.equal(button[5], ` aria-checked="${value}" phx-click="set" phx-value-checked="${!value}" phx-value-offset="${offset}"`)
  }
}

async function live({url, cookie, csrf, html}) {
  const root = html.match(/<div [^>]*data-phx-session[^>]+>/)[0]
  const topic = 'lv:' + root.match(/id="([^"]+)"/)[1]
  const query = new URLSearchParams({_csrf_token: csrf, vsn: '2.0.0'})
  const ws = new WebSocket(`ws://127.0.0.1:${port}/live/websocket?${query}`, {headers: {cookie}})
  const messages = inbox()
  ws.onmessage = ({data}) => messages.receive(data)
  ws.onerror = () => { throw Error('WebSocket failed') }
  await once(ws, 'open')
  assert(!ws.extensions)
  const snapshot = messages.next()
  ws.send(JSON.stringify(['1', '1', topic, 'phx_join', {
    url, params: {_csrf_token: csrf, _mounts: 0},
    session: root.match(/data-phx-session="([^"]+)"/)[1],
    static: root.match(/data-phx-static="([^"]*)"/)[1]
  }]))
  const join = JSON.parse((await snapshot).body)
  assert.deepEqual(join.slice(0, 4), ['1', '1', topic, 'phx_reply'])
  assert.equal(join[4].status, 'ok')
  const grid = join[4].response.rendered[0]
  assert.equal(grid[6], 'Live')
  checkGrid(grid, 0)

  return {
    next: messages.next,
    edit(offset, value) {
      const ref = String(revision + 1)
      const click = {
        type: 'click', event: 'set',
        value: {offset: String(offset), checked: String(value), value: ''}
      }
      const body = JSON.stringify(['1', ref, topic, 'event', click])
      const reply = messages.next() // the writer's phx_reply precedes its diff
      return {
        body,
        send() { ws.send(body); return reply },
        checkAck(text) {
          const diff = {e: [['ack', {offset: String(offset)}]]}
          assert.deepEqual(JSON.parse(text), ['1', ref, topic, 'phx_reply', {status: 'ok', response: {diff}}])
        }
      }
    },
    check(body, _offset, count) {
      const push = JSON.parse(body)
      assert.deepEqual(push.slice(0, 4), ['1', null, topic, 'diff'])
      mergeGrid(grid, push[4][0])
      checkGrid(grid, count)
    },
    close() { ws.close() }
  }
}

const tabs = await Promise.all(Array.from({length: viewers}, open))
const [writer] = tabs
assert(tabs.every(tab => tab.epoch === writer.epoch))
const samples = []
let last = now()
for (const offset of offsets) {
  revision++
  cells[offset] = !cells[offset]
  const count = cells.filter(Boolean).length
  if (revision > 1) await sleep(Math.max(0, interval_ms - (now() - last) / 1000))
  const edit = writer.edit(offset, cells[offset])
  const pushes = tabs.map(tab => tab.next())
  const start = now()
  const [ack, ...updates] = await Promise.all([edit.send(), ...pushes])
  edit.checkAck?.(ack.body)
  updates.forEach(({body}, i) => tabs[i].check(body, offset, count))
  if (revision > warmup) {
    const all = Math.max(...updates.map(update => update.time))
    const bytes = updates.reduce((sum, {body}) => sum + Buffer.byteLength(body), 0)
    samples.push([start - last, ack.time - start, updates[0].time - start, all - start,
      Buffer.byteLength(edit.body), Buffer.byteLength(ack.body), bytes])
  }
  last = start
}
for (const tab of tabs) tab.close()
deadline.unref()
console.log(JSON.stringify({engine, room, samples}))
