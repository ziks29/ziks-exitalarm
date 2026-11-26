const $ = s => document.querySelector(s);
const TXT = {
  en: { title: 'Exit log', sub: 'Disconnects and crashes. Red = left or crashed during a fight.', total: 'Total', fight: 'In fight', cuffed: 'Handcuffed', cuffedTab: 'Handcuffed', cuffedBadge: 'HANDCUFFED', crash: 'Crash / timeout', quit: 'Left',
        all: 'All', fightTab: 'In fight', crashTab: 'Crash / timeout', quitTab: 'Left', search: 'Name, character, ID or license', none: 'No entries',
        tp: 'Teleport', kind: { crash: 'Crash', timeout: 'Timeout', quit: 'Left', kick: 'Kick' }, sev: { midfight: 'IN FIGHT', combatlog: 'COMBAT LOG' },
        reason: 'Reason', fightAgo: 'fight %ds before exit', ago: '%s ago', now: 'just now', min: 'min', h: 'h', d: 'd', tped: 'Teleported' },
  ru: { title: 'Лог выходов', sub: 'Выходы и краши. Красным — вышел или упал во время драки.', total: 'Всего', fight: 'В драке', cuffed: 'В наручниках', cuffedTab: 'В наручниках', cuffedBadge: 'В НАРУЧНИКАХ', crash: 'Краш / таймаут', quit: 'Выход',
        all: 'Все', fightTab: 'В драке', crashTab: 'Краш / таймаут', quitTab: 'Выход', search: 'Имя, персонаж, ID или лицензия', none: 'Записей нет',
        tp: 'Телепорт', kind: { crash: 'Краш', timeout: 'Таймаут', quit: 'Выход', kick: 'Кик' }, sev: { midfight: 'В ДРАКЕ', combatlog: 'КОМБАТ-ЛОГ' },
        reason: 'Причина', fightAgo: 'драка за %d с до выхода', ago: '%s назад', now: 'только что', min: 'мин', h: 'ч', d: 'д', tped: 'Телепорт выполнен' },
};
let T = TXT.ru, entries = [], filter = 'all';
const esc = v => String(v == null ? '' : v).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const isFight = e => e.sev === 'midfight' || e.sev === 'combatlog';
const isRed = e => isFight(e) || !!e.cuffed;

function nui(name, data) {
  if (typeof GetParentResourceName !== 'function') return Promise.resolve({});
  return fetch(`https://${GetParentResourceName()}/${name}`, { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(data || {}) }).catch(() => {});
}
function ago(ts) {
  const s = Math.max(0, Math.floor(Date.now() / 1000 - ts));
  if (s < 60) return T.now;
  const m = Math.floor(s / 60); if (m < 60) return T.ago.replace('%s', m + ' ' + T.min);
  const h = Math.floor(m / 60); if (h < 48) return T.ago.replace('%s', h + ' ' + T.h);
  return T.ago.replace('%s', Math.floor(h / 24) + ' ' + T.d);
}
function toast(msg) { const t = $('#toast'); t.textContent = msg; t.classList.add('show'); clearTimeout(toast.t); toast.t = setTimeout(() => t.classList.remove('show'), 2200); }

function applyStatic() {
  $('#t-title').textContent = T.title; $('#t-sub').textContent = T.sub; $('#q').placeholder = T.search;
  const tabs = [['all', T.all], ['fight', T.fightTab], ['cuffed', T.cuffedTab], ['crash', T.crashTab], ['quit', T.quitTab]];
  $('#filters').innerHTML = tabs.map(t => `<button class="subtab${filter === t[0] ? ' active' : ''}" data-f="${t[0]}">${t[1]}</button>`).join('');
  document.querySelectorAll('.subtab').forEach(b => b.onclick = () => { filter = b.dataset.f; applyStatic(); render(); });
}
function matches(e) {
  if (filter === 'fight' && !isFight(e)) return false;
  if (filter === 'cuffed' && !e.cuffed) return false;
  if (filter === 'crash' && !(e.kind === 'crash' || e.kind === 'timeout')) return false;
  if (filter === 'quit' && !(e.kind === 'quit' || e.kind === 'kick')) return false;
  const q = $('#q').value.trim().toLowerCase();
  if (!q) return true;
  return [e.name, e.char, e.sid, e.lic, e.reason].some(v => String(v == null ? '' : v).toLowerCase().includes(q));
}
function render() {
  const fights = entries.filter(isFight).length, crashes = entries.filter(e => e.kind === 'crash' || e.kind === 'timeout').length;
  $('#stats').innerHTML = [[T.total, entries.length, ''], [T.fight, fights, 'red'], [T.cuffed, entries.filter(e => e.cuffed).length, 'red'], [T.crash, crashes, '']]
    .map(x => `<div class="stat ${x[2]}"><small>${x[0]}</small><strong>${x[1]}</strong></div>`).join('');
  const rows = entries.filter(matches);
  $('#list').innerHTML = rows.length ? rows.map(e => {
    const fight = isRed(e);
    const badges = `<span class="badge${fight ? ' red' : ''}">${esc(T.kind[e.kind] || e.kind)}</span>` + (isFight(e) ? `<span class="badge red">${esc(T.sev[e.sev] || e.sev)}</span>` : '') + (e.cuffed ? `<span class="badge red">${T.cuffedBadge}</span>` : '');
    const sub = [new Date(e.t * 1000).toLocaleString() + ' · ' + ago(e.t), e.char ? esc(e.char) : null,
      '<span class="mono">' + esc(e.lic) + '</span>', e.combatAgo != null ? T.fightAgo.replace('%d', e.combatAgo) : null, e.reason ? T.reason + ': ' + esc(e.reason) : null].filter(Boolean).join(' · ');
    return `<div class="row${fight ? ' fight' : ''}"><div class="row-main"><div class="row-title">${esc(e.name)} <span class="cap">${esc(e.sid)}</span>${badges}</div><div class="row-sub">${sub}</div></div>` +
      `<div class="row-actions"><button class="btn${fight ? ' accent' : ''}" data-id="${e.id}"><svg class="ic"><use href="#i-pin"/></svg>${T.tp}</button></div></div>`;
  }).join('') : `<div class="empty">${T.none}</div>`;
  document.querySelectorAll('.row-actions .btn').forEach(b => b.onclick = async () => { await nui('exitlogTp', { id: +b.dataset.id }); });
}

window.addEventListener('message', e => {
  const d = e.data || {};
  if (d.action === 'open') { T = TXT[d.locale] || TXT.en; entries = d.entries || []; filter = 'all'; $('#q').value = ''; applyStatic(); render(); $('#app').classList.remove('hidden'); }
  if (d.action === 'data') { entries = d.entries || []; render(); }
  if (d.action === 'close') $('#app').classList.add('hidden');
  if (d.action === 'toast') toast(d.text || T.tped);
});
$('#q').addEventListener('input', render);
$('#close').onclick = () => nui('exitlogClose');
$('#reload').onclick = () => nui('exitlogRefresh');
window.addEventListener('keydown', e => { if (e.key === 'Escape') nui('exitlogClose'); });
applyStatic();
if (typeof GetParentResourceName === 'undefined') { // browser preview
  const n = Math.floor(Date.now() / 1000);
  entries = [
    { id: 3, t: n - 40, name: 'ziks', char: 'Zak Winston', sid: 12, lic: 'license:ab12cd', kind: 'quit', sev: 'combatlog', combatAgo: 8, reason: 'Exiting' },
    { id: 2, t: n - 600, name: 'crystal', char: 'Crystal Hale', sid: 7, lic: 'license:99ff01', kind: 'crash', sev: 'midfight', combatAgo: 3, reason: 'Game crashed: GPU hang' },
    { id: 1, t: n - 5400, name: 'mike', char: 'Mike Ross', sid: 21, lic: 'license:55aa77', kind: 'timeout', sev: 'normal', reason: 'Timed out after 60 seconds.' },
  ];
  render(); $('#app').classList.remove('hidden');
}
