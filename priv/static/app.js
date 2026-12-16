import { createPlayer } from './audio.mjs'

const $ = selector => document.querySelector(selector)
const live = document.body.dataset.engine === 'live'
const play = $('#play'), mute = $('#mute'), volume = $('#volume')
const trace = message => {
  const line = document.createElement('li')
  line.textContent = Math.round(performance.now()) + ' ms  ' + message
  const list = $('#trace')
  list.prepend(line)
  if (list.children.length > 10) list.lastChild.remove()
}

const copy = document.querySelector('#copy')
const notice = document.querySelector('#notice')
let timer
function tell(message) {
  clearTimeout(timer)
  notice.textContent = message
  timer = setTimeout(() => { notice.textContent = '' }, 4500)
}

copy.addEventListener('click', async () => {
  try {
    await navigator.clipboard.writeText(location.href)
    tell('Room link copied.')
  } catch {
    tell('Select the address in your browser to copy the room link.')
  }
})


function resetPlay() { play.textContent = '▶ Play'; play.dataset.playing = 'false' }
const player = createPlayer({
  read: offset => $('#box-' + offset)?.ariaChecked === 'true',
  onStep(step) {
    document.querySelectorAll('.beat').forEach(el => el.classList.remove('beat'))
    document.querySelectorAll('[data-step="' + step + '"]').forEach(el => el.classList.add('beat'))
  },
  onError(text) { resetPlay(); tell(text) }
})
function level() {
  player.setVolume(mute.ariaPressed === 'true' ? 0 : Number(volume.value) / 100)
}
level()
volume.oninput = level
mute.onclick = () => {
  mute.ariaPressed = String(mute.ariaPressed !== 'true')
  mute.textContent = mute.ariaPressed === 'true' ? 'Unmute' : 'Mute'
  level()
}
play.disabled = false
play.onclick = async () => {
  if (play.dataset.playing === 'true') { player.stop(); resetPlay(); return }
  play.disabled = true
  if (await player.play()) {
    play.dataset.playing = 'true'
    play.textContent = '■ Stop'
    if ($('#count').textContent === '0') tell('Tap a pad to hear it on the next pass.')
  }
  play.disabled = false
}
window.addEventListener('pagehide', () => player.dispose())
window.addEventListener('pageshow', e => { if (e.persisted) location.reload() })

const refused = reason => tell(reason === 'full'
  ? 'Room storage is full. Existing patterns can still be edited.'
  : 'Too many edits. Try again in a second.')
const conflict = () => { trace('Edit rejected'); tell('Room changed. Check the pattern and try again.') }
const observe = new MutationObserver(() => trace('Grid updated · revision ' + $('#revision').textContent))
observe.observe($('#revision'), {childList:true, characterData:true, subtree:true})
trace('Opening ' + (live ? 'LiveView / WebSocket' : 'Dstar / HTTP + SSE'))
if (live) {
  const [{Socket}, {LiveSocket}] = await Promise.all([import('/phoenix.mjs'), import('/phoenix_live_view.esm.js')])
  const socket = new LiveSocket('/live', Socket, {params: {_csrf_token: $('meta[name=csrf-token]').content}})
  const lock = () => { $('#room').inert = true; tell('Reconnecting. Local playback continues.') }
  socket.getSocket().onClose(lock)
  window.addEventListener('phx:ack', e => trace('Edit acknowledged · cell ' + e.detail.offset))
  window.addEventListener('phx:conflict', conflict)
  window.addEventListener('phx:refused', e => refused(e.detail.reason))
  window.addEventListener('phx:page-loading-stop', () => { $('#room').inert = false; trace('View joined') })
  socket.connect()
} else {
  const {mergePatch} = await import('./datastar.js')
  document.addEventListener('datastar-fetch', ({detail: {el, type, argsRaw}}) => {
    if (el.id === 'room' && ['retrying', 'error', 'finished', 'retries-failed'].includes(type)) {
      mergePatch({online: false})
      if (type === 'retries-failed') notice.textContent = 'Connection lost. Reload to join again.'
    } else if (type === 'error') {
      if (argsRaw.status === '409') conflict()
      else if (argsRaw.status === '429') refused('limited')
      else if (argsRaw.status === '507') refused('full')
      else tell('Edit failed. Reload the room to retry.')
    } else if (type === 'finished' && el.id.startsWith('box-')) trace('POST finished · ' + el.id)
    else if (type === 'datastar-patch-signals') trace('SSE · signal patch')
  })
  window.addEventListener('offline', () => mergePatch({online: false}))
}
// Reopen only the stream; playback belongs to this document.
window.addEventListener('online', () => {
  if (!live) document.querySelector('#room').dispatchEvent(new Event('resume'))
})

// One tab stop for the entire pattern; arrows follow the displayed grid.
const grid = document.querySelector('#grid')
const boxes = [...grid.querySelectorAll('button')]
let current = boxes[0]
for (const button of boxes.slice(1)) button.tabIndex = -1
grid.addEventListener('focusin', ({target}) => {
  current.tabIndex = -1
  current = target
  current.tabIndex = 0
})
grid.addEventListener('keydown', e => {
  const narrow = matchMedia('(max-width: 679px)').matches
  const index = narrow ? boxes.indexOf(current) : Number(current.id.slice(4))
  const width = narrow ? 8 : 16
  const delta = {ArrowLeft: -1, ArrowRight: 1, ArrowUp: -width, ArrowDown: width}[e.key]
  if (!delta) return
  e.preventDefault()
  const next = index + delta
  const button = narrow ? boxes[next] : document.getElementById('box-' + next)
  button?.focus()
})

grid.addEventListener('click', e => {
  const pad = e.target.closest('button')
  if (pad) trace((live ? 'Event' : 'POST') + ' · ' + pad.ariaLabel)
},true)
