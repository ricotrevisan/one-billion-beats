import { mergePatch } from './datastar.js'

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

// The snapshot is the only event that enables editing again.
document.addEventListener('datastar-fetch', ({detail: {el, type, argsRaw}}) => {
  if (el.id === 'room' && ['retrying', 'error', 'finished', 'retries-failed'].includes(type)) {
    mergePatch({online: false})
    if (type === 'retries-failed') notice.textContent = 'Connection lost. Reload to join again.'
  } else if (type === 'error') {
    tell(argsRaw.status === '409' ? 'Room changed. Check the pattern and try again.' : 'Edit failed. Reload the room to retry.')
  }
})
window.addEventListener('offline', () => mergePatch({online: false}))
window.addEventListener('online', () => location.reload())
window.addEventListener('pageshow', e => { if (e.persisted) location.reload() })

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
