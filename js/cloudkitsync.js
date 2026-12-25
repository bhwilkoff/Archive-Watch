/* Sign in with Apple on the web → the SAME CloudKit private database the
 * tvOS / iOS / macOS apps sync through (Decision 022's container,
 * `iCloud.app.archivewatch.tvos`, record type `AWSync`, six fixed-ID
 * records: tombstones / favorites / playlists / progress / channels /
 * channelOrder, each a
 * JSON `payload` blob). Apple's own CloudKit JS does the sign-in (the
 * Apple ID sheet, 2FA and all) and hands this page an authenticated
 * private-database client — no server of ours, no Apple secret.
 *
 * ACTIVATION: set window.AW_CLOUDKIT_API_TOKEN in index.html to a CloudKit
 * JS API token created in CloudKit Console → the container → API Access →
 * "Create API Token" with Sign in with Apple ALLOWED (the token is public
 * by nature, like the Google client ID). Until then every entry point here
 * is a silent no-op and no Apple script loads. docs/web-apple-sync.md.
 *
 * Merge rules are Decision 078's, shared with js/drivesync.js
 * (AWDriveSync.merge): the Apple records are converted to the v2 blob
 * shape, merged into IndexedDB, and the union is written back. A browser
 * signed into BOTH clouds is therefore the one place the two islands meet.
 */
window.AWCloudKitSync = (() => {
  const TOKEN = window.AW_CLOUDKIT_API_TOKEN || '';
  const CONTAINER = 'iCloud.app.archivewatch.tvos';
  const RECORDS = ['tombstones', 'favorites', 'playlists', 'progress', 'channels', 'channelOrder'];
  let DB = null;
  let ui = null;
  let container = null;
  let lastSync = 0;
  let lastError = null;
  let syncing = false;
  // The page says this; the technical message goes to the console.
  const UNREACHED = "Couldn't reach Apple. Sync is unavailable.";

  const configured = () => !!TOKEN;
  // Storage can refuse outright (blocked site data); sync then stays off.
  const flag = (op) => {
    try {
      if (op === 'get') return localStorage.getItem('aw_cksync');
      if (op === 'set') localStorage.setItem('aw_cksync', '1'); else localStorage.removeItem('aw_cksync');
    } catch { /* storage refused */ }
    return null;
  };

  function loadCK() {
    return new Promise((resolve, reject) => {
      if (window.CloudKit) return resolve();
      const s = document.createElement('script');
      s.src = 'https://cdn.apple-cloudkit.com/ck/2/cloudkit.js';
      s.onload = resolve;
      s.onerror = () => reject(new Error('CloudKit JS failed to load'));
      document.head.appendChild(s);
    });
  }

  async function setup() {
    await loadCK();
    if (container) return container;
    window.CloudKit.configure({
      containers: [{
        containerIdentifier: CONTAINER,
        apiTokenAuth: {
          apiToken: TOKEN, persist: true,
          // Apple's HIG: on a dark background the white button. CloudKit
          // JS draws it (logo, type, corner radius) — never restyled here.
          signInButton: { id: 'apple-sign-in-button', theme: 'white' },
          signOutButton: { id: 'apple-sign-out-button', theme: 'white' },
        },
        environment: 'production',
      }],
    });
    container = window.CloudKit.getDefaultContainer();
    return container;
  }

  // --- payload codecs: CloudKit BYTES are base64; the apps write JSON with
  // dates as SECONDS since 1970 (Swift .secondsSince1970).
  const raw = (rec) => {
    const b64 = rec?.fields?.payload?.value;
    if (!b64) return [];
    let list = null;
    try { list = JSON.parse(new TextDecoder().decode(Uint8Array.from(atob(b64), c => c.charCodeAt(0)))); }
    catch { /* reported below */ }
    // Read as empty, the cloud copy would be written over with this browser's.
    if (!Array.isArray(list)) throw new Error('Some synced data could not be read, so nothing was changed.');
    return list;
  };
  // What names an entry. One without it is left out of the merge and written
  // back as it was found.
  const KEY = { favorites: 'archiveID', playlists: 'id', channels: 'id',
                progress: 'archiveID', tombstones: 'key' };
  const readable = (name) => (e) => !KEY[name] || typeof e?.[KEY[name]] === 'string';
  const dec = (rec) => (rec ? raw(rec).filter(readable(rec.recordName)) : []);
  // In chunks: spreading a long history into one fromCharCode call passes
  // every byte as an argument, and past the engine's limit it throws.
  const enc = (arr) => {
    const bytes = new TextEncoder().encode(JSON.stringify(arr));
    let bin = '';
    for (let i = 0; i < bytes.length; i += 0x8000) {
      bin += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
    }
    return btoa(bin);
  };
  const sec = (ms) => (ms ? ms / 1000 : undefined);
  const ms = (s) => (s ? Math.round(s * 1000) : 0);

  function toBlob(recs) {
    const by = Object.fromEntries(recs.map(r => [r.recordName, r]));
    return {
      v: 2,
      favorites: dec(by.favorites).map(f => ({ id: f.archiveID, addedAt: ms(f.addedAt) })),
      playlists: dec(by.playlists).map(p => ({
        id: p.id, name: p.name, archiveIDs: p.archiveIDs || [],
        createdAt: ms(p.createdAt || p.modifiedAt), modifiedAt: ms(p.modifiedAt || p.createdAt),
        ...(Number.isInteger(p.sortIndex) ? { sortIndex: p.sortIndex } : {}),
      })),
      channels: dec(by.channels).map(c => ({
        id: c.id, name: c.name, genre: c.genre ?? null, type: c.contentType ?? null,
        decade: c.decade ?? null, createdAt: ms(c.createdAt),
        ...(c.playlistID ? { playlistID: c.playlistID } : {}),
      })),
      // Apple's ChannelOrderEntry: [{ids, at}] with `at` in seconds; a
      // missing record is no order.
      ...(() => {
        const o = dec(by.channelOrder)
          .filter(e => e && Array.isArray(e.ids) && e.at > 0)
          .sort((a, b) => b.at - a.at)[0];
        return o ? { channelOrder: { ids: o.ids, at: ms(o.at) } } : {};
      })(),
      progress: dec(by.progress).map(p => ({
        id: p.archiveID, position: p.positionSeconds, duration: p.durationSeconds,
        at: ms(p.lastWatchedAt), firstAt: ms(p.firstWatchedAt), plays: p.playCount || 1,
        ...(typeof p.everCompleted === 'boolean' ? { everDone: p.everCompleted } : {}),
      })),
      // Apple keys are "fav:<id>" / "pl:<id>" / "ch:<id>" / "wp:<id>"; the
      // blob carries kind + id. "wp" is a title removed from history.
      tombstones: dec(by.tombstones).map(t => {
        const i = t.key.indexOf(':');
        return { kind: t.key.slice(0, i), id: t.key.slice(i + 1), at: ms(t.deletedAt) };
      }),
    };
  }

  function fromBlob(blob, prior) {
    const by = Object.fromEntries(prior.map(r => [r.recordName, r]));
    // The apps keep fields this page does not (a progress row's series, episode
    // title and completion date): each entry is written over its cloud copy.
    const over = (name, arr) => {
      const was = by[name] ? raw(by[name]) : [];
      if (!KEY[name]) return arr;
      const known = new Map(was.filter(readable(name)).map(e => [e[KEY[name]], e]));
      return [...arr.map(e => ({ ...known.get(e[KEY[name]]), ...e })),
              ...was.filter(e => !readable(name)(e))];
    };
    const rec = (name, arr) => ({
      recordName: name,
      recordType: 'AWSync',
      ...(by[name]?.recordChangeTag ? { recordChangeTag: by[name].recordChangeTag } : {}),
      fields: { payload: { value: enc(over(name, arr)) }, modifiedAt: { value: Date.now() } },
    });
    return [
      rec('favorites', blob.favorites.map(f => ({ archiveID: f.id, addedAt: sec(f.addedAt) }))),
      rec('playlists', blob.playlists.map(p => ({
        id: p.id, name: p.name, archiveIDs: p.archiveIDs,
        // Both are required by Apple's PlaylistEntry: a list missing one
        // fails to decode there and the whole playlists record with it.
        createdAt: sec(p.createdAt || p.modifiedAt || Date.now()),
        modifiedAt: sec(p.modifiedAt || p.createdAt || Date.now()),
        // "My Order" (PlaylistEntry.sortIndex on Apple): dropped here, it
        // would erase the viewer's arrangement on every Apple device.
        ...(Number.isInteger(p.sortIndex) ? { sortIndex: p.sortIndex } : {}),
      }))),
      rec('channels', blob.channels.map(c => ({
        id: c.id, name: c.name, genre: c.genre ?? undefined, contentType: c.type ?? undefined,
        decade: c.decade ?? undefined, createdAt: sec(c.createdAt),
        playlistID: c.playlistID || undefined,
      }))),
      rec('channelOrder', blob.channelOrder
        ? [{ ids: blob.channelOrder.ids, at: sec(blob.channelOrder.at) }] : []),
      rec('progress', blob.progress.map(p => ({
        archiveID: p.id, positionSeconds: p.position, durationSeconds: p.duration,
        lastWatchedAt: sec(p.at), firstWatchedAt: sec(p.firstAt), playCount: p.plays || 1,
        everCompleted: p.everDone,
        ...(p.everDone === false ? { completedAt: undefined } : {}),
      }))),
      rec('tombstones', blob.tombstones.map(t => ({ key: t.kind + ':' + t.id, deletedAt: sec(t.at) }))),
    ];
  }

  async function syncNow() {
    if (!configured() || !DB || syncing) return;
    const c = await setup().catch(e => { console.warn('[cksync]', e); lastError = UNREACHED; render(); return null; });
    if (!c) return;
    syncing = true;
    try {
      const auth = await c.setUpAuth();
      if (!auth) { render(); return; }            // signed out: the Apple button is showing
      const db = c.privateCloudDatabase;
      const fetched = await db.fetchRecords(RECORDS);
      if (fetched.hasErrors) {
        // A record that does not exist yet is not an error for us.
        const real = fetched.errors.filter(e => e.ckErrorCode !== 'NOT_FOUND');
        if (real.length) throw new Error(real[0].reason || real[0].ckErrorCode);
      }
      const prior = fetched.records || [];
      const merged = await window.AWDriveSync.merge(toBlob(prior));
      const saved = await db.saveRecords(fromBlob(merged, prior));
      if (saved.hasErrors) throw new Error(saved.errors[0].reason || saved.errors[0].ckErrorCode);
      lastSync = Date.now();
      lastError = null;
      flag('set');
      render();
      window.dispatchEvent(new CustomEvent('aw-sync-done'));
    } catch (e) {
      lastError = UNREACHED;
      render();
      console.warn('[cksync]', e);
    } finally {
      syncing = false;
    }
  }

  function render() {
    if (!ui || !configured()) return;
    ui.hidden = false;
    ui.replaceChildren();
    // CloudKit JS renders Apple's own sign-in / sign-out buttons into these
    // two ids; it shows whichever applies after setUpAuth().
    const inBtn = document.createElement('div'); inBtn.id = 'apple-sign-in-button';
    const outBtn = document.createElement('div'); outBtn.id = 'apple-sign-out-button';
    ui.append(inBtn, outBtn);
    // A status line only once signed in; never a caption under the button
    // (WEB-DESIGN §4.5).
    if (lastSync || flag('get')) {
      const status = document.createElement('span');
      status.className = 'sync-hint';
      status.textContent = lastSync
        ? `iCloud synced ${new Date(lastSync).toLocaleTimeString()}` : 'iCloud sync on';
      ui.append(status);
    }
    if (lastError) {
      const err = document.createElement('span');
      err.className = 'sync-error';
      err.textContent = ' ' + lastError;
      const again = document.createElement('button');
      again.type = 'button';
      again.className = 'sync-out';
      again.textContent = 'Try Again';
      again.onclick = retry;
      ui.append(err, again);
    }
  }

  // Apple's script (~1 MB) loads only for someone who has signed in here, or
  // who opens the Library, where its button lives — never on every visit.
  let activated = false;
  function activate() {
    if (activated) return;
    activated = true;
    setup().then(c => {
      c.setUpAuth().then(user => { if (user) syncNow(); });
      c.whenUserSignsIn().then(() => syncNow());
      c.whenUserSignsOut().then(() => { flag('remove'); lastSync = 0; render(); });
    }).catch(e => { console.warn('[cksync]', e); activated = false; lastError = UNREACHED; render(); });
  }

  async function retry() {
    lastError = null;
    render();
    activate();
    if (flag('get')) await syncNow();
  }

  return {
    init(db, uiHost) {
      DB = db; ui = uiHost;
      if (!configured()) return;   // silent until the CloudKit token is configured
      render();
      const onLibrary = () => /^#\/library/.test((window.location && window.location.hash) || '');
      if (flag('get') || onLibrary()) activate();
      else window.addEventListener('hashchange', () => { if (onLibrary()) activate(); });
      document.addEventListener('visibilitychange', () => {
        if (!document.hidden && flag('get')) syncNow();
      });
      setInterval(() => { if (!document.hidden && flag('get')) syncNow(); }, 90_000);
    },
    nudge() { if (configured() && flag('get')) syncNow(); },
    // See the note in js/drivesync.js — the shared-playlist view asks both
    // islands whether there is anywhere to import into.
    isSignedIn() { return Boolean(configured() && flag('get')); },
  };
})();
