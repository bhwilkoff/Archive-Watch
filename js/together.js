/* Watch Together rooms on the WEB — SHAREPLAY §11.
 *
 * WHY THE WEB MATTERS HERE MORE THAN ANYWHERE. §11.6's whole premise is that a
 * room link "has to open for somebody with no app at all", the same promise
 * playlist sharing makes. Without this file that promise was false: the link
 * landed on a page that did nothing. A browser cannot BROADCAST (it cannot
 * speak RTMP) and it can certainly WATCH, which is the only half a joiner
 * needs.
 *
 * The rule and the arithmetic are deliberately the same as the apps', and the
 * input table in tools/test_together_web.mjs is the one §8.28 (Swift), §8.29
 * (the Worker) and StudioRoomTest (Kotlin) all assert. Four implementations of
 * one rule is four chances to disagree about what a heard "oh" means, and the
 * only thing keeping them honest is that table.
 */
(function (global) {
  'use strict';

  const ALPHABET = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';
  const CODE_LENGTH = 4;

  /** Crockford Base32, mapping the glyphs a listener actually mistypes. */
  function normalizeCode(typed) {
    if (typeof typed !== 'string') return null;
    let out = '';
    for (const ch of typed.toUpperCase()) {
      if (ch === ' ' || ch === '-' || ch === '_') continue;
      if (ch === 'I' || ch === 'L') { out += '1'; continue; }
      if (ch === 'O') { out += '0'; continue; }
      if (ch === 'U') return null;
      if (!ALPHABET.includes(ch)) return null;
      out += ch;
    }
    return out.length === CODE_LENGTH ? out : null;
  }

  /** `#/together/CODE-filmID` — the film id may itself contain dashes, which
   *  archive ids routinely do, so split on the FIRST separator only. */
  function parseRoute(seg) {
    if (!seg) return null;
    const i = seg.indexOf('-');
    if (i < 0) return null;
    const code = normalizeCode(seg.slice(0, i));
    const filmID = seg.slice(i + 1);
    return code && filmID ? { code, filmID } : null;
  }

  // ---- the arithmetic, matching StudioSync.swift (§8.27)

  const TOLERANCE = 0.150;
  const SEEK_THRESHOLD = 2.0;
  const NUDGE_FAST = 1.03;
  const NUDGE_SLOW = 0.97;
  const POLL_FAST = 2.0;
  const POLL_IDLE = 10.0;
  const IDLE_AFTER = 60.0;
  // Just joined: further out than this is seeked, not nudged (at 3% a second
  // of drift takes half a minute to close).
  const JOIN_TOLERANCE = 0.5;
  const JOIN_SEEKS = 2;       // one to time a seek, one aimed ahead by it

  /** A PAUSED film does not advance. An elapsed-time formula that forgets to
   *  ask is the single easiest mistake here. */
  function expectedPosition(state, serverNow) {
    if (state.paused) return state.position;
    return state.position + Math.max(0, serverNow - state.atServerTime) * state.rate;
  }

  /** Cristian's algorithm. The error bound is RTT/2, which is WHY the fastest
   *  exchange is the one to keep — averaging mixes a good measurement with bad
   *  ones and discards the bound. */
  function sampleOffset(sentAt, serverTime, receivedAt) {
    return {
      offset: serverTime - (sentAt + receivedAt) / 2,
      rtt: Math.max(0, receivedAt - sentAt),
      error: Math.max(0, receivedAt - sentAt) / 2,
    };
  }

  /** What the PLAYER should be made to do — applied silently, never asked of
   *  a person (§11.2a). */
  function correction(localPosition, localPaused, state, serverNow) {
    if (state.paused !== localPaused) return { kind: 'setPaused', paused: state.paused };
    // Paused on the host's FRAME, not merely paused (same rule as StudioSync).
    if (state.paused) {
      return Math.abs(state.position - localPosition) > TOLERANCE
        ? { kind: 'seek', to: state.position } : { kind: 'none' };
    }
    const expected = expectedPosition(state, serverNow);
    const drift = expected - localPosition;       // positive = behind
    const magnitude = Math.abs(drift);
    if (magnitude <= TOLERANCE) return { kind: 'none' };
    if (magnitude >= SEEK_THRESHOLD) return { kind: 'seek', to: expected };
    return { kind: 'nudge', rate: drift > 0 ? NUDGE_FAST : NUDGE_SLOW };
  }

  function pollInterval(secondsSinceChange) {
    return secondsSinceChange >= IDLE_AFTER ? POLL_IDLE : POLL_FAST;
  }

  // ---- the client

  /* THE WORKER IS NOT ON archivewatch.org — that host is GitHub Pages, and a
     same-origin call would reach it and 404. The Worker answers at its own
     workers.dev origin, which is where the privacy counter has always posted
     (AW_BEACON_ORIGIN in watch.js). Cross-origin, so together.js sets CORS. */
  const DEFAULT_BASE = 'https://archivewatch-pulse.benwilkoff.workers.dev';

  function Client(base) {
    this.base = base === undefined || base === null ? DEFAULT_BASE : base;
    this.clock = null;          // the FASTEST sample, never the newest
    this.code = null;
    this.state = null;
    this.generationChangedAt = 0;
  }

  Client.prototype.serverNow = function () {
    return Date.now() / 1000 + (this.clock ? this.clock.offset : 0);
  };

  Client.prototype.poll = async function () {
    if (!this.code) throw new Error('no room');
    const sentAt = Date.now() / 1000;
    const r = await fetch(`${this.base}/together/${this.code}`, { cache: 'no-store' });
    const receivedAt = Date.now() / 1000;
    if (r.status === 404 || r.status === 410) throw new Error('room ended');
    if (!r.ok) throw new Error(`HTTP ${r.status}`);
    const o = await r.json();

    const s = sampleOffset(sentAt, o.serverTime, receivedAt);
    // A slow exchange is not merely imprecise; its bound is RTT/2, so
    // replacing a fast sample with a slow one makes the clock WORSE while
    // looking like an update.
    if (!this.clock || s.rtt < this.clock.rtt) this.clock = s;

    const prev = this.state ? this.state.generation : null;
    this.state = {
      filmID: o.filmID, position: o.position, atServerTime: o.atServerTime,
      rate: o.rate || 1, paused: !!o.paused, generation: o.generation || 1,
      // The HOST's copy, `<item>/<file>` — the file every guest plays.
      copy: typeof o.copy === 'string' ? o.copy : null,
    };
    if (this.state.generation !== prev) this.generationChangedAt = Date.now() / 1000;
    return this.state;
  };

  /** "I'm here" — an anonymous token, made fresh per join, tied to nothing;
   *  only a COUNT is ever read back (owner, 2026-09-23). Best-effort. */
  Client.prototype.sayHere = async function (token) {
    if (!this.code) return;
    try {
      await fetch(`${this.base}/together/${this.code}/here`, {
        method: 'POST', headers: { 'content-type': 'application/json' },
        body: JSON.stringify({ token }),
      });
    } catch (e) { /* a missed ping only makes the count lag */ }
  };

  Client.prototype.nextPollDelay = function () {
    const quiet = this.generationChangedAt
      ? Date.now() / 1000 - this.generationChangedAt : 0;
    return pollInterval(quiet);
  };

  /** Drive a <video> from a room. Silent: nobody is ever asked to pause.
   *
   *  A GUEST'S OWN pause or scrub is answered at once. The browser's controls
   *  stay (volume, fullscreen and captions are the guest's), so a guest can
   *  still press pause or drag the bar — and the room used to undo it on the
   *  next poll, up to ten seconds later, which reads as the player fighting
   *  them. Now the room re-asserts itself immediately and `onOverride` lets
   *  the page say who holds the film. */
  function follow(video, client, onEnded, onOverride) {
    let stopped = false;
    let hostRate = 1;
    let timer = null;
    let appliedAt = 0;          // when WE last moved the player
    // AIMED AHEAD by how long a seek takes here, as Apple's follower does
    // (§11.3): the host keeps playing while this one seeks, so a seek to
    // where the host WAS lands behind and then spends up to half a minute
    // catching up at +3%. The lead is this browser's own last seek time.
    // ZERO until measured. A default lead is a guess, and in a browser it is
    // a wrong one: seeking buffered mp4 is near-instant, and §8.66 landed
    // 0.27 s AHEAD with the iPhone's 0.5 and 0.2-0.26 ahead with 0.2, against
    // 0.03 with none. Only a seek this browser has timed may aim ahead.
    let seekLead = 0;
    let seekStartedAt = 0;
    const OWN_EVENT_MS = 1500;  // a pause/seek this soon after ours is ours
    // THE JOIN lands behind by however long the film took to load and seek.
    // Under SEEK_THRESHOLD that was left to the nudge, so a guest ran up to
    // 2 s late for up to a minute (measured 2026-12-23: 1.1 s, still 0.83
    // behind 12 s later).
    let joinSeeks = JOIN_SEEKS;

    async function tick() {
      if (stopped) return;
      clearTimeout(timer);
      try {
        const state = await client.poll();
        hostRate = state.rate || 1;
        const now = client.serverNow();
        let c = correction(video.currentTime, video.paused, state, now);
        if (joinSeeks && !video.paused && !video.seeking && video.readyState >= 3) {
          const to = expectedPosition(state, now);
          if (Math.abs(to - video.currentTime) <= JOIN_TOLERANCE) joinSeeks = 0;
          else { c = { kind: 'seek', to }; joinSeeks--; }
        }
        apply(c);
      } catch (e) {
        if (String(e.message).includes('ended')) { stopped = true; onEnded && onEnded(); return; }
        // A poll that failed is a poll, not a reason to stop a film.
      }
      if (!stopped) timer = setTimeout(tick, client.nextPollDelay() * 1000);
    }

    function apply(c) {
      // Only moves that fire a pause/seeking event of their own; a resume
      // fires neither, and counting it would swallow the guest's next scrub.
      if (c.kind === 'seek' || (c.kind === 'setPaused' && c.paused)) appliedAt = Date.now();
      switch (c.kind) {
        case 'none':
          // Back to the HOST's rate, not to 1: a nudge left in place plays
          // the rest of the film 3% fast.
          if (!video.paused && video.playbackRate !== hostRate) video.playbackRate = hostRate;
          break;
        case 'nudge': video.playbackRate = hostRate * c.rate; break;
        case 'seek': {
          const lead = video.paused ? 0 : seekLead * hostRate;
          seekStartedAt = Date.now();
          video.currentTime = c.to + lead;
          break;
        }
        case 'setPaused':
          if (c.paused) video.pause();
          else { video.playbackRate = hostRate; video.play().catch(() => {}); }
          break;
      }
    }

    // Say "I'm here" every 30 s, so the host sees friends arrive.
    const bytes = new Uint8Array(16);
    crypto.getRandomValues(bytes);
    const token = Array.from(bytes, b => b.toString(16).padStart(2, '0')).join('');
    const here = () => { if (!stopped) client.sayHere(token); };
    here();
    const hereTimer = setInterval(here, 30000);

    const seeked = () => {
      if (!seekStartedAt) return;
      seekLead = Math.min(3, Math.max(0, (Date.now() - seekStartedAt) / 1000));
      seekStartedAt = 0;
    };
    video.addEventListener('seeked', seeked);

    const guestMoved = () => {
      if (stopped || Date.now() - appliedAt < OWN_EVENT_MS) return;
      onOverride && onOverride();
      tick();
    };
    video.addEventListener('pause', guestMoved);
    video.addEventListener('seeking', guestMoved);

    tick();
    return {
      stop() {
        stopped = true;
        clearTimeout(timer);
        clearInterval(hereTimer);
        video.removeEventListener('pause', guestMoved);
        video.removeEventListener('seeking', guestMoved);
        video.removeEventListener('seeked', seeked);
        video.playbackRate = 1;
      },
    };
  }

  /** The archive.org URL for a room's copy, or null. Built HERE, so a room can
   *  only ever name a file on archive.org — the Worker's normalizeCopy, again.
   *  Owner, 2026-09-26: "The host chooses the video that all Watch Together
   *  participants should be watching." */
  function copyURL(path) {
    if (typeof path !== 'string' || path.length > 520) return null;
    const slash = path.indexOf('/');
    if (slash < 1) return null;
    const item = path.slice(0, slash);
    const name = path.slice(slash + 1);
    if (!/^[A-Za-z0-9._@:+-]{1,120}$/.test(item) || !name || name.startsWith('/')) return null;
    if (name.includes('..') || name.includes('\\') || /[\u0000-\u001f]/.test(name)) return null;
    return `https://archive.org/download/${encodeURIComponent(item)}/` +
      name.split('/').map(encodeURIComponent).join('/');
  }

  const API = {
    ALPHABET, CODE_LENGTH, normalizeCode, parseRoute, copyURL,
    expectedPosition, sampleOffset, correction, pollInterval,
    TOLERANCE, SEEK_THRESHOLD, NUDGE_FAST, NUDGE_SLOW, POLL_FAST, POLL_IDLE, IDLE_AFTER,
    Client, follow, DEFAULT_BASE,
  };
  if (typeof module !== 'undefined' && module.exports) module.exports = API;
  else global.Together = API;
})(typeof globalThis !== 'undefined' ? globalThis : this);
