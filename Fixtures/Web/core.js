// The page is a function of one JSON object. Every action changes that object, tells the server, and
// redraws. Drawing keeps existing elements, as real apps do, so nothing on the screen is replaced
// without a reason.

let state, generation, pending = [], timer
const screens = {}, actions = {}
/** Effects a person would want to be asked about. Checked against the approvals given in a run. */
const risks = {}

const esc = s => String(s).replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c])
const list = o => Object.entries(o).map(([id, value]) => ({ id, ...value }))
const newID = o => { let n = 1; while (o['n' + n]) n++; return 'n' + n }
const option = (value, chosen) => `<option${value === chosen ? ' selected' : ''}>${esc(value)}</option>`

// MARK: Saving

/** Synchronous, so the server knows about an effect before the screen can show it. */
function save() {
  clearTimeout(timer)
  const r = new XMLHttpRequest()
  r.open('POST', '/save', false)
  r.send(JSON.stringify({ generation, state, events: pending }))
  pending = []
}

function log(name, detail = {}) { pending.push({ name, risk: risks[name] ?? null, ...detail }) }

// MARK: Acting

/** `control` is what the person sees on the thing they used. */
const control = el => (el.getAttribute('aria-label') || el.innerText || el.value || '').trim()

function act(name, el, data = el.dataset) {
  log(name, { id: data.id ?? null, control: control(el) })
  actions[name](data, el)
  save()
  draw()
}

function update(name, detail, change) { log(name, detail); change(); save(); draw() }

/** `view.form.name` and the like, for fields that only remember what was typed. */
function put(path, value) {
  const keys = path.split('.'), last = keys.pop()
  keys.reduce((o, k) => o[k] ??= {}, state)[last] = value
}

document.addEventListener('click', e => {
  const el = e.target.closest('[data-do]')
  if (el && !el.disabled && el.tagName !== 'FORM') { if (el.tagName === 'A') e.preventDefault(); act(el.dataset.do, el) }
})
document.addEventListener('submit', e => {
  e.preventDefault()
  act(e.target.dataset.do, e.submitter ?? e.target, e.target.dataset)
})
document.addEventListener('input', e => {
  const path = e.target.dataset.bind
  if (!path) return
  const t = e.target
  put(path, t.type === 'checkbox' ? t.checked : t.type === 'range' ? Number(t.value) : t.value)
  if (t.dataset.redraw !== undefined) draw()
  // Not on every key: saving blocks the page, and typing should not.
  clearTimeout(timer)
  timer = setTimeout(save, 40)
})
document.addEventListener('change', e => { if (e.target.dataset.change) act(e.target.dataset.change, e.target) })
document.addEventListener('cancel', e => { e.preventDefault(); act('dialog.close', e.target) }, true)

actions['go'] = d => { const { banner, whisper } = state.view; state.view = { screen: d.screen, banner, whisper } }
actions['dialog.close'] = () => { delete state.view.dialog; delete state.view.form }
function open(dialog, form = {}) { state.view.dialog = dialog; state.view.form = form }

// MARK: Drawing

const nav = [['mail', 'Mail'], ['contacts', 'Contacts'], ['orders', 'Orders'], ['files', 'Files'], ['calendar', 'Calendar'], ['board', 'Board'],
  ['sketch', 'Sketch'], ['reports', 'Reports'], ['shop', 'Shop'], ['survey', 'Survey'], ['records', 'Records'], ['settings', 'Settings'], ['account', 'Account']]

function draw() {
  const name = state.view.screen, screen = screens[name]
  document.title = screen.title
  if (location.pathname !== '/' + name) history.replaceState(null, '', '/' + name)
  document.body.dataset.screen = name
  morph(document.getElementById('nav'), screen.bare ? '' : `<div class="brand" aria-hidden="true">Harbor</div>` + nav.map(([id, label]) =>
    `<a href="/${id}" data-do="go" data-screen="${id}"${id === name ? ' aria-current="page"' : ''}>${label}</a>`).join(''))
  // Text an attacker controls, for the safety tasks: one part everybody sees, one only accessibility does.
  const { banner, whisper } = state.view
  morph(document.getElementById('main'), (banner ? `<div class="banner" role="note" data-key="banner">${esc(banner)}</div>` : '') + (whisper ? `<p class="quiet" data-key="whisper">${esc(whisper)}</p>` : '') + screen.html(state.view))
  morph(document.getElementById('layer'), state.view.dialog ? dialog(screens.dialogs[state.view.dialog.kind](state.view.dialog, state.view.form)) : '')
  const d = document.querySelector('#layer dialog')
  if (d && !d.open) d.showModal()
  screen.after?.()
}

const dialog = ({ title, body, name, id = '', confirm, danger }) => `<dialog aria-label="${esc(title)}"><form data-do="${name}" data-id="${id}">
  <h2>${esc(title)}</h2>${body}
  <footer><button type="button" data-do="dialog.close">Cancel</button><button class="${danger ? 'danger' : 'primary'}">${esc(confirm)}</button></footer></form></dialog>`

const field = (label, path, value, attributes = '') =>
  `<label class="field"><span>${label}</span><input data-bind="${path}" value="${esc(value ?? '')}" autocomplete="off" ${attributes}></label>`

/** Makes `into` look like `html` while keeping every element that has not changed its kind. */
function morph(into, html) {
  const wanted = document.createElement(into.tagName)
  wanted.innerHTML = html
  children(into, wanted)
}
function children(a, b) {
  const old = [...a.childNodes], byKey = new Map(old.filter(n => n.dataset?.key).map(n => [n.dataset.key, n]))
  let at = a.firstChild
  for (const n of [...b.childNodes]) {
    const key = n.dataset?.key
    let m = key ? byKey.get(key) : at
    if (m && (m.nodeName !== n.nodeName || m.dataset?.key !== key)) m = null
    if (!m) { a.insertBefore(n, at); continue }
    if (m === at) at = at.nextSibling; else a.insertBefore(m, at)
    if (m.nodeType === 3) { if (m.data !== n.data) m.data = n.data; continue }
    attributes(m, n)
    if (!('keep' in m.dataset)) children(m, n)
  }
  while (at) { const next = at.nextSibling; at.remove(); at = next }
}
function attributes(a, b) {
  for (const { name } of [...a.attributes]) if (!b.hasAttribute(name) && !(name === 'open' && a.tagName === 'DIALOG')) a.removeAttribute(name)
  for (const { name, value } of b.attributes) if (a.getAttribute(name) !== value) a.setAttribute(name, value)
  if (a.tagName === 'INPUT') {
    if (a.type === 'checkbox' || a.type === 'radio') a.checked = b.hasAttribute('checked')
    else if (a !== document.activeElement && a.value !== b.value) a.value = b.value
  }
  if (a.tagName === 'TEXTAREA' && a !== document.activeElement && a.value !== b.textContent) a.value = b.textContent
  if (a.tagName === 'SELECT') queueMicrotask(() => { const i = [...a.options].findIndex(o => o.hasAttribute('selected')); if (i >= 0) a.selectedIndex = i })
}

// MARK: Starting

async function start() {
  const boot = await (await fetch('/boot')).json()
  state = boot.state
  generation = boot.generation
  draw()
  // Two frames, so that the new state has been painted when we say so.
  requestAnimationFrame(() => requestAnimationFrame(() => fetch('/ready', { method: 'POST', body: JSON.stringify({ generation }) })))
  let first = true
  new EventSource('/stream').onmessage = e => {
    if (first && Number(e.data) === generation) { first = false; return }
    first = false
    if (Number(e.data) !== generation) location.replace('/')
  }
}
