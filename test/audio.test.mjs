import test from 'node:test'
import assert from 'node:assert/strict'
import { createPlayer } from '../priv/static/audio.mjs'

function setup(...offsets) {
  const notes = new Set(offsets)
  const steps = [], errors = [], contexts = []
  const timers = new Set(), timeouts = new Set()
  const host = {
    setInterval(fn) { timers.add(fn); return fn },
    clearInterval(fn) { timers.delete(fn) },
    setTimeout(fn) { timeouts.add(fn); return fn },
    clearTimeout(fn) { timeouts.delete(fn) },
    AudioContext: class {
      currentTime = 0
      sampleRate = 44100
      buffers = []
      hits = []
      constructor() { contexts.push(this) }
      async resume() { this.state = 'running' }
      async close() { this.state = 'closed' }
      createBuffer(channels, length) {
        const data = new Float32Array(length)
        const buffer = {getChannelData: () => data}
        this.buffers.push(buffer)
        return buffer
      }
      createGain() {
        this.gain = {setTargetAtTime(value) { this.value = value }}
        return {gain: this.gain, connect() {}, disconnect() {}}
      }
      createBufferSource() {
        const source = {
          connect() {},
          start(when) { this.when = Math.round(when * 1000) },
          stop() { this.stopped = true },
          disconnect() { this.disconnected = true }
        }
        this.hits.push(source)
        return source
      }
    }
  }
  const player = createPlayer({
    host,
    read: offset => notes.has(offset),
    onStep: step => steps.push(step),
    onError: message => errors.push(message)
  })
  function tick(ms) {
    contexts.at(-1).currentTime = ms / 1000
    for (const timer of timers) timer()
  }
  return {player, host, contexts, notes, steps, errors, timers, timeouts, tick}
}

test('maps all eight rows, advances every 125 ms and wraps at two seconds', async () => {
  const {player, contexts, steps, tick} = setup(0, 17, 34, 51, 68, 85, 102, 127)
  assert.equal(contexts.length, 0)
  await player.play()
  const {hits, buffers} = contexts[0]
  assert.deepEqual(steps, []) // first note queued but not playing yet
  for (let ms = 20; ms <= 2040; ms += 20) tick(ms)
  assert.deepEqual(steps, Array.from({length: 17}, (_, i) => i % 16))
  assert.deepEqual(hits.map(hit => hit.when), [20, 145, 270, 395, 520, 645, 770, 1895, 2020])
  assert.deepEqual(hits.map(hit => buffers.indexOf(hit.buffer)), [0, 1, 2, 3, 4, 5, 6, 7, 0])
  for (const buffer of buffers) {
    const samples = buffer.getChannelData(0)
    assert.ok(samples.every(Number.isFinite))
    assert.ok(samples.some(x => Math.abs(x) > 0.01))
  }
})

test('committed changes affect the next unscheduled occurrence, not queued notes', async () => {
  const {player, contexts, notes, tick, steps} = setup()
  await player.play()
  const {hits, buffers} = contexts[0]
  tick(60)
  notes.add(17)
  tick(80)
  assert.deepEqual(steps, [0])
  assert.equal(hits[0].when, 145)
  assert.equal(hits[0].buffer, buffers[1])
  notes.delete(17)
  notes.add(1)
  tick(145)
  assert.deepEqual(steps, [0, 1])
  for (let ms = 160; ms <= 2160; ms += 20) tick(ms)
  assert.equal(hits[0].stopped, undefined)
  assert.equal(hits.length, 2)
  assert.equal(hits[1].when, 2145)
  assert.equal(hits[1].buffer, buffers[0])
})

test('after a stalled timer the audio clock still sets the bar; no backlog', async () => {
  const {player, contexts, tick, steps} = setup(0, 1, 2, 3, 4)
  await player.play()
  tick(8440)
  assert.deepEqual(steps, [3])
  assert.deepEqual(contexts[0].hits.map(hit => hit.when), [20, 8520])
})

test('one scheduler; volume persists; stop releases playing and queued notes', async () => {
  const {player, timers, contexts, steps, tick} = setup(0, 16, 1)
  player.setVolume(0.5)
  await player.play()
  await player.play()
  assert.equal(timers.size, 1)
  assert.equal(contexts.length, 1)
  const {hits, gain} = contexts[0]
  assert.equal(gain.value, 0.5)
  player.setVolume(0)
  assert.equal(gain.value, 0)
  tick(100)
  assert.equal(hits.length, 3)
  hits[0].onended()
  player.stop()
  player.stop()
  assert.ok(hits.every(source => source.disconnected))
  assert.ok(hits[1].stopped && hits[2].stopped)
  assert.equal(contexts[0].state, 'closed')
  assert.equal(timers.size, 0)
  assert.deepEqual(steps, [0, -1])
  await player.play()
  assert.equal(contexts[1].gain.value, 0)
  assert.equal(timers.size, 1)
  player.dispose()
  await player.play()
  assert.equal(contexts.length, 2)
  assert.equal(contexts[1].state, 'closed')
  assert.equal(timers.size, 0)
})

test('missing Web Audio reports an error without starting a timer', async () => {
  const {player, host, errors, timers} = setup()
  delete host.AudioContext
  assert.equal(await player.play(), false)
  assert.match(errors[0], /Web Audio/)
  assert.equal(timers.size, 0)
})

test('suspension and device failure stop playback and allow an explicit retry', async () => {
  const {player, contexts, errors, steps, timers} = setup(0)
  await player.play()
  contexts[0].state = 'suspended'
  contexts[0].onstatechange()
  assert.deepEqual(steps, [-1])
  assert.match(errors[0], /Play/)
  assert.equal(timers.size, 0)
  await player.play()
  assert.equal(timers.size, 1)
  contexts[1].onerror()
  assert.equal(errors.length, 2)
  assert.equal(timers.size, 0)
  assert.equal(contexts[1].state, 'closed')
})

test('stopping or timing out during resume cannot leave a scheduler behind', async () => {
  const {player, host, contexts, errors, timers, timeouts} = setup(0)
  host.AudioContext.prototype.resume = () => new Promise(() => {})
  const first = player.play()
  player.stop()
  assert.equal(await first, false)
  assert.equal(errors.length, 0)
  const second = player.play()
  for (const timeout of timeouts) timeout()
  assert.equal(await second, false)
  assert.equal(errors.length, 1)
  assert.equal(timeouts.size, 0)
  assert.equal(timers.size, 0)
  assert.ok(contexts.every(context => context.state === 'closed'))
})
