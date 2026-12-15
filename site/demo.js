const desktop = document.querySelector('.desktop')
const tabs = [...document.querySelectorAll('[data-tab]')]
const zones = document.querySelector('.zones')
const cursor = document.querySelector('.pointer')
const resize = document.querySelector('#resize')
const play = document.querySelector('#play')
const help = document.querySelector('#help')
let timer, drag
function select(index) {
  tabs.forEach((tab,i) => tab.setAttribute('aria-pressed', i === index))
  document.querySelectorAll('.pane').forEach((pane,i) => pane.hidden = i !== index)
  document.querySelector('#title').textContent = ['Orbit.swift','Notes','Terminal'][index]
}
const choices = [...zones.querySelectorAll('button')]
const rightSide = () => desktop.classList.contains('right-side')
const idleHelp = help.textContent
function span(wide) {
  zones.hidden = true
  zones.classList.remove('picking')
  desktop.classList.toggle('wide',wide)
  help.textContent = wide ? 'Click ↔ and choose zone 1 to shrink the stack.' : idleHelp
}
function stop() {
  clearTimeout(timer)
  timer = null
  cursor.hidden = zones.hidden = true
  zones.classList.remove('picking')
  play.textContent = '▷ Play demo'
  help.textContent = idleHelp
}
function preview(wide, right = false) {
  zones.hidden = false
  zones.classList.toggle('both',wide)
  zones.classList.toggle('right',right)
}
function choose() {
  stop()
  zones.classList.add('picking')
  help.textContent = 'Choose a zone to set the span. Esc cancels.'
  preview(desktop.classList.contains('wide'),rightSide())
}
choices.forEach((button,index) => {
  const highlight = () => preview(Boolean(index) !== rightSide(),rightSide())
  button.onpointerenter = button.onfocus = highlight
  button.onclick = () => {
    const wide = Boolean(index) !== rightSide()
    if (wide) desktop.classList.remove('right-side')
    span(wide)
    resize.focus({preventScroll:true})
  }
})
tabs.forEach((tab,i) => tab.onclick = () => { stop(); select(i) })
resize.onpointerdown = event => {
  if (event.button !== 0 || !event.isPrimary) return
  stop()
  resize.setPointerCapture(event.pointerId)
  drag = {x:event.clientX, y:event.clientY, moved:false}
}
function target(x) {
  const frame = desktop.getBoundingClientRect()
  return x >= frame.left + frame.width * (rightSide() ? 0.4 : 0.6)
}
resize.onpointermove = event => {
  if (!drag || !event.isPrimary) return
  drag.moved ||= Math.hypot(event.clientX-drag.x,event.clientY-drag.y) >= 5
  if (drag.moved) {
    preview(false,target(event.clientX))
    help.textContent = 'Release to move the stack. Esc cancels.'
  }
}
resize.onpointerup = event => {
  if (!drag || !event.isPrimary) return
  const moved = drag.moved
  drag = null
  if (!moved) return choose()
  desktop.classList.toggle('right-side',target(event.clientX))
  span(false)
}
resize.onlostpointercapture = () => { if (drag) { drag = null; stop() } }
resize.onclick = event => {
  if (!event.detail) { choose(); choices[0].focus({preventScroll:true}) }
}
document.addEventListener('keydown', event => {
  if (event.key === 'Escape') {
    if (zones.contains(document.activeElement)) resize.focus({preventScroll:true})
    drag = null
    stop()
  }
})
function point(x,y) {
  cursor.style.left = x + '%'
  cursor.style.top = y + '%'
}
play.onclick = () => {
  if (timer) return stop()
  desktop.classList.remove('right-side')
  play.textContent = '■ Stop demo'
  select(0)
  span(false)
  cursor.hidden = false
  point(14,46)
  const steps = [
    () => point(25,6), () => select(1),
    () => point(43,6), () => select(2),
    () => point(55,6), () => { preview(false); point(85,26) },
    () => preview(true), () => span(true),
    () => point(15,6), () => select(0),
    () => point(94,6), () => { preview(true); point(42,22) },
    () => preview(false), () => span(false), stop
  ]
  function next() {
    const step = steps.shift()
    step()
    if (steps.length) timer = setTimeout(next,750)
  }
  timer = setTimeout(next,750)
}

const roles = document.querySelectorAll('.routes button')
function showTask(selected) {
  for (const role of roles) {
    role.setAttribute('aria-pressed', String(role === selected))
    document.getElementById(role.getAttribute('aria-controls')).hidden = role !== selected
  }
}
for (const role of roles) role.addEventListener('click', () => showTask(role))
showTask(roles[0])
document.querySelector('.routes').classList.add('ready')

const copy = document.querySelector('#copy')
if (navigator.clipboard?.writeText) {
  copy.hidden = false
  copy.addEventListener('click', async () => {
    try {
      await navigator.clipboard.writeText(document.querySelector('.shell code').textContent)
      copy.textContent = 'Copied'
    } catch {
      copy.textContent = 'Select text to copy'
    }
    setTimeout(() => copy.textContent = 'Copy', 2500)
  })
}
