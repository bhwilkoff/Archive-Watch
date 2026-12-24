#!/usr/bin/env node
// A sync from this browser must not take anything away from the apps: the
// fields the page does not keep (a progress row's series and episode title),
// an entry it cannot read, a record it cannot read at all, and Mark as Not
// Watched made on another device. Runs the shipped js/drivesync.js and
// js/cloudkitsync.js against an in-memory IndexedDB and a fake CloudKit.
import { readFileSync } from 'node:fs';

const read = f => readFileSync(new URL(`../${f}`, import.meta.url), 'utf8');
const drive = read('js/drivesync.js'), cloud = read('js/cloudkitsync.js');
function fakeDB(seed = {}) {
  const st = { favorites: new Map(), playlists: new Map(), channels: new Map(), progress: new Map(), tombstones: new Map() };
  for (const p of seed.progress || []) st.progress.set(p.id, structuredClone(p));
  const all = m => [...m.values()].map(v => structuredClone(v));
  return {
    st,
    tombstones: async () => all(st.tombstones),
    putTombstone: async (kind, id, at) => { st.tombstones.set(kind + ':' + id, { kind, id, at }); },
    favorites: async () => all(st.favorites),
    saveFavorite: async f => { st.favorites.set(f.id, f); },
    removeFavoriteRaw: async id => { st.favorites.delete(id); },
    playlists: async () => all(st.playlists),
    savePlaylistRaw: async p => { st.playlists.set(p.id, structuredClone(p)); },
    removePlaylistRaw: async id => { st.playlists.delete(id); },
    userChannels: async () => all(st.channels),
    saveUserChannel: async c => { st.channels.set(c.id, c); },
    removeUserChannelRaw: async id => { st.channels.delete(id); },
    progress: async () => all(st.progress),
    putProgressRaw: async p => { st.progress.set(p.id, p); },
    removeProgressRaw: async id => { st.progress.delete(id); },
  };
}

const enc = arr => Buffer.from(JSON.stringify(arr), 'utf8').toString('base64');
const dec = b64 => JSON.parse(Buffer.from(b64, 'base64').toString('utf8'));

function load(driveSrc, ckSrc, cloudRecords) {
  const store = new Map([['aw_cksync', '1']]);
  const localStorage = { getItem: k => store.get(k) ?? null, setItem: (k, v) => store.set(k, v), removeItem: k => store.delete(k) };
  let saved = null;
  let done;
  const finished = new Promise(r => { done = r; });
  const window = {
    AW_CLOUDKIT_API_TOKEN: 'test-token',
    addEventListener() {},
    dispatchEvent() { done(); },
    CloudKit: {
      configure() {},
      getDefaultContainer: () => ({
        setUpAuth: async () => ({ userRecordName: 'me' }),
        whenUserSignsIn: () => new Promise(() => {}),
        whenUserSignsOut: () => new Promise(() => {}),
        privateCloudDatabase: {
          fetchRecords: async () => ({ records: cloudRecords, hasErrors: false }),
          saveRecords: async recs => { saved = recs; return { hasErrors: false }; },
        },
      }),
    },
  };
  const el = () => ({ hidden: false, children: [], replaceChildren() {}, append() {}, set textContent(v) {}, set className(v) {} });
  const document = { createElement: el, addEventListener() {}, hidden: false, head: { appendChild() {} } };
  const args = ['window', 'document', 'localStorage', 'setInterval', 'CustomEvent'];
  const vals = [window, document, localStorage, () => 1, class { constructor(n) { this.type = n; } }];
  new Function(...args, driveSrc)(...vals);
  new Function(...args, 'TextDecoder', 'TextEncoder', 'atob', 'btoa', ckSrc)(
    ...vals, TextDecoder, TextEncoder, atob, btoa);
  return { window, finished, saved: () => saved };
}

const T0 = 1_760_000_000_000;   // ms
let fails = 0;
const check = (ok, msg) => { console.log((ok ? '  ok   ' : '  FAIL ') + msg); if (!ok) fails++; };
const progress = entries => ({ recordName: 'progress', fields: { payload: { value: entries } } });

async function sync(db, records) {
  const env = load(drive, cloud, records);
  env.window.AWDriveSync.init(db, null);
  env.window.AWCloudKitSync.init(db, { hidden: true, replaceChildren() {}, append() {} });
  await Promise.race([env.finished, new Promise(r => setTimeout(r, 500))]);
  return env.saved();
}

const old = T0 / 1000, now = old + 60;
{
  const db = fakeDB({ progress: [{ id: 'ep', position: 1, duration: 100, at: T0, everDone: true },
                                 { id: 'kept', position: 1, duration: 100, at: T0, everDone: true }] });
  const saved = await sync(db, [progress(enc([
    { archiveID: 'ep', positionSeconds: 0, durationSeconds: 100, lastWatchedAt: now, everCompleted: false,
      completedAt: old, seriesID: 'show', episodeTitle: 'Pilot' },
    { archiveID: 'kept', positionSeconds: 5, durationSeconds: 100, lastWatchedAt: now },
    { note: 'an entry with no id' },
  ]))]);
  const out = saved ? dec(saved.find(r => r.recordName === 'progress').fields.payload.value) : [];
  const ep = out.find(p => p.archiveID === 'ep');
  check(db.st.progress.get('ep')?.everDone === false, 'a newer Mark as Not Watched arrives');
  check(ep?.everCompleted === false && !('completedAt' in ep), 'and is written back, with no completion date');
  check(ep?.seriesID === 'show' && ep?.episodeTitle === 'Pilot', 'the series and episode title survive');
  check(db.st.progress.get('kept')?.everDone === true, 'a record without the flag takes nothing away');
  check(out.some(p => p.note === 'an entry with no id'), 'an unreadable entry is written back');
}
{
  const db = fakeDB({ progress: [{ id: 'a', position: 1, duration: 100, at: T0 }] });
  const saved = await sync(db, [progress(Buffer.from('{oops').toString('base64'))]);
  check(saved === null, 'an unreadable record stops the sync before anything is written');
}
process.exit(fails ? 1 : 0);
