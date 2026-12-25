/* Cross-device sync for the web viewer via the user's OWN Google Drive
 * (App Data folder) — Decision 028's no-backend analog of CloudKit: the
 * data lives in the user's account, we never see it, and Android shares
 * the same blob so a phone and a browser converge.
 *
 * ACTIVATION: set window.AW_GOOGLE_CLIENT_ID in index.html to the OAuth
 * client ID (owner action — see docs/google-oauth-setup.md). Until then
 * every entry point here is a silent no-op and no Google script loads.
 *
 * Blob: one JSON file `awsync.json` in the appDataFolder, mirroring the
 * CloudKit AWSync payload shapes (favorites / playlists / progress with
 * history fields / channels) so the merge rules match Decision 078:
 * position is last-writer-wins by `at`; HISTORY is a union (earliest
 * firstAt, max plays, everDone-anywhere = everywhere); favorites and
 * playlists last-writer-wins; deletions carry TOMBSTONES (v2) so a
 * removal made here never resurrects from a device that still has it.
 */
window.AWDriveSync = (() => {
  // Google's own four-colour "G" (brand asset), inline so the site ships no
  // third-party files (WEB-DESIGN 8.2).
  const GOOGLE_G = '<svg class="gsi-btn-logo" viewBox="0 0 48 48" aria-hidden="true">'
    + '<path fill="#EA4335" d="M24 9.5c3.54 0 6.71 1.22 9.21 3.6l6.85-6.85C35.9 2.38 30.47 0 24 0 14.62 0 6.51 5.38 2.56 13.22l7.98 6.19C12.43 13.72 17.74 9.5 24 9.5z"/>'
    + '<path fill="#4285F4" d="M46.98 24.55c0-1.57-.15-3.09-.38-4.55H24v9.02h12.94c-.58 2.96-2.26 5.48-4.78 7.18l7.73 6c4.51-4.18 7.09-10.36 7.09-17.65z"/>'
    + '<path fill="#FBBC05" d="M10.53 28.59c-.48-1.45-.76-2.99-.76-4.59s.27-3.14.76-4.59l-7.98-6.19C.92 16.46 0 20.12 0 24c0 3.88.92 7.54 2.56 10.78l7.97-6.19z"/>'
    + '<path fill="#34A853" d="M24 48c6.48 0 11.93-2.13 15.89-5.81l-7.73-6c-2.15 1.45-4.92 2.3-8.16 2.3-6.26 0-11.57-4.22-13.47-9.91l-7.98 6.19C6.51 42.62 14.62 48 24 48z"/>'
    + '</svg>';
  const CLIENT_ID = window.AW_GOOGLE_CLIENT_ID || '';
  const SCOPE = 'https://www.googleapis.com/auth/drive.appdata';
  const FILE = 'awsync.json';
  let DB = null;
  let token = null;
  let tokenClient = null;
  let lastSync = 0;
  let lastError = null;
  // The page says this; the technical message goes to the console.
  const UNREACHED = "Couldn't sync with Google Drive.";
  let pendingResolve = null;
  let ui = null;

  const configured = () => !!CLIENT_ID;
  // Storage can refuse outright (blocked site data); sync then stays off.
  const flag = (op, v) => {
    try {
      if (op === 'get') return localStorage.getItem('aw_gsync');
      if (op === 'set') localStorage.setItem('aw_gsync', v); else localStorage.removeItem('aw_gsync');
    } catch { /* storage refused */ }
    return null;
  };
  const signedIn = () => !!flag('get');

  function loadGIS() {
    return new Promise((resolve, reject) => {
      if (window.google?.accounts?.oauth2) return resolve();
      const s = document.createElement('script');
      s.src = 'https://accounts.google.com/gsi/client';
      s.onload = resolve;
      s.onerror = reject;
      document.head.appendChild(s);
    });
  }

  async function getToken(interactive) {
    await loadGIS();
    tokenClient ||= google.accounts.oauth2.initTokenClient({
      client_id: CLIENT_ID, scope: SCOPE, callback: () => {},
      // Never silent (per-ecosystem-sync-islands rule 3): a blocked popup
      // or a dismissed consent is SAID on the Library page, not swallowed.
      error_callback: (e) => {
        lastError = e?.type === 'popup_failed_to_open'
          ? 'Your browser blocked the Google sign-in window — allow pop-ups for this site and try again.'
          : e?.type === 'popup_closed' ? 'Google sign-in was closed before finishing.'
          : UNREACHED;
        if (lastError === UNREACHED) console.warn('[sync] sign-in', e);
        render();
        pendingResolve?.(null); pendingResolve = null;
      },
    });
    return new Promise((resolve) => {
      pendingResolve = resolve;
      tokenClient.callback = (resp) => {
        if (resp.access_token) {
          token = resp.access_token;
          lastError = null;
          flag('set', '1');
        } else if (resp.error) {
          console.warn('[sync] sign-in', resp.error);
          lastError = UNREACHED;
        }
        pendingResolve = null;
        resolve(resp.access_token || null);
      };
      tokenClient.requestAccessToken({ prompt: interactive ? 'consent' : '' });
    });
  }

  async function drive(path, opts = {}) {
    const r = await fetch(`https://www.googleapis.com${path}`, {
      ...opts,
      headers: { Authorization: `Bearer ${token}`, ...(opts.headers || {}) },
    });
    if (r.status === 401) throw new Error('auth');
    return r;
  }

  // A READ THAT FAILED IS NOT AN EMPTY CLOUD. These used to answer a 5xx or a
  // 403 quota error with "no file" / "no data", and the merge then wrote this
  // browser's state over the phone's: a new file beside the old one, or a
  // PATCH of a blob that never saw the cloud's. Only an OK answer is data.
  async function findFile() {
    const r = await drive(
      `/drive/v3/files?spaces=appDataFolder&q=name%3D%27${FILE}%27&fields=files(id)`);
    if (!r.ok) throw new Error(`Drive ${r.status}`);
    const d = await r.json();
    if (!d || !Array.isArray(d.files)) throw new Error('Drive answered without a file list');
    return d.files[0]?.id || null;
  }

  async function pull(fileId) {
    const r = await drive(`/drive/v3/files/${fileId}?alt=media`);
    if (!r.ok) throw new Error(`Drive ${r.status}`);
    return r.json();
  }

  async function push(fileId, blob) {
    const body = JSON.stringify(blob);
    let r;
    if (fileId) {
      r = await drive(`/upload/drive/v3/files/${fileId}?uploadType=media`, {
        method: 'PATCH', headers: { 'Content-Type': 'application/json' }, body,
      });
    } else {
      const meta = { name: FILE, parents: ['appDataFolder'] };
      const boundary = 'awsyncb';
      r = await drive(`/upload/drive/v3/files?uploadType=multipart`, {
        method: 'POST',
        headers: { 'Content-Type': `multipart/related; boundary=${boundary}` },
        body: `--${boundary}\r\nContent-Type: application/json\r\n\r\n${JSON.stringify(meta)}` +
              `\r\n--${boundary}\r\nContent-Type: application/json\r\n\r\n${body}\r\n--${boundary}--`,
      });
    }
    if (!r.ok) throw new Error(`Drive ${r.status}`);
  }

  // Merge cloud state into IndexedDB and return the union blob to push
  // back. v2 blob, field-for-field the Android DriveSync's (google flavor):
  //   favorites   union minus tombstones
  //   playlists   last writer wins by modifiedAt (sortIndex with it), minus tombstones
  //   channels    union minus tombstones (Android says contentType, we say type), playlistID kept
  //   channelOrder  { ids, at } — the guide order, newest `at` (epoch ms) wins
  //   progress    position LWW by `at`; HISTORY is a UNION (Decision 078)
  //   tombstones  union, 90-day TTL; a re-add newer than its stone clears it
  const TOMB_TTL = 90 * 24 * 3600_000;
  async function merge(cloud) {
    const c = cloud || {};
    const now = Date.now();

    const tombs = new Map();
    for (const t of await DB.tombstones().catch(() => [])) tombs.set(t.kind + ':' + t.id, t.at);
    for (const t of c.tombstones || []) {
      const k = t.kind + ':' + t.id;
      if ((t.at || 0) > (tombs.get(k) || 0)) tombs.set(k, t.at);
    }
    for (const [k, at] of tombs) if (now - at > TOMB_TTL) tombs.delete(k);
    const dead = (kind, id, itemAt) => (tombs.get(kind + ':' + id) || 0) > (itemAt || 0);

    const localFavs = await DB.favorites();
    const favs = new Map(localFavs.map(f => [f.id, f]));
    for (const f of c.favorites || []) {
      if (!f?.id) continue;
      const mine = favs.get(f.id);
      if (!mine || (f.addedAt || 0) > (mine.addedAt || 0)) favs.set(f.id, { id: f.id, addedAt: f.addedAt || now });
    }
    for (const [id, f] of [...favs]) if (dead('fav', id, f.addedAt)) favs.delete(id);
    const localFavIDs = new Set(localFavs.map(f => f.id));
    for (const [id, f] of favs) if (!localFavIDs.has(id)) await DB.saveFavorite(f);
    for (const id of localFavIDs) if (!favs.has(id)) await DB.removeFavoriteRaw(id);

    const localPls = await DB.playlists().catch(() => []);
    const pls = new Map(localPls.map(p => [p.id, p]));
    for (const p of c.playlists || []) {
      if (!p?.id) continue;
      const mine = pls.get(p.id);
      if (!mine || (p.modifiedAt || 0) > (mine.modifiedAt || 0)) {
        // createdAt is the list's own, never this pull's; sortIndex is the
        // viewer's "My Order" place, which a writer that drops it erases on
        // every other device.
        const pl = { id: p.id, name: p.name || '', archiveIDs: (p.archiveIDs || []).filter(Boolean),
                     createdAt: p.createdAt || mine?.createdAt || p.modifiedAt || now,
                     modifiedAt: p.modifiedAt || now };
        if (Number.isInteger(p.sortIndex)) pl.sortIndex = p.sortIndex;
        pls.set(p.id, pl);
      }
    }
    for (const [id, p] of [...pls]) if (dead('pl', id, p.modifiedAt)) pls.delete(id);
    const localPlByID = new Map(localPls.map(p => [p.id, p]));
    for (const [id, p] of pls) {
      const mine = localPlByID.get(id);
      if (!mine || (p.modifiedAt || 0) > (mine.modifiedAt || 0)) await DB.savePlaylistRaw(p);
    }
    for (const id of localPlByID.keys()) if (!pls.has(id)) await DB.removePlaylistRaw(id);

    const localChs = await DB.userChannels().catch(() => []);
    const chs = new Map(localChs.map(ch => [ch.id, ch]));
    for (const ch of c.channels || []) {
      if (!ch?.id || chs.has(ch.id)) continue;
      // playlistID is a playlist channel's source; a writer that drops it
      // turns the channel into an empty filter channel on every device.
      chs.set(ch.id, { id: ch.id, name: ch.name || '', type: ch.type ?? ch.contentType ?? null,
                       genre: ch.genre ?? null, decade: ch.decade ?? null, createdAt: ch.createdAt || now,
                       ...(ch.playlistID ? { playlistID: ch.playlistID } : {}) });
    }
    for (const [id, ch] of [...chs]) if (dead('ch', id, ch.createdAt)) chs.delete(id);
    const localChIDs = new Set(localChs.map(ch => ch.id));
    for (const [id, ch] of chs) if (!localChIDs.has(id)) await DB.saveUserChannel(ch);
    for (const id of localChIDs) if (!chs.has(id)) await DB.removeUserChannelRaw(id);

    // The viewer's channel order: one record, newest `at` wins.
    const okOrder = o => o && Array.isArray(o.ids) && Number(o.at) > 0;
    const localOrder = DB.channelOrder ? await DB.channelOrder().catch(() => null) : null;
    let order = okOrder(localOrder) ? { ids: localOrder.ids, at: localOrder.at } : null;
    if (okOrder(c.channelOrder) && c.channelOrder.at > (order?.at || 0)) {
      order = { ids: c.channelOrder.ids.filter(id => typeof id === 'string'), at: c.channelOrder.at };
      await DB.saveChannelOrder?.(order.ids, order.at);
    }

    const prog = new Map((await DB.progress()).map(p => [p.id, p]));
    for (const p of c.progress || []) {
      if (!p?.id) continue;
      const mine = prog.get(p.id);
      // Removed from history on some device, and not watched since.
      if (dead('wp', p.id, Math.max(p.at || 0, mine?.at || 0))) continue;
      if (!mine) {
        prog.set(p.id, p);
        await DB.putProgressRaw(p);
      } else {
        const winner = (p.at || 0) > (mine.at || 0) ? { ...mine, ...p } : { ...mine };
        // HISTORY = union (Decision 078).
        winner.firstAt = Math.min(mine.firstAt || mine.at || now, p.firstAt || p.at || now);
        winner.plays = Math.max(mine.plays || 1, p.plays || 1);
        // Android's `mergedEverDone`: when both carry the flag the newer
        // record wins, so Mark as Not Watched stays; a record without it
        // only ever adds.
        const done = mine.everDone === undefined ? p.everDone
          : p.everDone === undefined ? mine.everDone
          : (p.at || 0) > (mine.at || 0) ? p.everDone : mine.everDone;
        if (done === undefined) delete winner.everDone;
        else winner.everDone = !!done;
        prog.set(p.id, winner);
        await DB.putProgressRaw(winner);
      }
    }

    for (const [id, p] of [...prog]) {
      if (dead('wp', id, p.at)) { prog.delete(id); await DB.removeProgressRaw(id); }
    }
    for (const [k, at] of tombs) {
      const i = k.indexOf(':');
      await DB.putTombstone(k.slice(0, i), k.slice(i + 1), at);
    }

    return {
      v: 2, at: now,
      favorites: [...favs.values()],
      playlists: [...pls.values()],
      channels: [...chs.values()].map(ch => ({ ...ch, contentType: ch.type ?? null })),
      ...(order ? { channelOrder: { ids: order.ids, at: order.at } } : {}),
      progress: [...prog.values()],
      tombstones: [...tombs].map(([k, at]) => {
        const i = k.indexOf(':');
        return { kind: k.slice(0, i), id: k.slice(i + 1), at };
      }),
    };
  }

  // True when the viewer is signed in but this page has no access token
  // yet. Google's token client cannot obtain one silently — every
  // requestAccessToken() OPENS A WINDOW — so a token is only ever asked for
  // behind a click. Before this, init() asked on page load, on every
  // tab-focus and every 90 seconds: the owner opened a shared playlist and
  // got a Google login popup, then another one each time it was dismissed
  // (2026-09-15).
  let needsReconnect = false;

  let syncing = false;
  async function syncNow(interactive = false) {
    if (!configured() || !DB) return;
    if (!signedIn() && !interactive) return;
    if (!token && !interactive) { needsReconnect = true; render(); return; }
    // One sync at a time: two overlapping runs each read the cloud before
    // the other wrote it, and the second write erased the first.
    if (syncing) { again = true; return; }
    syncing = true;
    try {
      if (!token && !(await getToken(interactive))) return;
      needsReconnect = false;
      let fileId = await findFile();
      const cloud = fileId ? await pull(fileId) : null;
      const mergedBlob = await merge(cloud);
      await push(fileId, mergedBlob);
      lastSync = Date.now();
      lastNudged = lastSync;
      lastError = null;
      render();
      window.dispatchEvent(new CustomEvent('aw-sync-done'));
    } catch (e) {
      if (e.message === 'auth') { token = null; }
      // Never "Synced" over a sync that did not finish.
      lastSync = 0;
      lastError = e.message === 'auth' ? 'Google Drive access expired — sign in again.' : UNREACHED;
      render();
      console.warn('[sync]', e);
    } finally {
      syncing = false;
      if (again) { again = false; nudge(); }
    }
  }

  // An edit asks for a sync; at most one a minute reaches Drive, and one
  // that arrives inside the minute waits for its end rather than vanishing.
  const NUDGE_GAP = 60_000;
  let again = false;
  let lastNudged = 0;
  let nudgeTimer = null;
  function nudge() {
    if (!configured() || !signedIn() || nudgeTimer) return;
    const wait = lastNudged + NUDGE_GAP - Date.now();
    if (wait <= 0) { lastNudged = Date.now(); syncNow(false); return; }
    nudgeTimer = setTimeout(() => { nudgeTimer = null; lastNudged = Date.now(); syncNow(false); }, wait);
  }

  function signOut() {
    flag('remove');
    token = null;
    render();
  }

  function render() {
    if (!ui || !configured()) return;
    ui.hidden = false;
    if (signedIn()) {
      ui.innerHTML = '';
      const span = document.createElement('span');
      span.textContent = lastSync
        ? `Synced ${new Date(lastSync).toLocaleTimeString()} · `
        : (needsReconnect ? 'Sync paused · ' : 'Sync on · ');
      if (needsReconnect) {
        const re = document.createElement('button');
        re.type = 'button';
        re.className = 'sync-out';
        re.textContent = 'Reconnect Google';
        re.onclick = () => syncNow(true);
        ui.append(span, re);
        const sep = document.createElement('span');
        sep.textContent = ' · ';
        ui.append(sep);
        span.textContent = 'Sync paused · ';
      } else {
        ui.append(span);
      }
      const out = document.createElement('button');
      out.type = 'button';
      out.className = 'sync-out';
      out.textContent = 'Sign out of Google';
      out.onclick = signOut;
      ui.append(out);
    } else {
      ui.innerHTML = '';
      // Google's branding guidelines for a custom "Sign in with Google"
      // button: the four-colour "G" at 20px on the left, Roboto Medium 14px,
      // 40px tall, the dark theme (#131314 / #8E918F / #E3E3E3) on a dark
      // page, and the approved text — never a plain <button> with our own
      // wording (owner report 2026-09-10).
      const btn = document.createElement('button');
      btn.type = 'button';
      btn.className = 'gsi-btn';
      btn.setAttribute('aria-label', 'Sign in with Google');
      btn.innerHTML = GOOGLE_G + '<span class="gsi-btn-label">Sign in with Google</span>';
      btn.onclick = () => syncNow(true);
      ui.append(btn);   // no caption: WEB-DESIGN §4.5 (status only once signed in)
    }
    if (lastError) {
      const err = document.createElement('span');
      err.className = 'sync-error';
      err.textContent = ' ' + lastError;
      const retry = document.createElement('button');
      retry.type = 'button';
      retry.className = 'sync-out';
      retry.textContent = 'Try Again';
      retry.onclick = () => { lastError = null; syncNow(true); };
      ui.append(err, retry);
    }
  }

  return {
    init(db, uiHost) {
      DB = db; ui = uiHost;
      if (!configured()) return;   // silent until a client ID is configured
      render();
      if (signedIn()) syncNow(false);
      // Re-sync when the tab regains focus and every 90s while visible.
      document.addEventListener('visibilitychange', () => {
        if (!document.hidden) syncNow(false);
      });
      setInterval(() => { if (!document.hidden) syncNow(false); }, 90_000);
    },
    nudge,
    // Read by the shared-playlist view: an import needs somewhere to put
    // the list, and signed out there is nowhere. Exposed rather than
    // letting a caller reach for the module's internals.
    isSignedIn() { return Boolean(configured() && signedIn()); },
    // The merge is shared with js/cloudkitsync.js (Apple's island reaches
    // the browser through CloudKit JS); one set of rules, two clouds.
    merge,
  };
})();
