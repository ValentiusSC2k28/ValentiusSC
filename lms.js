/**
 * lms.js — Last Man Standing: room list, lobby (with nicknames), the game, chat, results.
 *
 * How the game works (all rules run in the database, setup.sql → hh_room_*):
 * - Everyone has attack tokens. 1 token takes 1 life. Rounds are timed and each
 *   new round gives +1 token.
 * - Each round, every regular player is dealt 2 of Shield / Redirect / Supply drop
 *   and picks 1. Everyone can Investigate once per game. Tokens can be traded for
 *   lives at any time.
 * - Attacking a bad egg or someone with Redirect bounces back to the attacker, and
 *   the attacker cannot tell which. Other players' lives are never shown.
 * - When only a few regular players are left, anyone who doesn't attack in a round
 *   loses a life (the no-hiding rule).
 * This file only shows things and sends taps.
 */

const LMS = {
  code: null, data: null, events: [], chat: [], lastEv: 0, lastChat: 0, selected: null,
  tab: 'feed', showRole: true, lastStatus: null, tick: null, loaded: false,

  ABIL: {
    shield: { name: 'Shield', icon: 'shield', text: 'Blocks the first attack on you this round.' },
    redirect: { name: 'Redirect', icon: 'redirect', text: 'The first attack on you this round bounces back to the attacker.' },
    supply: { name: 'Supply drop', icon: 'supply', text: 'Get extra attack tokens right now.' },
  },

  reset() {
    Object.assign(this, { code: null, data: null, events: [], chat: [], lastEv: 0, lastChat: 0, selected: null, tab: 'feed', showRole: true, lastStatus: null, loaded: false });
    clearInterval(this.tick); this.tick = null;
  },

  // ─── Rules form (players creating a room, and admins) ────────────────────
  rulesForm(r) {
    const s = Settings.get().lms;
    const d = { ...s.defaults, ...(r || {}) };
    const sel = (name, opts, v) => `<select class="input" name="${name}">${opts.map((o) => `<option value="${o}" ${Number(v) === o ? 'selected' : ''}>${o} seconds</option>`).join('')}</select>`;
    return `<div class="field"><label class="field-label" for="r-name">Room name</label><input class="input" id="r-name" name="name" maxlength="40" value="Last Man Standing"/></div>
      <div class="grid2">
        <div class="field"><label class="field-label" for="r-max">Max players</label><input class="input" id="r-max" name="max" type="number" min="3" max="${s.maxPlayers}" value="${Math.min(30, s.maxPlayers)}"/></div>
        <div class="field"><label class="field-label" for="r-lives">Lives each</label><input class="input" id="r-lives" name="lives" type="number" min="1" max="20" value="${d.lives}"/></div>
        <div class="field"><label class="field-label">Round length</label>${sel('round_seconds', [45, 60, 90, 120], d.round_seconds)}</div>
        <div class="field"><label class="field-label" for="r-tok">Starting tokens <small class="muted">(0 = automatic)</small></label><input class="input" id="r-tok" name="tokens_start" type="number" min="0" max="99" value="${d.tokens_start}"/></div>
        <div class="field"><label class="field-label" for="r-bad">Bad eggs <small class="muted">(0 = automatic)</small></label><input class="input" id="r-bad" name="bad_eggs" type="number" min="0" max="20" value="${d.bad_eggs}"/></div>
        <div class="field"><label class="field-label" for="r-blives">Bad eggs' lives <small class="muted">(0 = unlimited)</small></label><input class="input" id="r-blives" name="bad_lives" type="number" min="0" max="50" value="${d.bad_lives || 0}"/></div>
        <div class="field"><label class="field-label" for="r-trade">Tokens for 1 life (trade)</label><input class="input" id="r-trade" name="trade_cost" type="number" min="1" max="20" value="${d.trade_cost}"/></div>
      </div>
      <p class="muted small">Automatic tokens: half the players, at least ${esc(d.tokens_min)} and at most ${esc(d.tokens_max)}. Everyone gets +${esc(d.tokens_per_round)} each round.</p>
      <label class="switch"><input type="checkbox" name="nicknames" ${d.nicknames ? 'checked' : ''}/> Nicknames (everyone picks one; real names shown at the end)</label>
      <label class="switch"><input type="checkbox" name="no_hiding" ${d.no_hiding ? 'checked' : ''}/> No hiding: when ${esc(d.no_hiding_at)} or fewer are left, anyone who doesn't attack in a round loses a life</label>
      <label class="switch"><input type="checkbox" name="chat" ${d.chat ? 'checked' : ''}/> Group chat on</label>
      <label class="switch"><input type="checkbox" name="is_public" checked/> Show this room in the public list</label>`;
  },
  readRules(form) {
    const n = (k) => Number(form[k].value);
    return { lives: n('lives'), bad_eggs: n('bad_eggs'), bad_lives: n('bad_lives'), round_seconds: n('round_seconds'), tokens_start: n('tokens_start'),
      trade_cost: n('trade_cost'), nicknames: form.nicknames.checked, no_hiding: form.no_hiding.checked, chat: form.chat.checked };
  },
  rulesLine(rules) {
    if (!rules) return '';
    return [`${rules.lives} lives each`, `${rules.round_seconds || 60}s rounds`,
      rules.tokens_start > 0 ? `${rules.tokens_start} starting tokens` : 'automatic tokens',
      `${rules.trade_cost || 3} tokens = 1 life`,
      rules.bad_eggs > 0 ? `${rules.bad_eggs} bad egg(s)` : 'bad eggs: automatic',
      rules.bad_lives > 0 ? `bad eggs have ${rules.bad_lives} lives` : 'bad eggs cannot be knocked out',
      rules.nicknames ? 'nicknames on' : 'real names', rules.no_hiding !== false ? 'no hiding' : '', rules.chat ? 'chat on' : 'chat off'].filter(Boolean).join(' · ');
  },

  // ─── Room list ───────────────────────────────────────────────────────────
  listHtml() {
    const s = Settings.get();
    return `<h1 class="h1 page-title">${esc(T('lmsTitle'))}</h1>
      <section class="card"><div class="rich">${rich(T('lmsIntro'))}</div>
        <form class="inline-form" data-submit="lms.joinCode"><label class="sr" for="lms-code">${esc(T('lmsJoinCode'))}</label>
          <input class="input code-in" id="lms-code" name="code" maxlength="4" placeholder="CODE" autocomplete="off" autocapitalize="characters"/>
          <button class="btn btn-primary">${esc(T('lmsJoinCode'))}</button></form>
        ${s.lms.playersCanCreate ? `<button class="btn btn-gold btn-block" data-act="lms.createOpen">${esc(T('lmsCreate'))}</button>` : ''}
      </section>
      <section id="lms-rooms"><div class="skeleton"></div></section>`;
  },
  async loadRooms() {
    const box = $('#lms-rooms'); if (!box) return;
    const rooms = await DB.lms.list(App.token);
    box.innerHTML = rooms.length ? rooms.map((r) => `<a class="card room-card" href="#/lms/${esc(r.code)}">
        <div class="grow"><strong>${esc(r.name)}</strong><br><small class="muted">${r.host ? 'Moderator: ' + esc(r.host) + ' · ' : ''}Code ${esc(r.code)}${r.nicknames ? ' · nicknames' : ''}</small></div>
        <span class="tag ${r.status === 'live' ? 'tag-live' : ''}">${r.status === 'live' ? 'Playing' : 'Lobby'}</span>
        <span class="count">${r.count}/${r.max}</span></a>`).join('')
      : `<p class="muted center">${esc(T('lmsNoRooms'))}</p>`;
  },

  // ─── Inside a room ───────────────────────────────────────────────────────
  roomHtml() {
    return `<div class="room">
      <div id="lms-head"></div>
      <div id="lms-main"><div class="skeleton"></div></div>
      <div class="seg" role="tablist">
        <button class="seg-btn ${this.tab === 'feed' ? 'on' : ''}" data-act="lms.tab" data-tab="feed">Feed</button>
        <button class="seg-btn ${this.tab === 'chat' ? 'on' : ''}" data-act="lms.tab" data-tab="chat">Chat <span id="chat-badge" class="badge" hidden></span></button>
      </div>
      <section class="card log-card"><ul class="log" id="lms-feed" ${this.tab === 'feed' ? '' : 'hidden'}></ul>
        <div id="lms-chat-box" ${this.tab === 'chat' ? '' : 'hidden'}><ul class="log chat" id="lms-chat"></ul>
          <form class="chat-form" data-submit="lms.chat"><label class="sr" for="chat-in">Message</label><input class="input" id="chat-in" name="body" maxlength="300" autocomplete="off" placeholder="${esc(T('lmsChatPlaceholder'))}"/>
          <button class="icon-btn send" aria-label="Send">${ICON('send')}</button></form></div></section>
      <div class="btn-row"><a class="btn btn-ghost" href="#/lms">All rooms</a><button class="btn btn-ghost" data-act="lms.leave">Leave room</button></div>
    </div>`;
  },
  async poll() {
    if (!this.code) return;
    const d = await DB.lms.poll(App.token, this.code, this.lastEv, this.lastChat);
    App.offset = Date.parse(d.now) - Date.now();
    const first = !this.loaded; this.loaded = true;
    this.data = d;
    if (d.events.length) {
      this.events.push(...d.events); this.lastEv = d.events[d.events.length - 1].id; this.appendFeed(d.events);
      if (!first) d.events.filter((e) => e.private).forEach((e) => {
        toast(e.body, e.kind === 'me-bad' ? 'error' : e.kind === 'me-good' ? 'good' : 'info', 5000);
        if (navigator.vibrate) navigator.vibrate(e.kind === 'me-bad' ? [90, 60, 90] : 40);
      });
    }
    if (d.chat.length) { this.chat.push(...d.chat); this.lastChat = d.chat[d.chat.length - 1].id; this.appendChat(d.chat); }
    if (this.lastStatus === 'lobby' && d.room.status === 'live' && d.me.in) { this.showRole = true; this.roleSplash(d); }
    if (d.room.status === 'live' && this.lastStatus && this.lastStatus !== 'live') this.selected = null;
    if (this.selected && !d.players.some((p) => p.id === this.selected && p.alive)) this.selected = null;
    this.lastStatus = d.room.status;
    this.draw();
  },
  roleSplash(d) {
    const bad = d.me.role === 'bad';
    modal(`<div class="role-splash ${bad ? 'bad' : 'good'}"><p class="eyebrow">Game ${esc(d.room.game)} started</p><h2 class="h1">${esc(bad ? T('lmsRoleBad') : T('lmsRolePlayer'))}</h2>
      <p>${esc(bad ? T('lmsRoleBadNote') : T('lmsRolePlayerNote'))}</p><p><strong>${d.me.tokens}</strong> attack tokens to start.</p><p class="muted small">Keep your screen hidden from others.</p>
      <button class="btn btn-primary btn-block" data-act="modal.close">Got it</button></div>`);
  },
  me() { return (this.data && this.data.me) || {}; },
  selfId() { return App.me && App.me.id; },

  draw() {
    const d = this.data; if (!d || !$('#lms-head')) return;
    const r = d.room, me = d.me, status = r.status;
    const alive = d.players.filter((p) => p.alive).length;
    $('#lms-head').innerHTML = `<div class="room-head card">
      <div class="grow"><p class="eyebrow">${esc(T('lmsTitle'))}${r.game ? ' · Game ' + esc(r.game) : ''}</p><h1 class="h2">${esc(r.name)}</h1>
      <small class="muted">Code <strong class="code">${esc(r.code)}</strong> · ${d.players.length}/${r.max} players${r.host ? ' · Moderator: ' + esc(r.host) : ''}</small></div>
      <span class="tag ${status === 'live' ? 'tag-live' : ''}">${status === 'live' ? alive + ' standing' : status === 'ended' ? 'Finished' : status === 'closed' ? 'Closed' : 'Lobby'}</span></div>`;
    let html = '';
    if (!me.in) {
      html = status === 'lobby' ? `<button class="btn btn-gold btn-block btn-big" data-act="lms.join">Join this room</button><p class="muted small center">${esc(this.rulesLine(r.rules))}</p>`
        : `<p class="notice">You are watching. ${status === 'live' ? 'Join the next game when it returns to the lobby.' : ''}</p>${status === 'ended' ? this.results(d) : ''}`;
    } else if (status === 'lobby') {
      html = this.lobby(d);
    } else if (status === 'live') {
      html = this.live(d);
    } else if (status === 'ended') {
      html = this.results(d) + (me.is_host ? `<div class="btn-row center"><button class="btn btn-gold" data-act="lms.again">Play again</button><button class="btn btn-ghost" data-act="lms.close">Close room</button></div>`
        : '<p class="muted small center">Waiting for the moderator: play again or close.</p>');
    } else { html = `<p class="notice">This room is closed. <a href="#/lms">See other rooms</a></p>`; }
    const keep = $('#lms-main input:focus');
    if (keep) return this.timers();   // don't wipe a field the player is typing in
    $('#lms-main').innerHTML = html;
    this.timers();
  },

  lobby(d) {
    const r = d.room, me = d.me, nick = !!r.rules.nicknames;
    const missing = nick ? d.players.filter((p) => !p.has_nick).length : 0;
    return `<section class="card">
        ${nick ? `<div class="nick-box"><p class="field-label">Your nickname in this room</p>
          ${me.nickname ? `<p class="nick-now"><strong>${esc(me.nickname)}</strong></p>` : `<p class="small">Everyone plays under a nickname. Real names are shown when the game ends.</p>`}
          <form class="inline-form" data-submit="lms.nick"><label class="sr" for="nick-in">Nickname</label><input class="input" id="nick-in" name="nick" maxlength="20" placeholder="${me.nickname ? 'Change nickname' : 'Choose a nickname'}" autocomplete="off"/>
          <button class="btn btn-primary">${me.nickname ? 'Change' : 'Save'}</button></form></div>` : ''}
        <h2 class="h3">In the room (${d.players.length})</h2>
        <ul class="grid-players lobby">${d.players.map((p) => `<li class="gp ${p.has_nick || !nick ? '' : 'waiting'}">${esc(p.name)}</li>`).join('')}</ul>
        <p class="muted small">${esc(this.rulesLine(r.rules))}</p>
      </section>
      <section class="card center"><p class="big-wait">${esc(T('lmsWaiting'))}</p>
        ${me.is_host ? `<p class="muted small">You are the moderator (you play too). Ask the room: real names or nicknames?</p>
          <div class="btn-row center"><button class="btn small ${nick ? 'btn-ghost' : 'btn-primary'}" data-act="lms.nickmode" data-on="0">Real names</button><button class="btn small ${nick ? 'btn-primary' : 'btn-ghost'}" data-act="lms.nickmode" data-on="1">Nicknames</button></div>
          <button class="btn btn-gold btn-block btn-big" data-act="lms.start" ${missing ? 'disabled' : ''}>${missing ? `Waiting for ${missing} nickname${missing === 1 ? '' : 's'}…` : `Start the game (${d.players.length} players)`}</button>` : ''}
      </section>`;
  },

  live(d) {
    const r = d.room, me = d.me, bad = me.role === 'bad', rules = r.rules;
    const unlimited = bad && !Number(rules.bad_lives || 0);
    const cost = Number(rules.trade_cost || 3);
    const hearts = unlimited ? '<span class="small">Unlimited lives</span>' : `<span class="hearts">${Array.from({ length: Math.max(me.lives, 0) }, () => ICON('heart', 'ic heart')).join('')}</span>`;
    // Round bar
    let html = `<section class="round-bar ${r.no_hiding ? 'danger' : ''}"><div><strong>Round ${esc(r.turn)}</strong>${r.no_hiding ? ' · <span class="nohide">NO HIDING</span>' : ''}</div>
      <div class="round-time" data-ends="${esc(r.turn_ends_at || '')}">${this.left(r.turn_ends_at)}</div></section>`;
    if (r.no_hiding && me.alive && !bad && !me.attacked_turn) html += `<p class="notice danger-note">${esc(T('lmsNoHiding'))}</p>`;
    if (!me.alive) return html + `<p class="notice">${esc(T('lmsOut'))} You can still watch the feed${rules.ghost_chat ? ' and chat' : ''}.</p>` + this.grid(d, false);

    // My status (tap to hide)
    html += this.showRole ? `<button class="card role-card ${bad ? 'bad' : 'good'}" data-act="lms.role">
        <strong>${esc(bad ? T('lmsRoleBad') : T('lmsRolePlayer'))}</strong>
        <div class="my-stats">${hearts}<span class="tokens">${ICON('coin', 'ic')} ${me.tokens} token${me.tokens === 1 ? '' : 's'}</span></div>
        ${me.shield ? '<span class="tag tag-free">Shield up</span>' : ''}${me.redirect ? '<span class="tag tag-free">Redirect ready</span>' : ''}
        <small>Tap to hide</small></button>`
      : `<button class="card role-card hidden-role" data-act="lms.role">Tap to see your role, lives and tokens</button>`;

    // This round's ability
    if (!bad && rules.abilities !== false) {
      if (me.ability) {
        const a = this.ABIL[me.ability];
        html += `<section class="card ability-card used"><p class="eyebrow">This round</p><p>${ICON(a.icon, 'ic')} <strong>${esc(a.name)}</strong> ${me.ability === 'shield' ? (me.shield ? '· up' : '· used up') : me.ability === 'redirect' ? (me.redirect ? '· ready' : '· used up') : '· tokens added'}</p></section>`;
      } else if (me.offer && me.offer.length) {
        html += `<section class="card ability-card"><p class="eyebrow">Pick 1 ability for this round</p><div class="abil-row">${me.offer.map((k) => { const a = this.ABIL[k]; return `
          <button class="abil" data-act="lms.ability" data-k="${k}">${ICON(a.icon, 'ic')}<strong>${esc(a.name)}</strong><small>${esc(k === 'supply' ? `+${rules.supply_tokens || 2} attack tokens right now.` : a.text)}</small></button>`; }).join('')}</div></section>`;
      }
    }
    // Investigation result
    if (me.investigate) {
      const inv = me.investigate;
      html += inv.bad == null
        ? `<section class="card inv-card"><p>${ICON('eye', 'ic')} Investigating <strong>${esc(inv.target)}</strong>… result in <span data-until="${esc(inv.ready_at)}">${this.left(inv.ready_at)}</span></p></section>`
        : `<section class="card inv-card ${inv.bad ? 'bad' : 'good'}"><p>${ICON('eye', 'ic')} <strong>${esc(inv.target)}</strong> ${inv.bad ? 'IS a bad egg.' : 'is NOT a bad egg.'}</p><small class="muted">Only you can see this.</small></section>`;
    }
    html += this.grid(d, true);
    // Action bar
    const sel = d.players.find((p) => p.id === this.selected && p.alive);
    const canInv = !bad && !me.investigate;
    html += `<div class="attack-bar">
      <button class="btn btn-coral btn-big grow" id="attack-btn" data-act="lms.attack" ${sel && me.tokens > 0 ? '' : 'disabled'}>${me.tokens <= 0 ? 'No tokens left' : sel ? `${esc(T('lmsAttack'))} ${esc(sel.name)}` : 'Pick someone'}</button>
      ${canInv ? `<button class="btn btn-ghost" data-act="lms.investigate" ${sel ? '' : 'disabled'} title="Once per game">${ICON('eye', 'ic')} Investigate</button>` : ''}</div>
      <div class="btn-row center"><button class="btn btn-ghost small" data-act="lms.trade" ${me.tokens >= cost ? '' : 'disabled'}>Trade ${cost} tokens → 1 life</button></div>`;
    if (me.is_host) html += '<div class="btn-row"><button class="btn btn-ghost small" data-act="lms.end">End game (no winner)</button></div>';
    return html;
  },

  grid(d, pickable) {
    const myId = this.selfId();
    const list = d.players.filter((p) => p.id !== myId);
    return `<section class="card"><h2 class="h3">Players <small class="muted">${list.filter((p) => p.alive).length} still in</small></h2>
      <ul class="grid-players">${list.map((p) => { const t = App.team(p.team_id); return `<li><button class="gp ${p.alive ? '' : 'out'} ${this.selected === p.id ? 'sel' : ''}"
        ${p.alive && pickable ? '' : 'disabled'} data-act="lms.pick" data-id="${esc(p.id)}" ${t ? `style="--c:${esc(t.color)}"` : ''}>${t ? '<span class="dot"></span>' : ''}${esc(p.name)}</button></li>`; }).join('')}</ul></section>`;
  },

  results(d) {
    const r = d.room, res = d.results || [];
    const reveal = res.some((x) => x.role);
    return `<section class="card center win-card">${ICON('crown', 'ic big')}<h2 class="h2">${r.winner ? esc(r.winner) + ' wins!' : 'No winner this game'}</h2>
        ${r.winner && r.winner_real && r.winner_real !== r.winner ? `<p>That was <strong>${esc(r.winner_real)}</strong>!</p>` : ''}</section>
      <section class="card"><h2 class="h3">Game stats</h2><div class="table-wrap"><table class="table results">
        <thead><tr><th>#</th><th>Player</th>${reveal ? '<th>Role</th>' : ''}<th title="Attacks made">Atk</th><th title="Lives taken">Hits</th><th title="Players knocked out">KOs</th><th title="Attacks that bounced back">Bounced</th><th title="Trades for lives">Trades</th></tr></thead>
        <tbody>${res.map((x) => { const t = App.team(x.team_id); return `<tr class="${x.role === 'bad' ? 'bad-row' : ''}"><td>${x.place || '–'}</td>
          <td><span class="dot" style="background:${esc(t ? t.color : '#999')}"></span> <strong>${esc(x.name)}</strong>${x.nickname && x.nickname !== x.name ? `<br><small class="muted">as ${esc(x.nickname)}</small>` : ''}</td>
          ${reveal ? `<td>${x.role === 'bad' ? '<span class="tag">bad egg</span>' : ''}</td>` : ''}<td>${x.attacks}</td><td>${x.hits}</td><td>${x.kills}</td><td>${x.bounced}</td><td>${x.trades}</td></tr>`; }).join('')}</tbody></table></div></section>`;
  },

  left(iso) {
    if (!iso) return '–';
    const n = Math.max(0, Math.ceil((Date.parse(iso) - App.serverNow()) / 1000));
    return `${Math.floor(n / 60)}:${String(n % 60).padStart(2, '0')}`;
  },
  timers() {
    clearInterval(this.tick);
    this.tick = setInterval(() => {
      if (!$('#lms-main')) return clearInterval(this.tick);
      $$('#lms-main [data-ends], #lms-main [data-until]').forEach((el) => {
        const iso = el.dataset.ends || el.dataset.until; if (!iso) return;
        el.textContent = this.left(iso);
        if (Date.parse(iso) <= App.serverNow() && !el.dataset.fired) { el.dataset.fired = '1'; setTimeout(() => this.poll().catch(() => {}), 600); }
      });
      const me = this.me(), btn = $('#attack-btn');
      if (btn && me.next_attack_at && me.tokens > 0) {
        const w = Math.ceil((Date.parse(me.next_attack_at) - App.serverNow()) / 1000);
        if (w > 0) { btn.disabled = true; btn.textContent = `Wait ${w}s`; btn.dataset.wait = '1'; }
        else if (btn.dataset.wait) { delete btn.dataset.wait; this.draw(); }
      }
    }, 500);
  },
  appendFeed(items) {
    const ul = $('#lms-feed'); if (!ul) return;
    ul.insertAdjacentHTML('afterbegin', items.slice().reverse().map((e) => `<li class="ev ev-${esc(e.kind)} ${e.private ? 'ev-private' : ''}"><span>${e.private ? '<b>You:</b> ' : ''}${esc(e.body)}</span><small class="muted">${esc(timeAgo(e.at))}</small></li>`).join(''));
    while (ul.children.length > 200) ul.lastElementChild.remove();
  },
  appendChat(items) {
    const ul = $('#lms-chat'); if (!ul) return;
    ul.insertAdjacentHTML('beforeend', items.map((m) => { const t = App.team(m.team_id); return `<li class="msg ${m.mine ? 'mine' : ''}"><span class="who" style="color:${esc(t ? t.color : 'inherit')}">${esc(m.name)}</span> ${esc(m.body)}</li>`; }).join(''));
    while (ul.children.length > 200) ul.firstElementChild.remove();
    ul.scrollTop = ul.scrollHeight;
    if (this.tab !== 'chat') { const b = $('#chat-badge'); if (b) { b.hidden = false; b.textContent = Number(b.textContent || 0) + items.filter((m) => !m.mine).length || ''; if (!b.textContent) b.hidden = true; } }
  },
};

ICONS.coin = '<circle cx="12" cy="12" r="8"/><path d="M12 8v8M9.5 10h4a1.5 1.5 0 0 1 0 3h-3a1.5 1.5 0 0 0 0 3h4"/>';
ICONS.eye = '<path d="M2 12s4-7 10-7 10 7 10 7-4 7-10 7S2 12 2 12z"/><circle cx="12" cy="12" r="3"/>';
ICONS.shield = '<path d="M12 3l8 3v6c0 5-3.5 8-8 9-4.5-1-8-4-8-9V6z"/>';
ICONS.redirect = '<path d="M4 12a8 8 0 0 1 14-5.3M20 4v5h-5M20 12a8 8 0 0 1-14 5.3M4 20v-5h5"/>';
ICONS.supply = '<path d="M3 8l9-5 9 5-9 5zM3 8v8l9 5 9-5V8M12 13v8"/>';

VIEWS.lms = {
  keepOnSettings: true,
  render(params) {
    const code = (params[0] || '').toUpperCase();
    if (code !== LMS.code) LMS.reset();
    LMS.code = code || null;
    return code ? LMS.roomHtml() : LMS.listHtml();
  },
  mounted() {
    if (LMS.code) {
      LMS.appendFeed(LMS.events); LMS.appendChat(LMS.chat); LMS.draw();
      Poll.every('room', () => Settings.get().poll.room, () => LMS.poll().catch((e) => {
        if (/sign in again/i.test(e.message)) App.signOutLocal(); else if (/not found/i.test(e.message)) { toast('That room no longer exists.', 'error'); App.go('#/lms'); }
      }));
    } else {
      Poll.every('rooms', () => 5, () => LMS.loadRooms());
    }
  },
  unmount() { Poll.stop('room'); Poll.stop('rooms'); clearInterval(LMS.tick); },
};

Object.assign(ACTIONS, {
  'lms.createOpen': () => {
    const s = Settings.get().lms;
    modal(`<form data-submit="lms.create"><h2 class="h2">${esc(T('lmsCreate'))}</h2>
      ${s.playersCanSetRules ? LMS.rulesForm() : `<div class="field"><label class="field-label" for="r-name">Room name</label><input class="input" id="r-name" name="name" maxlength="40" value="Last Man Standing"/></div>
        <label class="switch"><input type="checkbox" name="nicknames"/> Nicknames</label><label class="switch"><input type="checkbox" name="is_public" checked/> Show in the public list</label>`}
      <p class="muted small">You will be the moderator, and you play too.</p>
      <div class="btn-row end"><button type="button" class="btn btn-ghost" data-act="modal.close">Cancel</button><button class="btn btn-gold">Create</button></div></form>`);
  },
  'lms.tab': (el) => {
    LMS.tab = el.dataset.tab;
    $$('.seg-btn').forEach((b) => b.classList.toggle('on', b === el));
    $('#lms-feed').hidden = LMS.tab !== 'feed'; $('#lms-chat-box').hidden = LMS.tab !== 'chat';
    if (LMS.tab === 'chat') { const b = $('#chat-badge'); b.hidden = true; b.textContent = ''; const ul = $('#lms-chat'); ul.scrollTop = ul.scrollHeight; }
  },
  'lms.role': () => { LMS.showRole = !LMS.showRole; LMS.draw(); },
  'lms.pick': (el) => { LMS.selected = LMS.selected === el.dataset.id ? null : el.dataset.id; LMS.draw(); },
  'lms.join': (el) => guard(el, async () => { await DB.lms.join(App.token, LMS.code); await LMS.poll(); }),
  'lms.start': (el) => guard(el, async () => { await DB.lms.start(App.token, LMS.code); await LMS.poll(); }),
  'lms.nickmode': (el) => guard(el, async () => { await DB.lms.control(App.token, LMS.code, el.dataset.on === '1' ? 'nicknames_on' : 'nicknames_off'); await LMS.poll(); }),
  'lms.again': (el) => guard(el, async () => { await DB.lms.control(App.token, LMS.code, 'again'); await LMS.poll(); }),
  'lms.end': async (el) => { if (await confirmBox('End this game with no winner?', 'End game')) guard(el, async () => { await DB.lms.control(App.token, LMS.code, 'end'); await LMS.poll(); }); },
  'lms.close': async (el) => { if (await confirmBox('Close this room for everyone?', 'Close room')) guard(el, async () => { await DB.lms.control(App.token, LMS.code, 'close'); App.go('#/lms'); }); },
  'lms.leave': async (el) => {
    const live = LMS.data && LMS.data.room.status === 'live' && LMS.data.me.alive;
    if (live && !(await confirmBox('Leaving now counts as being knocked out. Leave?', 'Leave'))) return;
    guard(el, async () => { await DB.lms.leave(App.token, LMS.code); App.go('#/lms'); });
  },
  'lms.attack': (el) => guard(el, async () => {
    if (!LMS.selected) return;
    const res = await DB.lms.attack(App.token, LMS.code, LMS.selected);
    toast(res.message, res.result === 'bounced' ? 'error' : 'info', 4000);
    if (navigator.vibrate) navigator.vibrate(res.result === 'bounced' ? [90, 60, 90] : 40);
    LMS.selected = null;
    await LMS.poll();
  }),
  'lms.ability': (el) => guard(el, async () => { const r = await DB.lms.ability(App.token, LMS.code, el.dataset.k); toast(r.message, 'good', 4500); await LMS.poll(); }),
  'lms.investigate': async (el) => {
    const p = LMS.data && LMS.data.players.find((x) => x.id === LMS.selected); if (!p) return;
    if (!(await confirmBox(`Investigate ${p.name}? You can only investigate once per game. Only you will see the result, after ${LMS.data.room.rules.investigate_delay ?? 60} seconds.`, 'Investigate'))) return;
    guard(el, async () => { const r = await DB.lms.investigate(App.token, LMS.code, p.id); toast(r.message, 'info', 5000); LMS.selected = null; await LMS.poll(); });
  },
  'lms.trade': async (el) => {
    const cost = Number((LMS.data && LMS.data.room.rules.trade_cost) || 3);
    if (!(await confirmBox(`Trade ${cost} attack tokens for 1 extra life?`, 'Trade'))) return;
    guard(el, async () => { const r = await DB.lms.trade(App.token, LMS.code); toast(r.message, 'good'); await LMS.poll(); });
  },
});
Object.assign(SUBMITS, {
  'lms.joinCode': (form, btn) => guard(btn, async () => {
    const code = form.code.value.trim().toUpperCase(); if (code.length !== 4) return toast('Room codes have 4 letters.', 'error');
    await DB.lms.join(App.token, code); App.go('#/lms/' + code);
  }),
  'lms.create': (form, btn) => guard(btn, async () => {
    const s = Settings.get().lms;
    const rules = s.playersCanSetRules ? LMS.readRules(form) : { nicknames: form.nicknames.checked };
    const max = form.max ? Number(form.max.value) : s.maxPlayers;
    const res = await DB.lms.create(App.token, form.name.value, form.is_public.checked, max, rules);
    closeModal(); App.go('#/lms/' + res.code);
  }),
  'lms.nick': (form, btn) => guard(btn, async () => {
    const v = form.nick.value.trim(); if (!v) return;
    const r = await DB.lms.nick(App.token, LMS.code, v); form.nick.value = ''; document.activeElement.blur();
    toast(`Your nickname is ${r.nickname}.`, 'good'); await LMS.poll();
  }),
  'lms.chat': (form, btn) => guard(btn, async () => {
    const v = form.body.value.trim(); if (!v) return;
    await DB.lms.chat(App.token, LMS.code, v); form.body.value = ''; await LMS.poll();
  }),
});
