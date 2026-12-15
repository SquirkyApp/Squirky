// Project Pages exposes the owner and repository in its URL.
// Local demos use the documentation alongside the site.
const owner = location.hostname.match(/^([a-z0-9-]+)\.github\.io$/i)?.[1]
const project = location.pathname.split('/')[1]
if (owner && /^[a-z0-9_.-]+$/i.test(project)) {
  for (const link of document.querySelectorAll('a[data-repo]')) {
    link.href = `https://github.com/${owner}/${project}${link.dataset.repo}`
  }
}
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
function span(wide) {
  zones.hidden = true
  desktop.classList.toggle('wide',wide)
  resize.setAttribute('aria-label',wide ? 'Return to one zone' : 'Span both zones')
  help.textContent = wide ? 'Both zones selected. Click ↔ to return to one zone.' : 'Select a tab, then click or drag ↔ to span both zones.'
}
function stop() {
  clearTimeout(timer)
  timer = null
  cursor.hidden = zones.hidden = true
  play.textContent = '▷ Play demo'
}
function preview(wide) {
  zones.hidden = false
  zones.classList.toggle('both',wide)
}
tabs.forEach((tab,i) => tab.onclick = () => { stop(); select(i) })
resize.onpointerdown = event => {
  if (event.button !== 0 || !event.isPrimary) return
  stop()
  resize.setPointerCapture(event.pointerId)
  drag = {x:event.clientX, moved:false}
}
function target(x) {
  const frame = desktop.getBoundingClientRect()
  return x >= frame.left + frame.width * 0.6
}
resize.onpointermove = event => {
  if (!drag || !event.isPrimary) return
  drag.moved ||= Math.abs(event.clientX - drag.x) > 4
  if (drag.moved) preview(target(event.clientX))
}
resize.onpointerup = event => {
  if (!drag || !event.isPrimary) return
  span(drag.moved ? target(event.clientX) : !desktop.classList.contains('wide'))
  drag = null
}
resize.onlostpointercapture = () => { drag = null; zones.hidden = true }
resize.onclick = event => {
  if (!event.detail) { stop(); span(!desktop.classList.contains('wide')) }
}
document.addEventListener('keydown', event => {
  if (event.key === 'Escape') { drag = null; stop() }
})
function point(x,y) {
  cursor.style.left = x + '%'
  cursor.style.top = y + '%'
}
play.onclick = () => {
  if (timer) return stop()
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
