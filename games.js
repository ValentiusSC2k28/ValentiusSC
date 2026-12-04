/**
 * games.js — "Other online games" in the menu: Charades and Karaoke.
 *
 * Charades: admins load words and run the game from Admin → Charades. Every phone
 * shows the current word in big letters, except the phones of the team that is
 * guessing (the actor still sees it). The database decides who may see the word.
 *
 * Karaoke: admins add songs (with plain or synced "LRC" lyrics). Everyone sees who
 * is singing and the lyrics; synced lyrics light up line by line from the moment an
 * admin taps "Music started". The audience rates each performance out of 10.
 * See KARAOKE-SYNCED-LYRICS.md for how the syncing works.
 */

ICONS.mask = '<path d="M4 5h16v6a8 8 0 0 1-16 0z"/><path d="M8 10h2M14 10h2M9 15c2 1.5 4 1.5 6 0"/>';
ICONS.mic = '<rect x="9" y="3" width="6" height="11" rx="3"/><path d="M5 11a7 7 0 0 0 14 0M12 18v3M9 21h6"/>';
ICONS.bell = '<path d="M6 16V11a6 6 0 0 1 12 0v5l2 2H4z"/><path d="M10 20a2 2 0 0 0 4 0"/>';

// ─── LRC lyrics helpers ──────────────────────────────────────────────────────
const Lyrics = {
  /** "[01:23.45]words" → [{ t: 83450, text: 'words' }], sorted by time. Plain text → []. */
  parse(raw) {
    const out = [];
    String(raw || '').split(/\r?\n/).forEach((line) => {
      const times = [...line.matchAll(/\[(\d{1,3}):(\d{1,2}(?:[.:]\d{1,3})?)\]/g)];
      if (!times.length) return;
      const text = line.replace(/\[[^\]]*\]/g, '').trim();
      times.forEach((m) => out.push({ t: Math.round((Number(m[1]) * 60 + Number(m[2].replace(':', '.'))) * 1000), text }));
    });
    return out.sort((a, b) => a.t - b.t);
  },
  /** Lyrics without any [time] tags, for the plain scrolling view. */
  plain(raw) {
    return String(raw || '').split(/\r?\n/).filter((l) => !/^\s*\[(ar|ti|al|by|offset|length|re|ve|au|#):/i.test(l))
      .map((l) => l.replace(/\[[^\]]*\]/g, '').trim());
  },
  isSynced(raw) { return this.parse(raw).length > 2; },
};

// ════════════════════════════════════════════════════════════════════════════
// CHARADES (player screen)
// ════════════════════════════════════════════════════════════════════════════
const Charades = {
  data: null, tick: null, queue: [], idx: 0, roundKey: null, pending: Promise.resolve(), dismissed: null,
  orient: LS.get('hh:chOrient', 'landscape'), flip: LS.get('hh:chFlip', false), swap: LS.get('hh:chSwap', false),
  sensorOn: false, gotMotion: false, neutral: null, armed: true, holdSince: 0, holdDir: 0, pitch: 0, testing: false, wake: null,

  async load() {
    const d = await DB.games.charades(App.token);
    App.offset = Date.parse(d.now) - Date.now();
    const key = d.starts_at || null;
    if (d.is_actor && d.queue && key !== this.roundKey) { this.roundKey = key; this.queue = d.queue; this.idx = d.idx; this.neutral = null; this.armed = true; }
    if (d.is_actor && d.idx > this.idx) this.idx = d.idx;
    this.data = d; this.draw();
  },
  word(id) { const w = this.queue[id]; return w ? w.word : null; },
  left(iso) { if (!iso) return 0; return Math.max(0, Math.ceil((Date.parse(iso) - App.serverNow()) / 1000)); },
  gameMode() { const d = this.data; return d && d.is_actor && ['ready', 'live', 'paused', 'over'].includes(d.status) && this.dismissed !== (d.status === 'over' ? d.starts_at : '_'); },

  // ─── Screens for everyone except the game phone ───────────────────────────
  draw() {
    const d = this.data; if (!d) return;
    if (this.gameMode() || this.testing) { this.drawGame(); } else { this.closeGame(); }
    const box = $('#charades'); if (!box) return;
    const t = d.team && App.team(d.team);
    const banner = t ? `<div class="guess-banner" style="--c:${esc(t.color)};--ink:${inkFor(t.color)}">${esc(T('charadesGuessing', { team: t.name }))}
        <small>${d.actor ? esc(T('charadesActor', { name: d.actor })) : ''}${d.guesser ? ` · ${esc(T('charadesGuesser', { name: d.guesser }))}` : ''}</small></div>` : '';
    const live = d.status === 'live' && this.left(d.starts_at) === 0, count = `<p class="ch-count">✓ ${d.correct} ${esc(T('charadesCorrect'))} · ↷ ${d.passes} ${esc(T('charadesPassed'))}</p>`;
    let main;
    if (d.is_actor && d.status !== 'idle') main = `<div class="word-card actor"><p>${esc(T('charadesYouAreActor'))}</p><button class="btn btn-gold btn-big" data-act="ch.open">${esc(T('charadesOpenGame'))}</button></div>`;
    else if (d.status === 'idle' || !d.status) main = `<div class="word-card wait">${ICON('mask', 'ic big')}<p>${esc(T('charadesWaiting'))}</p></div>`;
    else if (d.status === 'ready' || (d.status === 'live' && !live)) main = `<div class="word-card wait">${ICON('mask', 'ic big')}<p class="nopeek-txt">${esc(T('charadesGetReady'))}</p></div>`;
    else if (d.status === 'over') main = `<div class="word-card"><p class="eyebrow">${esc(T('charadesRoundOver'))}</p><p class="the-word small-word">${d.correct} ${esc(T('charadesCorrect'))}</p>${t ? `<p>+${d.correct * (d.points || 0)} ${esc(T('pointsUnit'))} → ${esc(t.name)}</p>` : ''}
        ${(d.log || []).length ? `<ul class="ch-log">${d.log.map((l) => `<li class="${l.ok ? 'ok' : 'no'}">${l.ok ? '✓' : '↷'} ${esc(l.word || '')}</li>`).join('')}</ul>` : ''}</div>`;
    else if (d.hidden) main = `<div class="word-card nopeek">${ICON('mask', 'ic big')}<p class="nopeek-txt">${esc(d.is_guesser ? T('charadesYouGuess') : T('charadesNoPeek'))}</p>${count}</div>`;
    else main = `<div class="word-card">${d.status === 'paused' ? `<p class="eyebrow">${esc(T('charadesPaused'))}</p>` : ''}<p class="the-word">${esc(d.word || '…')}</p>${count}</div>`;
    const timer = d.status === 'live' && live ? `<p class="word-timer" data-ends="${esc(d.ends_at)}">${this.left(d.ends_at)}s</p>` : '';
    box.innerHTML = `<header class="game-hero">${ICON('mask', 'ic')}<div><h1 class="h1">${esc(T('charadesTitle'))}</h1><p class="small">${esc(T('charadesTagline'))}</p></div></header>
      ${banner}${main}${timer}<div class="btn-row center"><button class="btn btn-ghost small" data-act="ch.test">📱 ${esc(T('charadesTestTilt'))}</button></div>`;
    clearInterval(this.tick);
    if (timer) this.tick = setInterval(() => { const el = $('#charades .word-timer'); if (!el) return clearInterval(this.tick); const n = this.left(el.dataset.ends); el.textContent = n + 's'; el.classList.toggle('low', n <= 10); }, 250);
  },

  // ─── The game phone (actor) ───────────────────────────────────────────────
  overlay() {
    let o = $('#hu');
    if (!o) { o = document.createElement('div'); o.id = 'hu'; o.className = 'hu'; document.body.appendChild(o); document.body.classList.add('hu-on'); }
    const wantLand = this.orient === 'landscape', portraitWin = window.innerHeight > window.innerWidth;
    o.classList.toggle('rot', wantLand && portraitWin);
    o.classList.toggle('flip', !!this.flip);
    return o;
  },
  closeGame() {
    const o = $('#hu'); if (!o) return;
    o.remove(); document.body.classList.remove('hu-on');
    cancelAnimationFrame(this.raf); this.stopSensor(); this.releaseWake();
    if (document.fullscreenElement) document.exitFullscreen().catch(() => {});
  },
  drawGame() {
    const d = this.data || {}, o = this.overlay();
    const tools = `<div class="hu-tools"><button data-act="ch.orient">${this.orient === 'landscape' ? '⟲ Portrait' : '⟳ Landscape'}</button><button data-act="ch.flip">↻ Flip</button><button data-act="ch.close">✕</button></div>`;
    if (this.testing) {
      o.className = o.className.replace(/\bst-\S+/g, '') + ' st-test';
      o.innerHTML = `${tools}<div class="hu-mid"><p class="hu-small">${esc(T('charadesTestHelp'))}</p><p class="hu-word" id="hu-test">—</p><p class="hu-small" id="hu-angle"></p>
        <div class="hu-row"><button class="btn btn-ghost-light" data-act="ch.swap">${esc(T('charadesSwap'))}</button><button class="btn btn-gold" data-act="ch.testEnd">${esc(T('charadesDone'))}</button></div></div>`;
      return;
    }
    o.className = o.className.replace(/\bst-\S+/g, '') + ' st-' + d.status;
    if (d.status === 'ready') {
      o.innerHTML = `${tools}<div class="hu-mid"><p class="hu-small">${esc(T('charadesActorHelp', { name: d.guesser || 'the guesser' }))}</p>
        <p class="hu-rules"><span class="ok">⬇ ${esc(T('charadesDown'))}</span><span class="no">⬆ ${esc(T('charadesUp'))}</span></p>
        <button class="btn btn-gold btn-big" data-act="ch.go">${esc(T('charadesTapStart'))}</button>
        <p class="hu-small muted-light">${esc(T('charadesRotateTip'))}</p></div>`;
    } else if (d.status === 'live') {
      const cd = this.left(d.starts_at);
      if (cd > 0) { o.innerHTML = `${tools}<div class="hu-mid"><p class="hu-count">${cd}</p><p class="hu-small">${esc(T('charadesOnForehead'))}</p></div>`; }
      else {
        const w = this.word(this.idx), n = this.left(d.ends_at);
        o.innerHTML = `${tools}<div class="hu-mid">${w ? `<p class="hu-word">${esc(w)}</p>` : `<p class="hu-word">${esc(T('charadesNoMore'))}</p>`}</div>
          <div class="hu-foot"><span id="hu-time" class="${n <= 10 ? 'low' : ''}">${n}s</span><span>✓ ${this.correctLocal()}</span></div>
          ${Settings.get().charades.tapBackup ? `<button class="hu-tap no" data-act="ch.mark" data-ok="0" aria-label="Pass">↷</button><button class="hu-tap ok" data-act="ch.mark" data-ok="1" aria-label="Correct">✓</button>` : ''}
          ${this.sensorOn && !this.gotMotion ? `<p class="hu-warn">${esc(T('charadesNoSensor'))}</p>` : ''}`;
      }
      this.loop();
    } else if (d.status === 'paused') {
      o.innerHTML = `${tools}<div class="hu-mid"><p class="hu-word">${esc(T('charadesPaused'))}</p></div>`;
    } else if (d.status === 'over') {
      this.stopSensor(); this.releaseWake();
      o.innerHTML = `${tools}<div class="hu-mid scroll"><p class="hu-small">${esc(T('charadesRoundOver'))}</p><p class="hu-word">${d.correct} ✓</p>
        <ul class="ch-log light">${(d.log || []).map((l) => `<li class="${l.ok ? 'ok' : 'no'}">${l.ok ? '✓' : '↷'} ${esc(l.word || '')}</li>`).join('')}</ul>
        <button class="btn btn-gold" data-act="ch.close">${esc(T('charadesDone'))}</button></div>`;
    }
  },
  correctLocal() { return (this.data && this.data.correct) || 0; },
  loop() {
    cancelAnimationFrame(this.raf);
    const step = () => {
      const d = this.data; if (!d || d.status !== 'live' || !$('#hu')) return;
      const cd = this.left(d.starts_at);
      if (cd > 0) { const el = $('#hu .hu-count'); if (el && el.textContent !== String(cd)) el.textContent = cd; }
      else if ($('#hu .hu-count')) { this.neutral = null; this.drawGame(); return; }
      else { const n = this.left(d.ends_at), el = $('#hu-time'); if (el) { el.textContent = n + 's'; el.classList.toggle('low', n <= 10); }
        if (n <= 0 && !this.ended) { this.ended = true; this.flash('end'); setTimeout(() => { this.ended = false; this.load().catch(() => {}); }, 3500); } }
      this.raf = requestAnimationFrame(step);
    };
    this.raf = requestAnimationFrame(step);
  },
  flash(kind) {
    const o = $('#hu'); if (!o) return;
    o.classList.remove('fl-ok', 'fl-no', 'fl-end'); void o.offsetWidth; o.classList.add('fl-' + kind);
    if (navigator.vibrate) navigator.vibrate(kind === 'ok' ? 60 : kind === 'no' ? [30, 40, 30] : 300);
    try {
      const ctx = this.ctx || (this.ctx = new (window.AudioContext || window.webkitAudioContext)()); const t = ctx.currentTime;
      (kind === 'ok' ? [660, 990] : kind === 'no' ? [330, 250] : [440, 440, 440]).forEach((f, i) => { const os = ctx.createOscillator(), g = ctx.createGain(); os.frequency.value = f; os.connect(g); g.connect(ctx.destination);
        g.gain.setValueAtTime(0.25, t + i * 0.12); g.gain.exponentialRampToValueAtTime(0.001, t + i * 0.12 + 0.11); os.start(t + i * 0.12); os.stop(t + i * 0.12 + 0.12); });
    } catch (_) {}
  },
  mark(ok) {
    const d = this.data; if (!d || d.status !== 'live' || this.left(d.starts_at) > 0 || this.left(d.ends_at) <= 0) return;
    if (this.idx >= this.queue.length) return;
    const i = this.idx; this.idx += 1; if (ok) d.correct += 1; else d.passes += 1;
    this.flash(ok ? 'ok' : 'no'); this.drawGame();
    this.pending = this.pending.then(() => DB.games.mark(App.token, i, ok)).catch((e) => toast(e.message, 'error'));
  },

  // ─── Tilt sensor ─────────────────────────────────────────────────────────
  // Phone on the forehead, screen facing out. Head down = screen faces the floor = correct; head up = pass.
  async enableSensor() {
    const ask = async (C) => { if (C && typeof C.requestPermission === 'function') { const r = await C.requestPermission(); if (r !== 'granted') throw new Error(T('charadesSensorDenied')); } };
    await ask(window.DeviceMotionEvent); await ask(window.DeviceOrientationEvent).catch(() => {});
    if (!this.onMotion) this.onMotion = (e) => this.motion(e);
    window.addEventListener('devicemotion', this.onMotion);
    // iPhones report the screen-up direction with the opposite sign to Android. Start from the platform
    // default, then confirm with the first reading: when "Tap to start" is pressed the screen faces the actor.
    const ua = navigator.userAgent || '';
    this.zSign = /iPhone|iPad|iPod/.test(ua) || (/Macintosh/.test(ua) && navigator.maxTouchPoints > 1) ? -1 : 1;
    this.calibrate = true;
    this.sensorOn = true; this.gotMotion = false; this.neutral = null; this.armed = true;
    setTimeout(() => { if (this.sensorOn && !this.gotMotion && $('#hu')) this.drawGame(); }, 2500);
  },
  stopSensor() { if (this.onMotion) window.removeEventListener('devicemotion', this.onMotion); this.sensorOn = false; },
  motion(e) {
    const g = e.accelerationIncludingGravity; if (!g || g.z == null) return;
    this.gotMotion = true;
    const mag = Math.hypot(g.x || 0, g.y || 0, g.z || 0) || 9.81;
    if (this.calibrate) { this.calibrate = false; if (Math.abs(g.z) / mag > 0.35) this.zSign = Math.sign(g.z); }
    let up = (this.zSign || 1) * g.z / mag; if (this.swap) up = -up;
    const pitch = Math.asin(Math.max(-1, Math.min(1, up))) * 180 / Math.PI;   // +90 = screen to the sky, −90 = screen to the floor
    this.pitch = pitch;
    const d = this.data || {}, playing = !this.testing && d.status === 'live' && this.left(d.starts_at) === 0;
    if (this.neutral == null && (playing || this.testing)) this.neutral = pitch;
    if (this.neutral == null) return;
    const delta = pitch - this.neutral, T0 = Number(Settings.get().charades.tiltAngle) || 40, now = performance.now();
    if (this.testing) { const a = $('#hu-angle'); if (a) a.textContent = `${Math.round(delta)}°`; }
    if (!this.armed) { if (Math.abs(delta) < T0 / 2) { if (!this.backSince) this.backSince = now; if (now - this.backSince > 200) { this.armed = true; this.backSince = 0; } } else this.backSince = 0; return; }
    const dir = delta <= -T0 ? 1 : delta >= T0 ? -1 : 0;      // 1 = down (correct), −1 = up (pass)
    if (!dir) { this.holdDir = 0; return; }
    if (dir !== this.holdDir) { this.holdDir = dir; this.holdSince = now; return; }
    if (now - this.holdSince < 150) return;
    this.armed = false; this.holdDir = 0;
    if (this.testing) { const t = $('#hu-test'); if (t) t.textContent = dir === 1 ? `⬇ ${T('charadesDown')}` : `⬆ ${T('charadesUp')}`; this.flash(dir === 1 ? 'ok' : 'no'); }
    else if (playing) this.mark(dir === 1);
  },
  async wakeLock() { try { if ('wakeLock' in navigator) this.wake = await navigator.wakeLock.request('screen'); } catch (_) {} },
  releaseWake() { try { if (this.wake) this.wake.release(); } catch (_) {} this.wake = null; },
  async goLandscape() {
    if (this.orient !== 'landscape') return;
    try { if (document.documentElement.requestFullscreen && !document.fullscreenElement) await document.documentElement.requestFullscreen(); if (screen.orientation && screen.orientation.lock) await screen.orientation.lock('landscape'); } catch (_) { /* iPhone: the screen is drawn sideways instead */ }
    setTimeout(() => this.overlay(), 300);
  },
};

window.addEventListener('resize', () => { if ($('#hu')) Charades.overlay(); });
document.addEventListener('visibilitychange', () => { if (!document.hidden && Charades.wake && $('#hu')) Charades.wakeLock(); });

VIEWS.charades = {
  render() {
    if (!Settings.get().charades.enabled) return `<p class="muted center">${esc(T('charadesOff'))}</p>`;
    return '<div id="charades" class="game-screen"><div class="skeleton"></div></div>';
  },
  mounted() {
    Charades.dismissed = null;
    if (Settings.get().charades.enabled) Poll.every('games', () => (Charades.gameMode() ? 2 : Settings.get().poll.games), () => Charades.load());
  },
  unmount() { Poll.stop('games'); clearInterval(Charades.tick); Charades.testing = false; Charades.closeGame(); },
};

Object.assign(ACTIONS, {
  'ch.go': (el) => guard(el, async () => {
    try { await Charades.enableSensor(); } catch (e) { toast(e.message, 'error', 6000); }
    await Charades.wakeLock(); await Charades.goLandscape();
    await DB.games.go(App.token); await Charades.load();
  }),
  'ch.mark': (el) => Charades.mark(el.dataset.ok === '1'),
  'ch.open': () => { Charades.dismissed = null; Charades.draw(); },
  'ch.close': () => { const d = Charades.data || {}; if (Charades.testing) { Charades.testing = false; Charades.stopSensor(); Charades.closeGame(); Charades.draw(); return; }
    if (d.status === 'live' && !confirm(T('charadesLeaveConfirm'))) return; Charades.dismissed = d.status === 'over' ? d.starts_at : '_'; Charades.closeGame(); Charades.draw(); },
  'ch.orient': () => { Charades.orient = Charades.orient === 'landscape' ? 'portrait' : 'landscape'; LS.set('hh:chOrient', Charades.orient); if (Charades.orient === 'landscape') Charades.goLandscape(); else { try { screen.orientation.unlock(); } catch (_) {} } Charades.overlay(); },
  'ch.flip': () => { Charades.flip = !Charades.flip; LS.set('hh:chFlip', Charades.flip); Charades.overlay(); },
  'ch.swap': () => { Charades.swap = !Charades.swap; LS.set('hh:chSwap', Charades.swap); toast(T('charadesSwapped'), 'info'); },
  'ch.test': async (el) => { Charades.testing = true; try { await Charades.enableSensor(); } catch (e) { toast(e.message, 'error', 6000); } Charades.neutral = null; await Charades.goLandscape(); Charades.drawGame(); },
  'ch.testEnd': () => { Charades.testing = false; Charades.stopSensor(); Charades.closeGame(); Charades.draw(); },
});

// ════════════════════════════════════════════════════════════════════════════
// KARAOKE (player screen)
// ════════════════════════════════════════════════════════════════════════════
const Karaoke = {
  data: null, song: null, raw: '', lines: [], synced: false, tick: null, raf: null, lastLine: -1,
  scrolling: false, mode: LS.get('hh:kmode', 'follow'), speed: LS.get('hh:kspeed', null),

  async load() {
    const d = await DB.games.karaoke(App.token, this.song);
    App.offset = Date.parse(d.now) - Date.now();
    const st = d.state || {};
    const songChanged = (st.song_id || null) !== this.song;
    if (songChanged) {
      this.song = st.song_id || null; this.raw = d.lyrics || ''; this.lines = Lyrics.parse(this.raw); this.synced = this.lines.length > 2;
      this.scrolling = false; this.lastLine = -1;
    }
    const startedNow = st.started_at && (!this.data || !this.data.state || this.data.state.started_at !== st.started_at);
    this.data = d;
    this.draw(songChanged);
    if (startedNow && !this.followSync()) this.play(true);
  },
  followSync() { const st = (this.data && this.data.state) || {}; return this.synced && this.mode === 'follow' && !!st.started_at; },
  pos() { const st = this.data.state || {}; return App.serverNow() - Date.parse(st.started_at) + (Number(st.offset_ms) || 0); },

  draw(songChanged) {
    const d = this.data, box = $('#karaoke'); if (!d || !box) return;
    const st = d.state || {}, songs = d.songs || [];
    const now = songs.find((s) => s.id === st.song_id);
    const nowT = now && now.team_id && App.team(now.team_id);
    const rateSong = st.rating_song && songs.find((s) => s.id === st.rating_song);
    const next = songs.filter((s) => !s.done && s.id !== st.song_id);
    const past = songs.filter((s) => s.done);

    const nowCard = now ? `<section class="card now-singing" style="--c:${esc(nowT ? nowT.color : '#FFC414')};--ink:${inkFor(nowT ? nowT.color : '#FFC414')}">
        <p class="eyebrow">${ICON('mic')} ${esc(T('karaokeNow'))}</p>
        <h2 class="h2">${esc(now.singer || 'Someone')}${nowT ? ` <span class="team-pill">${esc(nowT.name)}</span>` : ''}</h2>
        <p><strong>${esc(now.title)}</strong>${now.artist ? ` · ${esc(now.artist)}` : ''}</p>
        ${now.is_singer ? `<p class="small">${esc(T('karaokeYouSing'))}</p>` : ''}</section>`
      : `<section class="card center">${ICON('mic', 'ic big')}<p class="big-wait">${esc(T('karaokeNone'))}</p></section>`;

    const rate = rateSong && d.can_rate ? `<section class="card rate-card"><h2 class="h3">${esc(T('karaokeRate', { singer: rateSong.singer || 'the singer' }))}</h2>
        <p class="muted small">${esc(rateSong.title)}</p>
        <div class="rate-row">${Array.from({ length: 10 }, (_, i) => i + 1).map((n) => `<button class="rate-btn ${rateSong.mine === n ? 'on' : ''}" data-act="k.rate" data-song="${rateSong.id}" data-n="${n}">${n}</button>`).join('')}</div>
        ${rateSong.mine ? `<p class="muted small center">${esc(T('karaokeRated', { n: rateSong.mine }))}</p>` : ''}</section>` : '';

    const keepLyrics = !songChanged && $('#k-lyrics');
    const lyricsCard = now ? `<section class="card lyrics-card" id="k-lyrics-card">${this.controls()}<div id="k-lyrics" class="lyrics ${this.synced ? 'synced' : ''}">${this.lyricsHtml()}</div></section>` : '';

    const list = (arr, done) => arr.map((s) => { const t = s.team_id && App.team(s.team_id);
      return `<li><span class="dot" style="background:${esc(t ? t.color : '#999')}"></span><span class="grow"><strong>${esc(s.singer || '—')}</strong> · ${esc(s.title)}${s.artist ? ` <small class="muted">${esc(s.artist)}</small>` : ''}</span>
        ${done ? `<span class="score">${s.avg != null ? `${s.avg}<small>/10</small>` : '–'}<small class="muted"> ${s.votes} vote${s.votes === 1 ? '' : 's'}</small></span>` : ''}</li>`; }).join('');

    if (keepLyrics) {
      // Only refresh the parts around the lyrics so the scroll position is kept
      $('#k-top').innerHTML = nowCard + rate;
      $('#k-controls').outerHTML = this.controls();
      $('#k-bottom').innerHTML = this.listsHtml(next, past, list);
    } else {
      box.innerHTML = `<header class="game-hero">${ICON('mic', 'ic')}<div><h1 class="h1">${esc(T('karaokeTitle'))}</h1><p class="small">${esc(T('karaokeTagline'))}</p></div></header>
        <div id="k-top">${nowCard}${rate}</div>${lyricsCard}<div id="k-bottom">${this.listsHtml(next, past, list)}</div>`;
      this.lastLine = -1;
    }
    this.run();
  },
  listsHtml(next, past, list) {
    return `${next.length ? `<section class="card"><h2 class="h3">${esc(T('karaokeUpNext'))}</h2><ul class="list k-list">${list(next, false)}</ul></section>` : ''}
      ${past.length ? `<section class="card"><h2 class="h3">${esc(T('karaokePast'))}</h2><ul class="list k-list">${list(past.slice().reverse(), true)}</ul></section>` : ''}`;
  },
  controls() {
    const st = (this.data && this.data.state) || {};
    const speed = this.speed ?? Settings.get().karaoke.defaultScrollSpeed;
    const follow = this.followSync();
    return `<div id="k-controls" class="k-controls">
      ${this.synced ? `<div class="seg"><button class="${this.mode === 'follow' ? 'on' : ''}" data-act="k.mode" data-m="follow">Follow the music</button><button class="${this.mode === 'scroll' ? 'on' : ''}" data-act="k.mode" data-m="scroll">Auto-scroll</button></div>` : ''}
      ${follow ? `<span class="small live-dot">Synced</span>`
        : `<button class="btn small" data-act="k.play">${this.scrolling ? 'Pause' : 'Play'}</button>
           <label class="speed"><span class="small">${esc(T('karaokeSpeed'))}</span><input type="range" min="5" max="120" value="${esc(speed)}" data-change="k.speed" oninput="Karaoke.speed=Number(this.value)"/></label>`}
      ${this.synced && this.mode === 'follow' && !st.started_at ? '<span class="small muted">Lyrics will light up when the music starts.</span>' : ''}</div>`;
  },
  lyricsHtml() {
    if (!this.raw.trim()) return `<p class="muted center">${esc(T('karaokeNoLyrics'))}</p>`;
    if (this.synced && this.mode === 'follow') return `<div class="lyr-pad"></div>${this.lines.map((l, i) => `<p class="lyr" data-i="${i}">${esc(l.text) || '♪'}</p>`).join('')}<div class="lyr-pad"></div>`;
    return `${Lyrics.plain(this.raw).map((l) => (l ? `<p class="lyr">${esc(l)}</p>` : '<p class="lyr gap"></p>')).join('')}<div class="lyr-pad"></div>`;
  },
  run() {
    clearInterval(this.tick); cancelAnimationFrame(this.raf);
    if (this.followSync()) {
      this.tick = setInterval(() => this.syncStep(), 150);
      this.syncStep();
    } else if (this.scrolling) this.scrollLoop();
  },
  syncStep() {
    const box = $('#k-lyrics'); if (!box) return clearInterval(this.tick);
    const p = this.pos();
    let i = -1;
    for (let k = 0; k < this.lines.length; k++) { if (this.lines[k].t <= p) i = k; else break; }
    if (i === this.lastLine) return;
    this.lastLine = i;
    $$('.lyr', box).forEach((el, k) => { el.classList.toggle('on', k === i); el.classList.toggle('past', k < i); });
    const el = i >= 0 ? box.querySelector(`.lyr[data-i="${i}"]`) : null;
    if (el) box.scrollTo({ top: el.offsetTop - box.clientHeight / 2 + el.clientHeight / 2, behavior: 'smooth' });
  },
  play(on = !this.scrolling) { this.scrolling = on; const c = $('#k-controls'); if (c) c.outerHTML = this.controls(); this.run(); },
  scrollLoop() {
    let last = performance.now(), acc = 0;
    const step = (t) => {
      const box = $('#k-lyrics'); if (!box || !this.scrolling) return;
      acc += ((t - last) / 1000) * (this.speed ?? Settings.get().karaoke.defaultScrollSpeed); last = t;
      if (acc >= 1) { box.scrollTop += Math.floor(acc); acc -= Math.floor(acc); }
      if (box.scrollTop + box.clientHeight >= box.scrollHeight - 2) { this.play(false); return; }
      this.raf = requestAnimationFrame(step);
    };
    this.raf = requestAnimationFrame(step);
  },
};

VIEWS.karaoke = {
  render() {
    if (!Settings.get().karaoke.enabled) return `<p class="muted center">${esc(T('karaokeOff'))}</p>`;
    return '<div id="karaoke" class="game-screen"><div class="skeleton"></div></div>';
  },
  mounted() { Karaoke.song = null; Karaoke.data = null; if (Settings.get().karaoke.enabled) Poll.every('games', () => Settings.get().poll.games, () => Karaoke.load()); },
  unmount() { Poll.stop('games'); clearInterval(Karaoke.tick); cancelAnimationFrame(Karaoke.raf); Karaoke.scrolling = false; },
};

Object.assign(ACTIONS, {
  'k.rate': (el) => guard(el, async () => { await DB.games.rate(App.token, Number(el.dataset.song), Number(el.dataset.n)); await Karaoke.load(); }),
  'k.mode': (el) => { Karaoke.mode = el.dataset.m; LS.set('hh:kmode', Karaoke.mode); Karaoke.draw(true); if (Karaoke.mode === 'scroll' && (Karaoke.data.state || {}).started_at) Karaoke.play(true); },
  'k.play': () => Karaoke.play(),
});
Object.assign(CHANGES, { 'k.speed': (el) => { Karaoke.speed = Number(el.value); LS.set('hh:kspeed', Karaoke.speed); } });

// ════════════════════════════════════════════════════════════════════════════
// ADMIN SECTIONS (shown in the dashboard right after Treasure hunt)
// ════════════════════════════════════════════════════════════════════════════
if (typeof ADMIN !== 'undefined') {
  const chState = async () => ((await DB.table('hh_state').list('key', true, (q) => q.eq('key', 'charades')))[0] || {}).value || {};
  const kState = async () => ((await DB.table('hh_state').list('key', true, (q) => q.eq('key', 'karaoke')))[0] || {}).value || {};

  const charades = {
    label: 'Charades',
    intro: 'Heads-up charades. Pick the guessing team, the actor and the guesser, then tap "Get ready". The actor\'s phone becomes the game phone: it goes on the guesser\'s forehead, facing the actor. Head down = correct (+points), head up = pass. Other teams see each word on their phones; the guessing team does not.',
    async render() {
      const [words, players] = await Promise.all([DB.table('hh_charades_words').list('sort'), DB.table('hh_players').list('name')]);
      words.sort((a, b) => a.sort - b.sort || a.id - b.id);
      AdminApp.cache.ch = { words, players };
      const left = words.filter((w) => !w.used).length;
      clearInterval(AdminApp.cache.chTimer);
      AdminApp.cache.chTimer = setInterval(() => { if (!$('#ch-live')) return clearInterval(AdminApp.cache.chTimer); chLive(true); }, 2000);
      return `<div id="ch-setup">${await this.setup()}</div><div id="ch-live">${await this.live()}</div>
        ${box(`Words (${words.length}, ${left} not used yet)`, `<form class="row-form" data-submit="adm.chAdd"><div class="grid2">
            <div class="field wide"><label class="field-label" for="ch-new">Add words, one per line</label><textarea class="input" id="ch-new" name="words" rows="4" placeholder="Stethoscope&#10;Appendix&#10;Night call"></textarea></div>
            <div class="field"><label class="field-label" for="ch-cat">Category for these words (optional)</label><input class="input" id="ch-cat" name="category" placeholder="e.g. Medical"/></div></div>
            <div class="btn-row"><label class="switch"><input type="checkbox" name="shuffle" checked/> Shuffle the order</label><span class="grow"></span><button class="btn btn-gold">Add words</button></div></form>
          <p class="muted small">A 60-second round can get through 15 or more words, so load plenty (at least 20 per round you plan).</p>
          ${words.length ? `<div class="table-wrap"><table class="table"><thead><tr><th>Word</th><th>Category</th><th>Used</th><th></th></tr></thead><tbody>${words.map((w) => `<tr class="${w.used ? 'muted' : ''}">
            <td><strong>${esc(w.word)}</strong></td><td>${esc(w.category)}</td><td>${w.used ? '✓' : ''}</td>
            <td class="nowrap"><button class="btn small btn-ghost" data-act="adm.del" data-table="hh_charades_words" data-id="${w.id}">Delete</button></td></tr>`).join('')}</tbody></table></div>` : '<p class="muted">No words yet.</p>'}
          <div class="btn-row"><button class="btn btn-ghost" data-act="adm.ch" data-do="reset_used">Use all words again</button><button class="btn btn-ghost" data-act="adm.chClearWords">Delete every word</button></div>`)}
        ${box('Charades settings', `<div class="set-grid">${F('Charades shown in the menu', 'charades.enabled', 'bool')}${F('Round length (seconds)', 'charades.roundSeconds', 'number')}
          ${F('Points per correct word', 'charades.pointsPerWord', 'number')}${F('Tilt needed to count (degrees)', 'charades.tiltAngle', 'number', 'Lower = more sensitive. 35 to 50 works well.')}
          ${F('Show tap buttons on the game phone as a backup', 'charades.tapBackup', 'bool')}</div>${saveBtn()}`)}`;
    },
    async setup() {
      const s = await chState(), { players } = AdminApp.cache.ch, cfg = Settings.get().charades;
      const team = Number(AdminApp.cache.chTeam || s.team) || null;
      const opts = (sel) => players.filter((p) => p.team_id === team).map((p) => `<option value="${p.id}" ${p.id === sel ? 'selected' : ''}>${esc(p.name)}</option>`).join('');
      const busy = ['live', 'paused'].includes(s.status);
      return box('Set up the round', `<form data-submit="adm.chSetup"><div class="grid3">
          <div class="field"><label class="field-label">Team guessing</label><select class="input" name="team" data-change="adm.chTeamPick" ${busy ? 'disabled' : ''}><option value="">— pick —</option>${App.teams.map((t) => `<option value="${t.id}" ${t.id === team ? 'selected' : ''}>${esc(t.name)}</option>`).join('')}</select></div>
          <div class="field"><label class="field-label">Actor (their phone is the game phone)</label><select class="input" name="actor" ${busy || !team ? 'disabled' : ''}><option value="">— pick —</option>${opts(s.actor)}</select></div>
          <div class="field"><label class="field-label">Guesser (phone on their forehead)</label><select class="input" name="guesser" ${busy || !team ? 'disabled' : ''}><option value="">— pick —</option>${opts(s.guesser)}</select></div>
          <div class="field"><label class="field-label">Seconds</label><input class="input" name="seconds" type="number" min="10" max="600" value="${esc(s.seconds || cfg.roundSeconds)}" ${busy ? 'disabled' : ''}/></div>
          <div class="field"><label class="field-label">Points per correct word</label><input class="input" name="points" type="number" value="${esc(s.points ?? cfg.pointsPerWord)}" ${busy ? 'disabled' : ''}/></div></div>
        <div class="btn-row"><button class="btn btn-primary" ${busy ? 'disabled' : ''}>Save, then get ready</button>
          <span class="muted small">The actor must be signed in and have Charades open (☰ → Charades). Their phone shows "Tap to start".</span></div></form>`);
    },
    async live(quiet) {
      const s = await chState(), { words } = AdminApp.cache.ch, byId = Object.fromEntries(words.map((w) => [w.id, w.word]));
      const t = App.team(s.team), name = (id) => ((AdminApp.cache.ch.players.find((p) => p.id === id) || {}).name || '—');
      const left = s.ends_at ? Math.max(0, Math.ceil((Date.parse(s.ends_at) - App.serverNow()) / 1000)) : null;
      const cur = s.queue ? byId[s.queue[s.idx || 0]] : null;
      const st = { idle: 'Not started', ready: 'Waiting for the actor to tap Start', live: 'Playing', paused: 'Paused', over: 'Round over' }[s.status || 'idle'];
      return box('Round', `<p><span class="tag ${s.status === 'live' ? 'tag-live' : ''}">${esc(st)}</span> ${t ? `· Team <strong>${esc(t.name)}</strong> · actor ${esc(name(s.actor))} · guesser ${esc(name(s.guesser))}` : ''}</p>
        ${['live', 'paused', 'over'].includes(s.status) ? `<div class="ch-now"><p class="eyebrow">${s.status === 'over' ? 'Result' : `${left ?? '–'}s left · word on the phone`}</p>
          <p class="the-word small-word">${s.status === 'over' ? `${s.correct || 0} correct` : esc(cur || '…')}</p><p>✓ ${s.correct || 0} · ↷ ${s.passes || 0}${t ? ` · +${(s.correct || 0) * (s.points || 0)} points to ${esc(t.name)}` : ''}</p>
          ${(s.log || []).length ? `<ul class="ch-log">${s.log.map((l) => `<li class="${l.ok ? 'ok' : 'no'}">${l.ok ? '✓' : '↷'} ${esc(byId[l.id] || '?')}</li>`).join('')}</ul>` : ''}</div>` : ''}
        <div class="btn-row">${s.status === 'idle' || s.status === 'over' || !s.status ? `<button class="btn btn-gold btn-big" data-act="adm.ch" data-do="ready" ${s.team && s.actor ? '' : 'disabled'}>${s.status === 'over' ? 'Next round (same people)' : 'Get ready'}</button>` : ''}
          ${s.status === 'live' ? '<button class="btn" data-act="adm.ch" data-do="pause">Pause</button>' : ''}${s.status === 'paused' ? '<button class="btn btn-gold" data-act="adm.ch" data-do="resume">Resume</button>' : ''}
          ${['ready', 'live', 'paused'].includes(s.status) ? '<button class="btn btn-ghost" data-act="adm.ch" data-do="end">End round</button>' : ''}
          ${s.status === 'over' ? '<button class="btn btn-ghost" data-act="adm.ch" data-do="clear">Clear screens</button>' : ''}</div>
        <p class="muted small">Points are added the moment each word is guessed. Undo any of them in Scores → History.</p>`);
    },
  };

  const karaoke = {
    label: 'Karaoke',
    intro: 'Add songs in any order. Pick who is singing, tap "Music started" the moment the instrumental starts, then finish the song to open the audience rating.',
    async render() {
      const [songs, players] = await Promise.all([DB.table('hh_karaoke_songs').list('sort'), DB.table('hh_players').list('name')]);
      const ratings = await DB.table('hh_karaoke_ratings').list('song_id');
      songs.sort((a, b) => a.sort - b.sort || a.id - b.id);
      const stats = {}; ratings.forEach((r) => { const s = stats[r.song_id] || (stats[r.song_id] = { sum: 0, n: 0 }); s.sum += r.score; s.n += 1; });
      AdminApp.cache.k = { songs, players, stats };
      const pts = Settings.get().karaoke.ratingPoints;
      const songForm = (s, i) => { const st = stats[s.id], synced = Lyrics.isSynced(s.lyrics);
        return `<details class="step-box" ${AdminApp.cache.openSong === s.id ? 'open' : ''}><summary><strong>${esc(s.singer || 'No singer')}</strong> · ${esc(s.title || 'Untitled')} ${s.done ? '<span class="tag">sung</span>' : ''} ${synced ? '<span class="tag tag-live">synced</span>' : ''}<span class="grow"></span><small class="muted">${st ? `${(st.sum / st.n).toFixed(1)}/10 · ${st.n} votes` : ''}</small></summary>
          <form class="row-form" data-submit="adm.kSave" data-id="${s.id}"><div class="grid2">
            <div class="field"><label class="field-label">Song title</label><input class="input" name="title" value="${esc(s.title)}"/></div>
            <div class="field"><label class="field-label">Artist</label><input class="input" name="artist" value="${esc(s.artist)}"/></div>
            <div class="field"><label class="field-label">Singer's name (shown on screen)</label><input class="input" name="singer" value="${esc(s.singer)}"/></div>
            <div class="field"><label class="field-label">Singer's sign-in (so they can't rate themselves)</label><select class="input" name="singer_player"><option value="">— not linked —</option>${players.map((p) => `<option value="${p.id}" ${p.id === s.singer_player ? 'selected' : ''}>${esc(p.name)}${App.team(p.team_id) ? ' · ' + esc(App.team(p.team_id).name) : ''}</option>`).join('')}</select></div>
            <div class="field"><label class="field-label">Team</label>${teamSelect('team_id', s.team_id, true)}</div></div>
            <div class="field"><label class="field-label">Lyrics: plain text, or synced LRC lines like [00:12.50] words</label><textarea class="input mono" name="lyrics" rows="8">${esc(s.lyrics)}</textarea></div>
            <div class="btn-row"><button type="button" class="btn small" data-act="adm.kFind" data-id="${s.id}">Find synced lyrics (LRCLIB)</button>
              <button type="button" class="btn small btn-ghost" data-act="adm.move" data-table="hh_karaoke_songs" data-id="${s.id}" data-dir="-1" ${i === 0 ? 'disabled' : ''}>Up</button>
              <button type="button" class="btn small btn-ghost" data-act="adm.move" data-table="hh_karaoke_songs" data-id="${s.id}" data-dir="1" ${i === songs.length - 1 ? 'disabled' : ''}>Down</button>
              ${pts && s.done ? `<button type="button" class="btn small btn-ghost" data-act="adm.k" data-do="award" data-v="${s.id}" ${s.points_given ? 'disabled' : ''}>${s.points_given ? 'Points given' : 'Give points from rating'}</button>` : ''}
              <button type="button" class="btn small btn-ghost" data-act="adm.del" data-table="hh_karaoke_songs" data-id="${s.id}">Delete</button><span class="grow"></span><button class="btn small btn-primary">Save song</button></div></form></details>`; };
      return `<div id="k-live">${await this.live()}</div>
        ${box(`Songs (${songs.length})`, `${songs.map(songForm).join('') || '<p class="muted">No songs yet.</p>'}<div class="btn-row"><button class="btn btn-gold" data-act="adm.kAdd">+ Add a song</button></div>
          <p class="muted small">"Find synced lyrics" searches LRCLIB, a free lyrics library (no account or key needed). If it finds nothing, or the site cannot be reached, paste the lyrics yourself. Plain lyrics scroll on their own; synced lyrics light up line by line.</p>`)}
        ${box('Karaoke settings', `<div class="set-grid">${F('Karaoke shown in the menu', 'karaoke.enabled', 'bool')}${F('Allow points from audience ratings', 'karaoke.ratingPoints', 'bool', 'Off: ratings are only shown.')}
          ${F('Points per rating point (8.5/10 × this)', 'karaoke.pointsPerRatingPoint', 'number')}${F('Default auto-scroll speed (pixels per second)', 'karaoke.defaultScrollSpeed', 'number')}</div>${saveBtn()}`)}`;
    },
    async live() {
      const s = await kState(), { songs, stats } = AdminApp.cache.k;
      const now = songs.find((x) => x.id === s.song_id), rating = songs.find((x) => x.id === s.rating_song);
      const off = (Number(s.offset_ms) || 0) / 1000;
      return box('Run karaoke', `<div class="field"><label class="field-label">Now singing</label><select class="input" data-change="adm.kNow"><option value="">— no one —</option>${songs.map((x) => `<option value="${x.id}" ${x.id === s.song_id ? 'selected' : ''}>${esc(x.singer || '?')} · ${esc(x.title)}${x.done ? ' (sung)' : ''}</option>`).join('')}</select></div>
        ${now ? `<div class="btn-row">${s.started_at ? `<span class="tag tag-live">music started ${esc(new Date(s.started_at).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit', second: '2-digit' }))}</span><button class="btn small" data-act="adm.k" data-do="start">Restart the clock</button><button class="btn small btn-ghost" data-act="adm.k" data-do="stop">Stop</button>`
          : `<button class="btn btn-gold btn-big" data-act="adm.k" data-do="start">Music started</button>`}</div>
          ${Lyrics.isSynced(now.lyrics) ? `<div class="btn-row"><span class="small">Lyrics timing ${off >= 0 ? '+' : ''}${off.toFixed(1)} s</span><button class="btn small" data-act="adm.k" data-do="nudge" data-v="-500">Lyrics late? −0.5 s</button><button class="btn small" data-act="adm.k" data-do="nudge" data-v="500">Lyrics early? +0.5 s</button></div>`
            : '<p class="muted small">This song has plain lyrics, so phones auto-scroll from "Music started".</p>'}
          <div class="btn-row"><button class="btn" data-act="adm.k" data-do="done" data-v="${now.id}">Song finished: open rating</button></div>` : ''}
        <p>${rating ? `Rating open for <strong>${esc(rating.singer)} · ${esc(rating.title)}</strong>${stats[rating.id] ? ` (${(stats[rating.id].sum / stats[rating.id].n).toFixed(1)}/10, ${stats[rating.id].n} votes)` : ''} <button class="btn small btn-ghost" data-act="adm.k" data-do="rate_close">Close rating</button>` : '<span class="muted">Rating is closed.</span>'}</p>
        <div class="btn-row"><button class="btn btn-ghost small" data-act="adm.k" data-do="clear">Clear screens</button><button class="btn btn-ghost small" data-act="adm.kRefresh">Refresh votes</button></div>`);
    },
  };

  // Put the two sections right after Treasure hunt in the menu
  const entries = Object.entries(ADMIN);
  Object.keys(ADMIN).forEach((k) => delete ADMIN[k]);
  entries.forEach(([k, v]) => { ADMIN[k] = v; if (k === 'hunt') { ADMIN.charades = charades; ADMIN.karaoke = karaoke; } });
  if (!ADMIN.charades) Object.assign(ADMIN, { charades, karaoke });

  const chLive = async (quiet) => { const el = $('#ch-live'); if (!el) return; const h = await ADMIN.charades.live(quiet); if ($('#ch-live')) $('#ch-live').innerHTML = h; };
  const chSetup = async () => { const el = $('#ch-setup'); if (el) el.innerHTML = await ADMIN.charades.setup(); };
  const kLive = async () => { const el = $('#k-live'); if (el) el.innerHTML = await ADMIN.karaoke.live(); };

  Object.assign(ACTIONS, {
    'adm.ch': (el) => guard(el, async () => {
      const d = el.dataset.do;
      if (d === 'end' && !(await confirmBox('End this round now?', 'End round'))) return;
      await DB.admin.charades(d, el.dataset.v ?? null);
      if (d === 'reset_used') { AdminApp.redraw(); return; }
      if (d === 'ready') toast('Ready! The actor taps "Tap to start" on their phone.', 'good', 5000);
      await chLive(); await chSetup();
    }),
    'adm.chClearWords': async (el) => {
      if (!(await confirmBox('Delete every Charades word?', 'Delete all'))) return;
      guard(el, async () => { await DB.admin.charades('clear'); await Promise.all(AdminApp.cache.ch.words.map((w) => DB.table('hh_charades_words').remove({ id: w.id }))); adminDone('All words deleted.'); });
    },
    'adm.k': (el) => guard(el, async () => {
      const d = el.dataset.do;
      const msg = await DB.admin.karaoke(d, el.dataset.v ?? null);
      if (d === 'award' || d === 'done') { if (d === 'award') toast(msg, 'good'); AdminApp.redraw(); return; }
      AdminApp.cache.k.stats = {}; (await DB.table('hh_karaoke_ratings').list('song_id')).forEach((r) => { const s = AdminApp.cache.k.stats[r.song_id] || (AdminApp.cache.k.stats[r.song_id] = { sum: 0, n: 0 }); s.sum += r.score; s.n += 1; });
      await kLive();
    }),
    'adm.kRefresh': (el) => guard(el, async () => AdminApp.redraw()),
    'adm.kAdd': (el) => guard(el, async () => {
      const songs = AdminApp.cache.k.songs;
      const s = await DB.table('hh_karaoke_songs').insert({ title: 'New song', sort: (songs.length ? Math.max(...songs.map((x) => x.sort)) : 0) + 1 });
      AdminApp.cache.openSong = s && s.id; adminDone('Song added. Fill it in below.');
    }),
    'adm.kFind': (el) => guard(el, async () => {
      const form = el.closest('form'), title = form.title.value.trim(), artist = form.artist.value.trim();
      if (!title) return toast('Type the song title first.', 'error');
      let list;
      try {
        const q = new URLSearchParams({ track_name: title }); if (artist) q.set('artist_name', artist);
        const r = await fetch('https://lrclib.net/api/search?' + q.toString());
        if (!r.ok) throw new Error('HTTP ' + r.status);
        list = await r.json();
      } catch (e) { return toast('Could not reach LRCLIB from this phone. Paste the lyrics yourself.', 'error', 6000); }
      list = (list || []).filter((x) => x.syncedLyrics || x.plainLyrics).sort((a, b) => !!b.syncedLyrics - !!a.syncedLyrics).slice(0, 8);
      if (!list.length) return toast('No lyrics found. Check the spelling, or paste them yourself.', 'info', 6000);
      const mm = (s) => `${Math.floor(s / 60)}:${String(Math.round(s % 60)).padStart(2, '0')}`;
      modal(`<h2 class="h2">Pick the right version</h2><p class="muted small">Pick the one whose length matches the instrumental you will play.</p>
        <ul class="list">${list.map((x, i) => `<li><span class="grow"><strong>${esc(x.trackName)}</strong> · ${esc(x.artistName)}<br><small class="muted">${esc(x.albumName || '')} · ${x.duration ? mm(x.duration) : '?'} · ${x.syncedLyrics ? 'synced' : 'plain only'}</small></span><button class="btn small btn-primary" data-pick="${i}">Use</button></li>`).join('')}</ul>
        <div class="btn-row end"><button class="btn btn-ghost" data-act="modal.close">Cancel</button></div>`, {
        onMount: (m) => $$('[data-pick]', m).forEach((b) => { b.onclick = () => { const x = list[Number(b.dataset.pick)]; form.lyrics.value = x.syncedLyrics || x.plainLyrics; if (!form.artist.value) form.artist.value = x.artistName; closeModal(); toast('Lyrics added. Tap "Save song" to keep them.', 'good', 5000); }; }),
      });
    }),
  });
  Object.assign(SUBMITS, {
    'adm.chSetup': (form, btn) => guard(btn, async () => {
      const v = { team: form.team.value, actor: form.actor.value, guesser: form.guesser.value, seconds: form.seconds.value, points: form.points.value };
      if (!v.team || !v.actor) return toast('Pick the team and the actor.', 'error');
      if (v.guesser && v.guesser === v.actor) return toast('The actor and the guesser must be different people.', 'error');
      await DB.admin.charades('setup', JSON.stringify(v));
      await DB.admin.charades('ready');
      toast('Ready! The actor taps "Tap to start" on their phone.', 'good', 5000);
      await chLive(); await chSetup();
    }),
    'adm.chAdd': (form, btn) => guard(btn, async () => {
      let words = form.words.value.split(/\r?\n/).map((w) => w.trim()).filter(Boolean);
      if (!words.length) return toast('Type at least one word.', 'error');
      if (form.shuffle.checked) words = words.map((w) => [Math.random(), w]).sort((a, b) => a[0] - b[0]).map((x) => x[1]);
      const start = Math.max(0, ...AdminApp.cache.ch.words.map((w) => w.sort)) + 1;
      for (let i = 0; i < words.length; i += 1) await DB.table('hh_charades_words').insert({ word: words[i], category: form.category.value.trim(), sort: start + i });
      adminDone(`${words.length} word(s) added.`);
    }),
    'adm.kSave': (form, btn) => guard(btn, async () => {
      AdminApp.cache.openSong = Number(form.dataset.id);
      const row = formRow(form, ['title', 'artist', 'singer', 'singer_player', 'team_id', 'lyrics']);
      row.singer_player = row.singer_player || null; row.team_id = row.team_id ? Number(row.team_id) : null;
      if (!row.singer && row.singer_player) { const p = AdminApp.cache.k.players.find((x) => x.id === row.singer_player); if (p) row.singer = p.name; }
      if (!row.team_id && row.singer_player) { const p = AdminApp.cache.k.players.find((x) => x.id === row.singer_player); if (p) row.team_id = p.team_id; }
      await DB.table('hh_karaoke_songs').update({ id: Number(form.dataset.id) }, row);
      adminDone('Song saved.');
    }),
  });
  Object.assign(CHANGES, {
    'adm.chTeamPick': (el) => { AdminApp.cache.chTeam = Number(el.value) || null; chSetup(); },
    'adm.kNow': (el) => guard(null, async () => { await DB.admin.karaoke(el.value ? 'now' : 'clear', el.value || null); await kLive(); }),
  });
}
