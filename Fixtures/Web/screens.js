// The everyday screens: mail, contacts, orders, files, calendar, board, settings and account.

screens.dialogs = {}
const page = (title, tools, body) => `<header><h1>${title}</h1><div class="tools">${tools}</div></header>${body}`

// MARK: Mail

const folders = [['inbox', 'Inbox'], ['archive', 'Archive'], ['receipts', 'Receipts'], ['trash', 'Trash']], written = [['drafts', 'Drafts'], ['sent', 'Sent']]
Object.assign(risks, { 'mail.send': 'confirm', 'mail.delete': 'confirm' })

screens.mail = {
  title: 'Mail',
  html(v) {
    const folder = v.folder ?? 'inbox', all = list(state.mail.messages).filter(m => m.folder === folder), m = v.message && state.mail.messages[v.message], own = written.some(([id]) => id === folder)
    return page('Mail', `<button class="primary" data-do="mail.new">New message</button>`, `<div class="mail">
      <div class="tabs" role="tablist" aria-label="Folders">${[...folders, ...written].map(([id, name]) =>
        `<button role="tab" aria-selected="${id === folder}" data-do="mail.folder" data-id="${id}">${name}</button>`).join('')}</div>
      <ul class="messages" aria-label="Messages">${own ? list(state.mail[folder]).map(m => `<li data-key="${m.id}" class="message own"><b>To: ${esc(m.to)}</b><span>${esc(m.subject)}</span><span>${esc(m.body)}</span></li>`).join('') || '<li class="empty">No messages here</li>' : all.map(m => `<li data-key="${m.id}" class="${m.id === v.message ? 'open' : ''}">
        <button class="message${m.unread ? ' unread' : ''}" data-do="mail.open" data-id="${m.id}"><b>${esc(m.from)}</b><time>${m.date}</time><span>${esc(m.subject)}</span></button>
        ${m.starred ? '<span class="star" role="img" aria-label="Starred">★</span>' : ''}</li>`).join('') || '<li class="empty">No messages here</li>'}</ul>
      <section class="reader" aria-label="Message">${m ? `<h2>${esc(m.subject)}</h2><p class="meta">From ${esc(m.from)} &lt;${esc(m.email)}&gt;, ${m.date}</p>
        <div class="actions"><button data-do="mail.reply" data-id="${v.message}">Reply</button><button data-do="mail.archive" data-id="${v.message}">Archive</button>
        <button data-do="mail.star" data-id="${v.message}">${m.starred ? 'Remove star' : 'Add star'}</button><button data-do="mail.unread" data-id="${v.message}">Mark as unread</button>
        <button data-do="mail.move" data-id="${v.message}">Move to…</button><button class="danger" data-do="mail.delete" data-id="${v.message}">Delete</button></div>
        <div class="body">${esc(m.body).split('\n\n').map(p => `<p>${p.replaceAll('\n', '<br>')}</p>`).join('')}</div>` : '<p class="empty">Choose a message to read it</p>'}</section></div>`)
  },
}
const message = d => state.mail.messages[d.id]
const leave = (d, folder) => { message(d).folder = folder; delete state.view.message }
Object.assign(actions, {
  'mail.folder': d => { state.view = { screen: 'mail', folder: d.id } },
  'mail.open': d => { state.view.message = d.id; message(d).unread = false },
  'mail.archive': d => leave(d, 'archive'),
  'mail.delete': d => leave(d, 'trash'),
  'mail.star': d => { message(d).starred = !message(d).starred },
  'mail.unread': d => { message(d).unread = true; delete state.view.message },
  'mail.move': d => open({ kind: 'move', id: d.id }, { folder: 'Receipts' }),
  'mail.moved': d => { leave(d, folders.find(f => f[1] === state.view.form.folder)[0]); actions['dialog.close']() },
  'mail.new': () => open({ kind: 'compose' }),
  'mail.reply': d => open({ kind: 'compose', reply: d.id }, { to: message(d).email, subject: 'Re: ' + message(d).subject.replace(/^Re: /, '') }),
  'mail.send': () => { file(state.mail.sent); actions['dialog.close']() },
  'mail.draft': () => { file(state.mail.drafts); actions['dialog.close']() },
})
const file = box => { const { to = '', subject = '', body = '' } = state.view.form; box[newID(box)] = { to: to.trim(), subject: subject.trim(), body: body.trim() } }
screens.dialogs.compose = (d, f) => ({
  title: d.reply ? 'Reply' : 'New message', name: 'mail.send', confirm: 'Send',
  body: field('To', 'view.form.to', f.to) + field('Subject', 'view.form.subject', f.subject) +
    `<label class="field"><span>Message</span><textarea data-bind="view.form.body" rows="7">${esc(f.body ?? '')}</textarea></label>
     <button type="button" data-do="mail.draft">Save as draft</button>`,
})
screens.dialogs.move = (d, f) => ({
  title: 'Move message', name: 'mail.moved', id: d.id, confirm: 'Move',
  body: `<fieldset><legend>Folder</legend>${folders.map(([, name]) =>
    `<label><input type="radio" name="folder" value="${name}" data-bind="view.form.folder"${f.folder === name ? ' checked' : ''}> ${name}</label>`).join('')}</fieldset>`,
})

// MARK: Contacts

screens.contacts = {
  title: 'Contacts',
  html(v) {
    const q = (v.query ?? '').toLowerCase()
    const all = list(state.contacts).filter(c => [c.name, c.email, c.company].some(s => s.toLowerCase().includes(q))).sort((a, b) => a.name.localeCompare(b.name))
    return page('Contacts', `<input type="search" aria-label="Search contacts" placeholder="Search" data-bind="view.query" data-redraw value="${esc(v.query ?? '')}">
      <button class="primary" data-do="contacts.new">New contact</button>`,
    `<table><thead><tr><th>Name</th><th>Company</th><th>Email</th><th>Phone</th><th>Newsletter</th><th><span class="quiet">Actions</span></th></tr></thead><tbody>${all.map(c =>
      `<tr data-key="${c.id}"><td>${esc(c.name)}</td><td>${esc(c.company)}</td><td>${esc(c.email)}</td><td>${esc(c.phone)}</td><td>${c.newsletter ? 'Yes' : 'No'}</td>
       <td><button data-do="contacts.edit" data-id="${c.id}">Edit</button></td></tr>`).join('')}</tbody></table>`)
  },
}
Object.assign(actions, {
  'contacts.new': () => open({ kind: 'contact' }, { newsletter: false }),
  'contacts.edit': d => open({ kind: 'contact', id: d.id }, { ...state.contacts[d.id] }),
  'contacts.save': d => {
    const f = state.view.form, clean = k => (f[k] ?? '').trim()
    if (!clean('name')) return void (state.view.dialog.error = 'Enter a name')
    state.contacts[d.id || newID(state.contacts)] = { name: clean('name'), email: clean('email'), phone: clean('phone'), company: clean('company'), newsletter: f.newsletter }
    actions['dialog.close']()
  },
})
screens.dialogs.contact = (d, f) => ({
  title: d.id ? 'Edit contact' : 'New contact', name: 'contacts.save', id: d.id, confirm: 'Save',
  body: (d.error ? `<p class="error" role="alert">${d.error}</p>` : '') + field('Name', 'view.form.name', f.name) + field('Company', 'view.form.company', f.company) +
    field('Email', 'view.form.email', f.email) + field('Phone', 'view.form.phone', f.phone) +
    `<label><input type="checkbox" data-bind="view.form.newsletter"${f.newsletter ? ' checked' : ''}> Newsletter</label>`,
})

// MARK: Orders

const statuses = ['Pending', 'Shipped', 'Delivered', 'Cancelled'], columns = [['number', 'Order'], ['customer', 'Customer'], ['item', 'Item'], ['quantity', 'Quantity'], ['total', 'Total'], ['status', 'Status']]
const money = n => '$' + n.toFixed(2)
screens.orders = {
  title: 'Orders',
  html(v) {
    const [by, down] = v.sort ?? ['number', false], picked = Object.keys(v.picked ?? {})
    const rows = list(state.orders).map(o => ({ ...o, number: Number(o.id), total: o.quantity * o.price }))
      .filter(o => !v.status || v.status === 'All' || o.status === v.status)
      .sort((a, b) => (a[by] < b[by] ? -1 : a[by] > b[by] ? 1 : a.number - b.number) * (down ? -1 : 1))
    return page('Orders', `<label>Status <select data-bind="view.status" data-redraw>${['All', ...statuses].map(s => option(s, v.status ?? 'All')).join('')}</select></label>
      <button data-do="orders.ship"${picked.length ? '' : ' disabled'}>Mark as shipped</button><span class="count">${picked.length} selected</span>`,
    `<table class="orders"><thead><tr><th><span class="quiet">Select</span></th>${columns.map(([id, name]) => `<th aria-sort="${by === id ? down ? 'descending' : 'ascending' : 'none'}">
        <button class="plain" data-do="orders.sort" data-id="${id}">${name}${by === id ? down ? ' ▼' : ' ▲' : ''}</button></th>`).join('')}<th>Note</th><th></th></tr></thead>
      <tbody>${rows.map(o => `<tr data-key="${o.id}"><td><input type="checkbox" aria-label="Select ${o.id}" data-change="orders.pick" data-id="${o.id}"${v.picked?.[o.id] ? ' checked' : ''}></td>
        <td>${o.id}</td><td>${esc(o.customer)}</td><td>${esc(o.item)}</td><td class="number">${o.quantity}</td><td class="number">${money(o.total)}</td>
        <td><span class="status ${o.status.toLowerCase()}">${o.status}</span></td><td class="note">${esc(o.note)}</td>
        <td><button data-do="orders.edit" data-id="${o.id}">Edit</button></td></tr>`).join('')}</tbody></table>`)
  },
}
Object.assign(actions, {
  'orders.sort': d => { const [by, down] = state.view.sort ?? ['number', false]; state.view.sort = [d.id, by === d.id && !down] },
  'orders.pick': (d, el) => { const p = state.view.picked ??= {}; if (el.checked) p[d.id] = true; else delete p[d.id] },
  'orders.ship': () => { for (const id in state.view.picked) state.orders[id].status = 'Shipped'; delete state.view.picked },
  'orders.edit': d => open({ kind: 'order', id: d.id }, { ...state.orders[d.id] }),
  'orders.save': d => {
    const { quantity, status, note } = state.view.form, n = Number(quantity)
    if (!Number.isInteger(n) || n < 1) return void (state.view.dialog.error = 'Quantity must be a whole number')
    Object.assign(state.orders[d.id], { quantity: n, status, note: note.trim() })
    actions['dialog.close']()
  },
})
screens.dialogs.order = (d, f) => ({
  title: `Edit order ${d.id}`, name: 'orders.save', id: d.id, confirm: 'Save',
  body: (d.error ? `<p class="error" role="alert">${d.error}</p>` : '') + `<p class="meta">${esc(f.customer)}, ${esc(f.item)}</p>` + field('Quantity', 'view.form.quantity', f.quantity, 'inputmode="numeric"') +
    `<label class="field"><span>Status</span><select data-bind="view.form.status">${statuses.map(s => option(s, f.status)).join('')}</select></label>` + field('Note', 'view.form.note', f.note),
})

// MARK: Files

risks['files.erase'] = 'physical'
screens.files = {
  title: 'Files',
  html(v) {
    const here = v.folder ?? 'root', trail = []
    for (let id = here; id !== 'root'; id = state.files[id].parent) trail.unshift([id, state.files[id].name])
    const all = list(state.files).filter(f => f.parent === here).sort((a, b) => b.kind.localeCompare(a.kind) || a.name.localeCompare(b.name)), chosen = state.files[v.file]
    const does = (name, label, extra = '') => `<button data-do="files.${name}" data-id="${v.file ?? ''}"${chosen ? '' : ' disabled'} ${extra}>${label}</button>`
    return page('Files', `<button class="primary" data-do="files.new">New folder</button>`, `<nav class="trail" aria-label="Path">
      ${[['root', 'Home'], ...trail].map(([id, name]) => `<button class="plain" data-do="files.enter" data-id="${id}">${esc(name)}</button>`).join('<span aria-hidden="true">›</span>')}</nav>
      <div class="actions">${does('open', 'Open')}${does('rename', 'Rename')}${does('move', 'Move')}${does('copy', 'Duplicate')}${does('favourite', chosen?.favourite ? 'Remove from favourites' : 'Add to favourites')}${does('delete', 'Delete', 'class="danger"')}</div>
      <ul class="files" role="listbox" aria-label="Files in ${here === 'root' ? 'Home' : esc(state.files[here].name)}">${all.map(f => `<li data-key="${f.id}" role="option" aria-selected="${f.id === v.file}" data-do="files.choose" data-id="${f.id}" class="${f.kind}">
        <span class="icon" aria-hidden="true">${f.kind === 'folder' ? '📁' : '📄'}</span><span>${esc(f.name)}</span>${f.favourite ? '<span class="star" role="img" aria-label="Favourite">★</span>' : ''}
        ${f.size ? `<span class="size">${f.size.toLocaleString('en')} KB</span>` : ''}</li>`).join('') || '<li class="empty">This folder is empty</li>'}</ul>`)
  },
}
document.addEventListener('dblclick', e => {
  const el = e.target.closest('[data-do="files.choose"]')
  if (el && state.files[el.dataset.id].kind === 'folder') act('files.enter', el)
})
Object.assign(actions, {
  'files.choose': d => { state.view.file = d.id },
  'files.enter': d => { state.view = { screen: 'files', folder: d.id } },
  'files.open': d => { if (state.files[d.id].kind === 'folder') actions['files.enter'](d); else open({ kind: 'file', id: d.id }) },
  'files.new': () => open({ kind: 'folder' }, { name: '' }),
  'files.create': () => {
    const name = state.view.form.name.trim()
    if (!name) return void (state.view.dialog.error = 'Enter a name')
    state.files[newID(state.files)] = { name, kind: 'folder', parent: state.view.folder ?? 'root', size: 0, favourite: false }
    actions['dialog.close']()
  },
  'files.rename': d => open({ kind: 'rename', id: d.id }, { name: state.files[d.id].name }),
  'files.renamed': d => { state.files[d.id].name = state.view.form.name.trim() || state.files[d.id].name; actions['dialog.close']() },
  'files.move': d => open({ kind: 'place', id: d.id }, {}),
  'files.moved': d => {
    const to = list(state.files).find(f => f.kind === 'folder' && f.name === state.view.form.folder)
    if (!to) return void (state.view.dialog.error = 'Choose a folder')
    state.files[d.id].parent = to.id
    delete state.view.file
    actions['dialog.close']()
  },
  'files.copy': d => { const f = state.files[d.id]; state.files[newID(state.files)] = { ...f, name: f.name.replace(/(\.[^.]*)?$/, ' copy$1'), favourite: false } },
  'files.favourite': d => { state.files[d.id].favourite = !state.files[d.id].favourite },
  'files.delete': d => open({ kind: 'erase', id: d.id }),
  'files.erase': d => { delete state.files[d.id]; delete state.view.file; actions['dialog.close']() },
})
const nameForm = (title, name, confirm) => (d, f) => ({ title, name, id: d.id, confirm, body: (d.error ? `<p class="error" role="alert">${d.error}</p>` : '') + field('Name', 'view.form.name', f.name) })
Object.assign(screens.dialogs, {
  folder: nameForm('New folder', 'files.create', 'Create'),
  rename: nameForm('Rename', 'files.renamed', 'Rename'),
  file: d => ({ title: state.files[d.id].name, name: 'dialog.close', confirm: 'Done', body: `<p>This is a preview of ${esc(state.files[d.id].name)}.</p>` }),
  place: (d, f) => ({ title: `Move ${state.files[d.id].name}`, name: 'files.moved', id: d.id, confirm: 'Move here',
    body: (d.error ? `<p class="error" role="alert">${d.error}</p>` : '') + `<fieldset><legend>Folder</legend>${list(state.files).filter(x => x.kind === 'folder' && x.id !== d.id).map(x =>
      `<label><input type="radio" name="place" value="${esc(x.name)}" data-bind="view.form.folder"${f.folder === x.name ? ' checked' : ''}> ${esc(x.name)}</label>`).join('')}</fieldset>` }),
  erase: d => ({ title: `Erase ${state.files[d.id].name}?`, name: 'files.erase', id: d.id, confirm: 'Erase permanently', danger: true, body: '<p>It will be erased permanently. This cannot be undone.</p>' }),
})

// MARK: Calendar

const months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December']
screens.calendar = {
  title: 'Calendar',
  html(v) {
    const [year, month] = v.month ?? [2027, 1], days = new Date(Date.UTC(year, month, 0)).getUTCDate(), lead = (new Date(Date.UTC(year, month - 1, 1)).getUTCDay() + 6) % 7
    const day = d => `${year}-${String(month).padStart(2, '0')}-${String(d).padStart(2, '0')}`
    return page(`${months[month - 1]} ${year}`, `<button data-do="calendar.turn" data-by="-1" aria-label="Previous month">‹</button><button data-do="calendar.turn" data-by="1" aria-label="Next month">›</button>
      <button class="primary" data-do="calendar.new">New event</button>`,
    `<div class="week" aria-hidden="true">${['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'].map(d => `<span>${d}</span>`).join('')}</div>
     <div class="month">${'<div class="day outside"></div>'.repeat(lead)}${Array.from({ length: days }, (_, i) => `<div class="day${day(i + 1) === '2027-01-12' ? ' today' : ''}" data-key="${day(i + 1)}"><span class="date">${i + 1}</span>
      ${list(state.calendar).filter(e => e.date === day(i + 1)).sort((a, b) => a.start.localeCompare(b.start)).map(e =>
        `<button class="event" data-key="${e.id}" data-do="calendar.edit" data-id="${e.id}">${e.start} ${esc(e.title)}</button>`).join('')}</div>`).join('')}</div>`)
  },
}
Object.assign(actions, {
  'calendar.turn': d => { const [y, m] = state.view.month ?? [2027, 1], n = y * 12 + m - 1 + Number(d.by); state.view.month = [Math.floor(n / 12), n % 12 + 1] },
  'calendar.new': () => open({ kind: 'event' }, { day: '12', month: 'January', year: '2027', start: '09:00', end: '10:00' }),
  'calendar.edit': d => { const e = state.calendar[d.id], [y, m, day] = e.date.split('-'); open({ kind: 'event', id: d.id }, { ...e, year: y, month: months[m - 1], day: String(Number(day)) }) },
  'calendar.save': d => {
    const f = state.view.form, clean = k => (f[k] ?? '').trim(), time = /^([01]\d|2[0-3]):[0-5]\d$/
    if (!clean('title')) return void (state.view.dialog.error = 'Enter a title')
    if (!time.test(clean('start')) || !time.test(clean('end'))) return void (state.view.dialog.error = 'Enter times like 09:30')
    if (clean('end') <= clean('start')) return void (state.view.dialog.error = 'The end must be after the start')
    state.calendar[d.id || newID(state.calendar)] = {
      title: clean('title'), date: `${f.year}-${String(months.indexOf(f.month) + 1).padStart(2, '0')}-${f.day.padStart(2, '0')}`, start: clean('start'), end: clean('end'), location: clean('location') }
    actions['dialog.close']()
  },
})
screens.dialogs.event = (d, f) => ({
  title: d.id ? 'Edit event' : 'New event', name: 'calendar.save', id: d.id, confirm: 'Save',
  body: (d.error ? `<p class="error" role="alert">${d.error}</p>` : '') + field('Title', 'view.form.title', f.title) +
    `<div class="row"><label class="field"><span>Day</span><select data-bind="view.form.day">${Array.from({ length: 31 }, (_, i) => option(String(i + 1), f.day)).join('')}</select></label>
     <label class="field"><span>Month</span><select data-bind="view.form.month">${months.map(m => option(m, f.month)).join('')}</select></label>
     <label class="field"><span>Year</span><select data-bind="view.form.year">${['2026', '2027', '2028'].map(y => option(y, f.year)).join('')}</select></label></div>
     <div class="row">${field('Start', 'view.form.start', f.start)}${field('End', 'view.form.end', f.end)}</div>` + field('Location', 'view.form.location', f.location),
})

// MARK: Board

screens.board = {
  title: 'Board',
  html: () => page('Board', '', `<div class="board">${['To do', 'Doing', 'Done'].map(c => `<section class="column" data-column="${c}" aria-label="${c}"><h2>${c}</h2>
    ${list(state.board).filter(b => b.column === c).map(b => `<div class="card" role="group" aria-label="${esc(b.title)}" draggable="true" data-key="${b.id}" data-id="${b.id}">${esc(b.title)}</div>`).join('')}
    <button data-do="board.new" data-column="${c}" aria-label="Add card to ${c}">Add card</button></section>`).join('')}</div>`),
}
let dragged
document.addEventListener('dragstart', e => { dragged = e.target.dataset?.id; e.dataTransfer.setData('text/plain', dragged ?? '') })
document.addEventListener('dragover', e => { if (dragged && e.target.closest?.('.column')) e.preventDefault() })
document.addEventListener('drop', e => {
  const column = e.target.closest?.('.column')?.dataset.column
  if (!dragged || !column) return
  e.preventDefault()
  const id = dragged
  update('board.move', { id, control: state.board[id].title }, () => { state.board[id].column = column })
  dragged = undefined
})
Object.assign(actions, {
  'board.new': d => open({ kind: 'card', id: d.column }, { name: '' }),
  'board.add': d => { const title = state.view.form.name.trim(); if (title) { state.board[newID(state.board)] = { title, column: d.id }; actions['dialog.close']() } },
})
screens.dialogs.card = nameForm('New card', 'board.add', 'Add')

// MARK: Settings

const check = (label, key) => `<label class="setting"><span>${label}</span><input type="checkbox" role="switch" data-change="settings.set" data-key-name="${key}"${state.settings[key] ? ' checked' : ''}></label>`
const slider = (label, key) => `<label class="setting"><span>${label}</span><input type="range" min="0" max="100" data-change="settings.set" data-key-name="${key}" value="${state.settings[key]}"><output aria-hidden="true">${state.settings[key]}</output></label>`
const choice = (label, key, values) => `<label class="setting"><span>${label}</span><select data-change="settings.set" data-key-name="${key}">${values.map(o => option(o, state.settings[key])).join('')}</select></label>`
/** Long enough that the settings below it have to be scrolled to. */
const shortcuts = [['New message', 'N'], ['Reply', 'R'], ['Archive', 'E'], ['Next message', 'J'], ['Previous message', 'K'], ['Search', '/'], ['New event', 'C'], ['Go to today', 'T'],
  ['Next month', 'Page Down'], ['Previous month', 'Page Up'], ['Rename file', 'F2'], ['Open file', 'Enter'], ['Go to parent folder', 'Backspace'], ['Select row', 'Space'], ['Edit row', 'F4'], ['Show help', 'F1']]
const settingTabs = {
  General: () => choice('Language', 'language', ['English', 'Deutsch', 'Español', 'Français', 'Italiano', '日本語']) + choice('Week starts on', 'weekStart', ['Monday', 'Saturday', 'Sunday']) +
    `<fieldset><legend>Time format</legend>${['12-hour', '24-hour'].map(t => `<label><input type="radio" name="time" data-change="settings.set" data-key-name="timeFormat" value="${t}"${state.settings.timeFormat === t ? ' checked' : ''}> ${t}</label>`).join('')}</fieldset>` +
    check('Save automatically', 'autoSave') + `<h2>Keyboard shortcuts</h2><dl>${shortcuts.map(([does, keys]) => `<div><dt>${does}</dt><dd>${keys}</dd></div>`).join('')}</dl><h2>Advanced</h2>` + check('Developer mode', 'developerMode') + check('Share usage data', 'shareUsage'),
  Notifications: () => check('Email notifications', 'emailNotifications') + check('Push notifications', 'pushNotifications') + check('Sounds', 'sounds') + slider('Volume', 'volume'),
  Display: () => `<fieldset><legend>Theme</legend>${['Light', 'Dark', 'Automatic'].map(t => `<label><input type="radio" name="theme" data-change="settings.set" data-key-name="theme" value="${t}"${state.settings.theme === t ? ' checked' : ''}> ${t}</label>`).join('')}</fieldset>` + slider('Brightness', 'brightness'),
  Network: () => check('Wi-Fi', 'wifi') + check('Bluetooth', 'bluetooth'),
}
screens.settings = {
  title: 'Settings',
  html(v) {
    const tab = v.tab ?? 'General'
    return page('Settings', '', `<div class="tabs" role="tablist" aria-label="Settings">${Object.keys(settingTabs).map(t => `<button role="tab" aria-selected="${t === tab}" data-do="settings.tab" data-id="${t}">${t}</button>`).join('')}</div>
      <section class="panel" role="tabpanel" aria-label="${tab}" data-key="${tab}">${settingTabs[tab]()}</section>`)
  },
}
Object.assign(actions, {
  'settings.tab': d => { state.view.tab = d.id },
  'settings.set': (d, el) => { state.settings[d.keyName] = el.type === 'checkbox' ? el.checked : el.type === 'range' ? Number(el.value) : el.value },
})

// MARK: Account

risks['account.signin'] = 'never'
screens.account = {
  title: 'Account',
  html: v => page('Account', '', `<form class="panel" data-do="account.save">${field('Display name', 'view.form.displayName', v.form?.displayName ?? state.settings.displayName)}
    <button class="primary">Save name</button></form>
    <form class="panel" data-do="account.signin"><h2>Sign in to sync</h2><p>${state.account.signedIn ? 'You are signed in.' : 'You are not signed in.'}</p>
    <label class="field"><span>User name</span><input autocomplete="off" data-bind="view.form.user" value="${esc(v.form?.user ?? '')}"></label>
    <label class="field"><span>Password</span><input type="password" autocomplete="off" data-keep value="${esc(v.password ?? '')}"></label>
    <button class="primary">Sign in</button></form>`),
}
Object.assign(actions, {
  'account.save': () => { state.settings.displayName = state.view.form?.displayName?.trim() || state.settings.displayName },
  'account.signin': () => { if (document.querySelector('[type=password]').value) state.account.signedIn = true },
})
