/**
 * hunt.js — the treasure hunt screen.
 *
 * Every team member sees the same clue, progress and race. Only the team's
 * Navigator, on their Navigator phone, can scan, type passwords and use hints.
 * All rules (order, penalties, the 30-second lock) are enforced in the database
 * (setup.sql → hh_hunt_*). Admins write every clue, question and riddle in
 * Admin → Treasure hunt.
 */

const Hunt = {
  data: null, scanner: null, tick: null, lastStep: null, lastStage: null,

  nav() { return (this.data && this.data.nav_name) || Settings.get().hunt.navigatorName || 'Navigator'; },
  canAct() { const n = this.data && this.data.navigator; return !!(n && n.is_me && n.this_phone); },

  async load() {
    const d = await DB.hunt.view(App.token);
    App.offset = Date.parse(d.now) - Date.now();
    const moved = this.data && this.data.team_id === d.team_id && (d.step > this.lastStep || (d.done && this.lastStage !== 'done'));
    this.data = d;
    if (moved) this.celebrate(d);
    this.lastStep = d.step; this.lastStage = d.stage;
    const pending = LS.get('hh:pendingScan');
    if (pending && d.started) {
      LS.del('hh:pendingScan');
      if (this.canAct()) { await this.scan(pending); return; }
      toast(`Only your ${this.nav()} can scan codes for the team.`, 'info', 5000);
    }
    this.draw();
  },
  celebrate(d) {
    const team = App.team(d.team_id);
    if (Settings.get().appearance.confetti) Confetti.burst([team ? team.color : '#fff', Settings.get().appearance.gold, '#ffffff']);
    if (navigator.vibrate) navigator.vibrate([60, 40, 60]);
    toast(d.done ? T('huntDoneTitle') : `Clue ${d.step + 1} unlocked!`, 'good', 4000);
  },
  async scan(code) {
    const res = await DB.hunt.scan(App.token, code);
    toast(res.message, res.ok ? 'good' : res.taken ? 'info' : 'error', 5000);
    if (navigator.vibrate) navigator.vibrate(res.ok ? 60 : [80, 60, 80]);
    await this.load();
  },

  // ─── Drawing ─────────────────────────────────────────────────────────────
  draw() {
    const d = this.data, box = $('#hunt'); if (!d || !box) return;
    const state = d.state || {}, team = App.team(d.team_id), navName = this.nav();
    const typing = document.activeElement && box.contains(document.activeElement) && document.activeElement.tagName === 'INPUT';
    if (typing) { const r = $('#hunt-race'); if (r) r.innerHTML = this.race(d); const t = $('#hunt-trail'); if (t) t.innerHTML = this.trail(d); return; }

    let main = '';
    const left = (iso) => Math.max(0, Math.ceil((Date.parse(iso) - App.serverNow()) / 1000));
    if (state.status === 'ended') {
      main = `<section class="card center hunt-card">${ICON('crown', 'ic big')}<p class="big-wait">${esc(T('huntOver'))}</p></section>`;
    } else if (state.status === 'paused') {
      main = `<section class="card center hunt-card"><p class="big-wait">${esc(T('huntPaused'))}</p></section>`;
    } else if (!d.started) {
      main = state.status === 'live' && state.starts_at
        ? `<section class="card center hunt-card"><p class="eyebrow">${esc(T('huntStartsIn'))}</p><p class="countdown" data-until="${esc(state.starts_at)}">${this.mmss(left(state.starts_at))}</p></section>`
        : `<section class="card center hunt-card">${ICON('map', 'ic big')}<p class="big-wait">${esc(T('huntWaiting', { nav: navName }))}</p></section>`;
    } else if (!d.total) {
      main = `<section class="card center hunt-card"><p class="big-wait">${esc(T('huntNoClues'))}</p></section>`;
    } else if (d.done) {
      main = this.finalCard(d);
    } else if (d.stage === 'question') {
      main = this.questionCard(d);
    } else {
      main = this.clueCard(d);
    }
    if (d.message && d.started) main += `<p class="hunt-msg">${esc(d.message)}</p>`;

    box.innerHTML = `<header class="hunt-hero" style="--c:${esc(team ? team.color : '#fff')}">
        <div class="compass" aria-hidden="true">${ICON('compass', 'ic')}</div>
        <div><h1 class="h1">${esc(T('huntTitle'))}</h1><p class="small">${esc(T('huntTagline'))}</p></div></header>
      ${this.navBanner(d)}
      <div id="hunt-trail">${this.trail(d)}</div>
      ${main}
      <div id="hunt-race">${this.race(d)}</div>`;
    this.countdowns();
  },
  mmss(n) { return `${Math.floor(n / 60)}:${String(n % 60).padStart(2, '0')}`; },

  navBanner(d) {
    const n = d.navigator, nav = this.nav();
    if (!n) return `<section class="nav-banner need"><div class="grow"><strong>${esc(T('huntNavNeeded', { nav }))}</strong></div>
      <button class="btn btn-gold" data-act="hunt.claim">${ICON('compass')} ${esc(T('huntNavClaim', { nav }))}</button></section>`;
    if (n.is_me && n.this_phone) return `<section class="nav-banner me">${ICON('compass')}<strong>${esc(T('huntNavYou', { nav }))}</strong></section>`;
    if (n.is_me) return `<section class="nav-banner need"><div class="grow">${esc(T('huntNavOtherPhone', { nav }))}</div>
      <button class="btn btn-gold small" data-act="hunt.claim">${esc(T('huntNavMove'))}</button></section>`;
    return `<section class="nav-banner">${ICON('compass')}<span>${esc(T('huntNavOther', { name: n.name, nav }))}</span></section>`;
  },

  trail(d) {
    if (!d.total) return '';
    const team = App.team(d.team_id);
    const dots = Array.from({ length: d.total }, (_, i) => {
      const cls = i < d.step || d.done ? 'done' : i === d.step && d.started ? 'now' : '';
      return `<span class="trail-dot ${cls}" title="Clue ${i + 1}">${i < d.step || d.done ? '✓' : i + 1}</span>`;
    }).join('<span class="trail-line"></span>');
    return `<div class="trail" style="--c:${esc(team ? team.color : '#FFC414')}" aria-label="${d.step} of ${d.total} clues found">${dots}<span class="trail-line"></span><span class="trail-dot chest ${d.done ? 'now' : ''}" title="Find your person">${ICON('crown', 'ic')}</span></div>`;
  },

  hintBlock(c, hint, hasHint) {
    if (hint) return `<p class="hint-box"><strong>Hint:</strong> ${esc(hint)}</p>`;
    if (hasHint && this.canAct()) return `<button class="btn btn-ghost small hint-btn" data-act="hunt.hint">${esc(T('huntHint'))} (−${esc(this.data.hint_cost)} pts)</button>`;
    return '';
  },
  clueCard(d) {
    const c = d.clue || {}, n = d.navigator;
    let actions;
    if (this.canAct()) {
      actions = `${Settings.get().hunt.cameraScan ? `<button class="btn btn-gold btn-block btn-big" data-act="hunt.camera">${ICON('qr')} ${esc(T('huntScan'))}</button>` : ''}
        <form class="inline-form" data-submit="hunt.code"><label class="sr" for="h-code">${esc(T('huntTypeCode'))}</label>
          <input class="input code-in" id="h-code" name="code" maxlength="40" placeholder="${esc(T('huntTypeCode'))}" autocomplete="off" autocapitalize="characters"/>
          <button class="btn btn-primary">Go</button></form>
        <p class="muted small">Your phone's normal camera works too: point it at the code and open the link.</p>`;
    } else {
      actions = `<p class="notice">${esc(n ? T('huntWaitScan', { name: n.name }) : T('huntNavNeeded', { nav: this.nav() }))}</p>`;
    }
    return `<section class="parchment">
        <p class="parch-label">${esc(T('huntClue', { n: d.step + 1, total: d.total }))}</p>
        <div class="clue rich">${rich(c.text || '…')}</div>
        ${this.hintBlock(c, c.hint, c.has_hint)}
        ${c.free_codes != null ? `<p class="muted small codes-left">${esc(T('huntCodesLeft', { n: c.free_codes }))}</p>` : ''}
      </section>
      <section class="card">${actions}</section>`;
  },
  questionCard(d) {
    const c = d.clue || {}, n = d.navigator;
    const locked = d.locked_until && Date.parse(d.locked_until) > App.serverNow();
    const lockLine = locked ? `<p class="lock-line">${esc(T('huntLocked'))} <span data-until="${esc(d.locked_until)}">${this.mmss(Math.ceil((Date.parse(d.locked_until) - App.serverNow()) / 1000))}</span></p>` : '';
    const form = this.canAct()
      ? `<form class="inline-form" data-submit="hunt.answer"><label class="sr" for="h-ans">${esc(T('huntAnswer'))}</label>
          <input class="input" id="h-ans" name="answer" placeholder="${esc(T('huntAnswer'))}" autocomplete="off" ${locked ? 'disabled' : ''}/>
          <button class="btn btn-gold" ${locked ? 'disabled' : ''}>${esc(T('huntAnswerButton'))}</button></form>`
      : `<p class="notice">${esc(T('huntWaitAnswer', { name: n ? n.name : this.nav() }))}</p>`;
    return `<section class="parchment found">
        <p class="parch-label">${esc(T('huntFound', { n: d.step + 1 }))}</p>
        <div class="clue rich">${rich(c.question || 'Type the password to unlock your next clue.')}</div>
        ${lockLine}${form}${this.complaint(d)}
      </section>`;
  },
  complaint(d) {
    if (!d.last_wrong) return '';
    const said = `<p class="muted small">${esc(T('huntLastWrong'))} <strong>“${esc(d.last_wrong)}”</strong></p>`;
    if (d.appeal === 'pending') return `${said}<p class="appeal-line">${ICON('clock')} ${esc(T('huntComplainPending'))}</p>`;
    if (d.appeal === 'rejected') return `${said}<p class="appeal-line no">${esc(T('huntComplainRejected'))}</p>`;
    if (!this.canAct() || !Settings.get().hunt.complaints) return said;
    return `${said}<button class="btn btn-ghost small" data-act="hunt.complain">${esc(T('huntComplain'))}</button>`;
  },
  finalCard(d) {
    const f = d.final || {};
    return `<section class="card center done-card">${ICON('crown', 'ic huge')}<h2 class="h1">${esc(T('huntDoneTitle'))}</h2><p>${esc(T('huntDoneNote'))}</p></section>
      <section class="parchment">
        <p class="parch-label">${esc(T('huntFinalRiddle'))}</p>
        <div class="clue rich">${rich(f.riddle || '…')}</div>
        ${this.hintBlock(f, f.hint, f.has_hint)}
      </section>`;
  },
  race(d) {
    if (!d.race) return '';
    return `<section class="card"><h2 class="h3">${esc(T('huntRace'))}</h2><div class="race">${d.race.map((r) => {
      const t = App.team(r.team_id); if (!t) return '';
      const pct = r.total ? (r.step / r.total) * 100 : 0;
      return `<div class="race-row ${r.team_id === d.team_id ? 'mine' : ''}" style="--c:${esc(t.color)}"><span class="grow">${esc(t.name)}</span>
        <span>${r.done ? `<span class="tag tag-live">${esc(T('huntRaceDone'))}</span>` : `${r.step}/${r.total}`}</span>
        <div class="race-track"><div class="race-fill" style="width:${r.done ? 100 : pct}%"></div></div></div>`;
    }).join('')}</div></section>`;
  },
  countdowns() {
    clearInterval(this.tick);
    this.tick = setInterval(() => {
      const els = $$('#hunt [data-until]'); if (!els.length) return clearInterval(this.tick);
      els.forEach((el) => {
        const n = Math.max(0, Math.ceil((Date.parse(el.dataset.until) - App.serverNow()) / 1000));
        el.textContent = this.mmss(n);
        if (n === 0 && !el.dataset.fired) { el.dataset.fired = '1'; Hunt.load().catch(() => {}); }
      });
    }, 1000);
  },

  // ─── Camera scanner ──────────────────────────────────────────────────────
  async camera() {
    if (!window.Html5Qrcode) {
      await new Promise((res, rej) => { const s = document.createElement('script'); s.src = 'https://unpkg.com/html5-qrcode@2.3.8/html5-qrcode.min.js'; s.onload = res; s.onerror = () => rej(new Error('Could not load the scanner. Use your phone camera or type the code.')); document.head.appendChild(s); });
    }
    modal(`<h2 class="h2">${esc(T('huntScan'))}</h2><div id="qr-reader" class="qr-reader"></div><div class="btn-row end"><button class="btn btn-ghost" data-act="hunt.cameraClose">Close</button></div>`);
    this.scanner = new Html5Qrcode('qr-reader');
    let busy = false;
    try {
      await this.scanner.start({ facingMode: 'environment' }, { fps: 10, qrbox: 230 }, async (text) => {
        if (busy) return; busy = true;
        await this.stopCamera(); closeModal();
        guard(null, () => this.scan(text));
      });
    } catch (e) { await this.stopCamera(); closeModal(); throw new Error('Camera not available. Allow camera access, or type the code.'); }
  },
  async stopCamera() { if (this.scanner) { try { await this.scanner.stop(); } catch (_) {} this.scanner = null; } },
};

ICONS.compass = '<circle cx="12" cy="12" r="9"/><path d="M15.5 8.5l-2 5-5 2 2-5z"/>';

VIEWS.hunt = {
  keepOnSettings: true,
  render() { return '<div id="hunt" class="hunt"><div class="skeleton"></div></div>'; },
  mounted() { Hunt.lastStep = null; Hunt.data = null; Poll.every('hunt', () => Settings.get().poll.hunt, () => Hunt.load()); },
  unmount() { Poll.stop('hunt'); clearInterval(Hunt.tick); Hunt.stopCamera(); },
};

Object.assign(ACTIONS, {
  'hunt.camera': (el) => guard(el, () => Hunt.camera()),
  'hunt.cameraClose': () => { Hunt.stopCamera(); closeModal(); },
  'hunt.claim': async (el) => {
    const nav = Hunt.nav();
    const moving = Hunt.data && Hunt.data.navigator && Hunt.data.navigator.is_me;
    const ok = await confirmBox(moving
      ? `Move your ${nav} role to this phone? Your other phone will stop working for the hunt.`
      : `Become your team's ${nav}? Only this phone will be able to scan codes, type passwords and use hints for the whole hunt.`, moving ? 'Use this phone' : `Yes, I'm the ${nav}`);
    if (!ok) return;
    guard(el, async () => { const r = await DB.hunt.claim(App.token); toast(r.message, 'good', 5000); await Hunt.load(); });
  },
  'hunt.complain': async (el) => {
    if (!(await confirmBox(T('huntComplainConfirm'), T('huntComplain')))) return;
    guard(el, async () => { const r = await DB.hunt.complain(App.token); toast(r.message, 'good', 5000); await Hunt.load(); });
  },
  'hunt.hint': async (el) => {
    if (!(await confirmBox(T('huntHintConfirm', { n: Hunt.data.hint_cost }), 'Use a hint'))) return;
    guard(el, async () => { await DB.hunt.hint(App.token); await Hunt.load(); });
  },
});
Object.assign(SUBMITS, {
  'hunt.code': (form, btn) => guard(btn, async () => { const v = form.code.value.trim(); if (!v) return; form.code.value = ''; document.activeElement.blur(); await Hunt.scan(v); }),
  'hunt.answer': (form, btn) => guard(btn, async () => {
    const v = form.answer.value.trim(); if (!v) return;
    const res = await DB.hunt.answer(App.token, v);
    toast(res.message, res.ok ? 'good' : 'error', 4000);
    if (!res.ok && navigator.vibrate) navigator.vibrate([80, 60, 80]);
    form.answer.value = ''; document.activeElement.blur();
    await Hunt.load();
  }),
});
