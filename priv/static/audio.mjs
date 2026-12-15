const STEP = 60 / 120 / 4 // seconds per sixteenth note
const LOOKAHEAD = 0.08
const sine = cycles => Math.sin(2 * Math.PI * cycles)
const decay = (t, seconds) => Math.exp(-t / seconds)
const noise = () => 2 * Math.random() - 1

// Original one-shots, rendered once per kit from sine waves and noise. No samples.
const voices = [
  // Kick: a quick pitch drop into a low thump.
  [0.45, t => 0.24 * sine(52 * t + 2.8 * (1 - decay(t, 0.02))) * decay(t, 0.09)],
  // Snare: drum head and noisy wires.
  [0.28, t => 0.09 * sine(190 * t) * decay(t, 0.035) + 0.14 * noise() * decay(t, 0.055)],
  // Hat: high-pass noise by differencing adjacent samples.
  [0.11, (t, bright) => 0.07 * bright * decay(t, 0.02)],
  // Clap: three short bursts and a diffuse tail.
  [0.26, t => 0.13 * noise() * (t < 0.03 ? decay(t % 0.01, 0.004) : decay(t - 0.03, 0.04))],
  // Tom
  [0.35, t => 0.16 * sine(110 * t + 1.6 * (1 - decay(t, 0.03))) * decay(t, 0.07)],
  // Rim
  [0.09, t => 0.065 * (sine(510 * t) + sine(1720 * t)) * decay(t, 0.014)],
  // Bass
  [0.24, t => 0.12 * (sine(82.41 * t) + 0.4 * sine(164.82 * t)) * decay(t, 0.09)],
  // Chime
  [0.8, t => 0.055 * (sine(659.26 * t) + 0.45 * sine(1730 * t)) * decay(t, 0.18)]
]

function kit(context) {
  const rate = context.sampleRate
  return voices.map(([duration, sample]) => {
    const buffer = context.createBuffer(1, Math.ceil(duration * rate), rate)
    const data = buffer.getChannelData(0)
    let previous = 0
    for (let i = 0; i < data.length; i++) {
      const t = i / rate
      const white = noise()
      const fade = Math.min(1, t / 0.001, (duration - t) / 0.01)
      data[i] = fade * sample(t, white - previous)
      previous = white
    }
    return buffer
  })
}

function hit(run, buffer, when) {
  const source = run.context.createBufferSource()
  source.buffer = buffer
  source.connect(run.master)
  source.onended = () => {
    source.disconnect()
    run.sources.delete(source)
  }
  source.start(when)
  run.sources.add(source)
}

export function createPlayer({read, onStep, onError, host = globalThis}) {
  let current
  let disposed = false
  let volume = 1

  function setVolume(value) {
    volume = Math.max(0, Math.min(1, value))
    if (current?.master) {
      current.master.gain.setTargetAtTime(volume, current.context.currentTime, 0.005)
    }
  }

  function stop() {
    const run = current
    if (!run) return
    current = null
    host.clearInterval(run.timer)
    host.clearTimeout(run.timeout)
    run.cancel?.()
    const context = run.context
    if (context) {
      context.onstatechange = context.onerror = null
      for (const source of run.sources) {
        source.onended = null
        source.stop()
        source.disconnect()
      }
      run.master?.disconnect()
      if (context.state !== 'closed') context.close().catch(() => {})
    }
    onStep(-1)
  }

  function fail(run) {
    if (current !== run) return
    stop()
    onError(host.AudioContext
      ? 'Audio interrupted. Check your sound output and press Play to retry.'
      : 'Playback needs a browser with Web Audio support.')
  }

  async function play() {
    if (disposed) return false
    if (current) return !!current.master
    const run = current = {sources: new Set()}
    try {
      const context = run.context = new host.AudioContext()
      context.onerror = () => fail(run)
      // A browser can leave resume() pending when playback is blocked.
      const cancelled = new Promise(resolve => {
        run.cancel = resolve
        run.timeout = host.setTimeout(() => fail(run), 4000)
      })
      await Promise.race([context.resume(), cancelled])
      if (current !== run) return false
      host.clearTimeout(run.timeout)
      context.onstatechange = () => {
        if (context.state !== 'running') fail(run)
      }
      if (context.state !== 'running') {
        fail(run)
        return false
      }
      const buffers = kit(context)
      run.master = context.createGain()
      run.master.gain.value = volume
      run.master.connect(context.destination)
      const start = context.currentTime + 0.02
      let next = 0
      let shown = -1

      function tick() {
        if (current !== run) return
        try {
          const now = context.currentTime
          const position = (now - start) / STEP
          // Skip missed notes without shifting the bar. Allow for floating-point
          // rounding when the clock lands exactly on a step boundary.
          next = Math.max(next, Math.ceil(position - 1e-9))
          while (start + next * STEP <= now + LOOKAHEAD) {
            const column = next % 16
            buffers.forEach((buffer, row) => {
              if (read(row * 16 + column)) hit(run, buffer, start + next * STEP)
            })
            next++
          }
          // The UI follows the audio clock, not the lookahead queue.
          const step = Math.floor(position + 1e-9) % 16
          if (step >= 0 && step !== shown) {
            shown = step
            onStep(step)
          }
        } catch {
          fail(run)
        }
      }
      run.timer = host.setInterval(tick, 20)
      tick()
      return current === run
    } catch {
      fail(run)
      return false
    }
  }

  function dispose() {
    disposed = true
    stop()
  }

  return {play, stop, dispose, setVolume}
}
