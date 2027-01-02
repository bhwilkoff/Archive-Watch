/**
 * Archive Watch — web viewer.
 *
 * Data plane (docs/CATALOG-CONTRACT.md): catalog-index.json (GitHub Pages,
 * CORS) for browse/search; featured.json for shelves; the Archive metadata API
 * (CORS) resolves detail + the playable derivative at view time via js/api.js;
 * posters come from the index's designed-art URL or archive.org/services/img.
 * <video>/<img> elements don't need CORS, so playback + art are unrestricted.
 *
 * State is URL-driven (hash routes, shareable). Favorites + watch progress live
 * in IndexedDB on this browser — no account, no backend (Decision 028 §6).
 */
(() => {
  'use strict';

  // The site root. A PACKAGED TV app (webOS .ipk / Tizen .wgt) runs its
  // document from file://, where a relative data URL would resolve to a local
  // file that isn't in the package — every fetch would 404 and the app would
  // launch to an empty catalog. Fall back to the canonical origin so ONE build
  // serves the browser and both packages (Decision 047 §7.1).
  const CANONICAL_ROOT = 'https://archivewatch.org/';
  const PAGES_ROOT = /^https?:$/.test(location.protocol)
    ? new URL('.', location.href)
    : new URL(CANONICAL_ROOT);
  const INDEX_URL = new URL('catalog-index.json', PAGES_ROOT);
  const EPISODES_URL = new URL('episodes-index.json', PAGES_ROOT);
  const FEATURED_URL = new URL('featured.json', PAGES_ROOT);
  const PAGE_SIZE = 60;
  // Canonical Home shelf order, matching Apple TV (Featured.homeShelfPriority) — owner 2026-06-29.
  const HOME_SHELF_PRIORITY = [
    'popular-features', 'new-arrivals', 'wikidata-pd', 'hour-or-less', 'film-noir', 'scifi-horror',
    'silent-hall-of-fame', 'melies', 'video-cellar', 'comedy',
    'animation-all', 'vintage-cartoons', 'nasa', 'classic-tv-1960s',
    'classic-tv-1950s', 'classic-tv-1970s', 'ephemera', 'newsreels',
    'educational', 'picfixer', 'silent-era', 'popular-classic-tv',
    'all-time-features',
  ];

  /* ---------------------------------------------------------------- *
   * Tiny IndexedDB store: favorites + watch progress (offline-first)  *
   * ---------------------------------------------------------------- */
  const DB = (() => {
    let dbp = null;
    function open() {
      dbp ??= new Promise((res, rej) => {
        const req = indexedDB.open('archivewatch', 5);
        req.onupgradeneeded = () => {
          const db = req.result;
          if (!db.objectStoreNames.contains('favorites')) {
            db.createObjectStore('favorites', { keyPath: 'id' });
          }
          if (!db.objectStoreNames.contains('progress')) {
            db.createObjectStore('progress', { keyPath: 'id' });
          }
          if (!db.objectStoreNames.contains('playlists')) {
            db.createObjectStore('playlists', { keyPath: 'id' });
          }
          if (!db.objectStoreNames.contains('channels')) {
            db.createObjectStore('channels', { keyPath: 'id' });
          }
          // Deletion markers for Drive sync (v4): without them a favorite
          // removed here is resurrected by the next pull from a device that
          // still has it (the Apple #84 lesson, Decision 028).
          if (!db.objectStoreNames.contains('tombstones')) {
            db.createObjectStore('tombstones', { keyPath: 'key' });
          }
          // v5: the viewer's channel order, one row {key:'order', ids, at}.
          if (!db.objectStoreNames.contains('channelOrder')) {
            db.createObjectStore('channelOrder', { keyPath: 'key' });
          }
        };
        req.onsuccess = () => res(req.result);
        req.onerror = () => rej(req.error);
      });
      return dbp;
    }
    async function tx(store, mode, fn) {
      const db = await open();
      return new Promise((res, rej) => {
        const t = db.transaction(store, mode);
        const out = fn(t.objectStore(store));
        t.oncomplete = () => res(out?.result ?? out);
        t.onerror = () => rej(t.error);
      });
    }
    async function getAll(store) {
      const db = await open();
      return new Promise((res, rej) => {
        const r = db.transaction(store).objectStore(store).getAll();
        r.onsuccess = () => res(r.result || []);
        r.onerror = () => rej(r.error);
      });
    }
    return {
      favorites: () => getAll('favorites'),
      // Raw puts for the Drive sync merge (js/drivesync.js): write a record
      // exactly as merged, no semantics re-applied.
      putProgressRaw: rec => tx('progress', 'readwrite', s => s.put(rec)),
      saveFavorite: f => tx('favorites', 'readwrite', s => s.put(f)),
      isFavorite: async id => (await getAll('favorites')).some(f => f.id === id),
      toggleFavorite: async id => {
        const has = await DB.isFavorite(id);
        await tx('favorites', 'readwrite',
          s => has ? s.delete(id) : s.put({ id, addedAt: Date.now() }));
        if (has) await DB.putTombstone('fav', id); else await DB.clearTombstone('fav', id);
        return !has;
      },
      // Sync seams: raw writes for js/drivesync.js's merge.
      tombstones: () => getAll('tombstones'),
      putTombstone: (kind, id, at = Date.now()) =>
        tx('tombstones', 'readwrite', s => s.put({ key: kind + ':' + id, kind, id, at })),
      clearTombstone: (kind, id) =>
        tx('tombstones', 'readwrite', s => s.delete(kind + ':' + id)),
      removeFavoriteRaw: id => tx('favorites', 'readwrite', s => s.delete(id)),
      // Owner, 2026-09-29: "You should be able to remove items from history if
      // you want." "wp" is Apple's key for the same act, so it syncs everywhere;
      // watching the title again writes a newer `at` and it returns.
      removeFromHistory: async id => {
        await tx('progress', 'readwrite', s => s.delete(id));
        await DB.putTombstone('wp', id);
      },
      removeProgressRaw: id => tx('progress', 'readwrite', s => s.delete(id)),
      removePlaylistRaw: id => tx('playlists', 'readwrite', s => s.delete(id)),
      removeUserChannelRaw: id => tx('channels', 'readwrite', s => s.delete(id)),
      savePlaylistRaw: pl => tx('playlists', 'readwrite', s => s.put(pl)),
      progress: () => getAll('progress'),
      progressFor: async id => (await getAll('progress')).find(p => p.id === id) || null,
      // title rides along so Continue Watching can render episodes, whose
      // ids aren't rows in the catalog index.
      // History semantics (Decision 078 parity): first-watch date, session
      // count (>6h gap = new session), durable everDone — a rewatch resets
      // the position but never removes "you have watched this".
      saveProgress: async (id, position, duration, title) => {
        const prior = (await getAll('progress')).find(p => p.id === id);
        const now = Date.now();
        const plays = (prior?.plays || 1) + (prior && now - prior.at > 6 * 3600_000 ? 1 : 0);
        const everDone = !!(prior?.everDone
          || (duration > 0 && position / duration >= 0.95));
        // No flag until there is something to say: a `false` is read by the
        // sync as "marked not watched", which would undo another device's mark.
        return tx('progress', 'readwrite',
          s => s.put({ id, position, duration, title, at: now,
                       firstAt: prior?.firstAt || prior?.at || now,
                       plays, ...(everDone || prior?.everDone === false ? { everDone } : {}) }));
      },
      playlists: () => getAll('playlists'),
      userChannels: () => getAll('channels'),
      saveUserChannel: ch => tx('channels', 'readwrite', s => s.put(ch)),
      channelOrder: async () => (await getAll('channelOrder')).find(r => r.key === 'order') || null,
      saveChannelOrder: (ids, at = Date.now()) =>
        tx('channelOrder', 'readwrite', s => s.put({ key: 'order', ids: [...ids], at })),
      deleteUserChannel: async id => {
        await tx('channels', 'readwrite', s => s.delete(id));
        await DB.putTombstone('ch', id);
      },
      savePlaylist: pl =>
        tx('playlists', 'readwrite', s => s.put({ ...pl, modifiedAt: Date.now() })),
      deletePlaylist: async id => {
        await tx('playlists', 'readwrite', s => s.delete(id));
        await DB.putTombstone('pl', id);
      },
      renamePlaylist: async (plID, name) => {
        const pl = (await getAll('playlists')).find(p => p.id === plID);
        if (!pl || !name || pl.name === name) return;
        await DB.savePlaylist({ ...pl, name });
      },
      /** The films in their new order (a removal is an order without it). */
      setPlaylistItems: async (plID, archiveIDs) => {
        const pl = (await getAll('playlists')).find(p => p.id === plID);
        if (!pl) return;
        await DB.savePlaylist({ ...pl, archiveIDs });
      },
      /** The lists, in the order the viewer arranged them ("My Order"). */
      arrangePlaylists: async ordered => {
        for (const pl of SortRules.arrange(ordered)) await DB.savePlaylistRaw(pl);
      },
      togglePlaylistItem: async (plID, archiveID) => {
        const pl = (await getAll('playlists')).find(p => p.id === plID);
        if (!pl) return false;
        const i = pl.archiveIDs.indexOf(archiveID);
        if (i >= 0) pl.archiveIDs.splice(i, 1); else pl.archiveIDs.push(archiveID);
        await DB.savePlaylist(pl);
        return i < 0;
      },
    };
  })();

  /* ---------------------------------------------------------------- *
   * Catalog data                                                      *
   * ---------------------------------------------------------------- */
  const Data = {
    rows: [],            // [id, title, year, type, poster, pro, search?] popularity-sorted
    byID: new Map(),
    shelves: {},         // shelfID → [archiveIDs] (editorial item_shelves analog)
    facets: { keywords: [], studios: [] },  // Decision 046 — Browse filter chips
    featured: null,
    episodes: [],        // episode-items (Decision 045) — see episodes-index.json
    episodeMeta: new Map(),  // archiveID → {slug, series, season, episode, url}

    loadedAt: 0,

    // Resolves once episodes-index.json has been read (or failed). Home never
    // waits for it; a surface that resolves an episode id awaits it.
    episodesReady: Promise.resolve(),

    async load() {
      const [idxR, featR] = await Promise.all([fetch(INDEX_URL), fetch(FEATURED_URL)]);
      if (!idxR.ok) throw new Error(`catalog index ${idxR.status}`);
      const idx = await idxR.json();
      this.byID.clear();          // a reload re-populates; never accumulate
      this.rows = idx.items || [];
      this.shelves = idx.shelves || {};
      this.directorRank = idx.directorRank || [];
      // Films a title search finds and nothing else does (Decision 210): their rows
      // are typed as episodes to keep them off every grid; this has the real type.
      this.searchOnly = idx.searchOnly || {};
      this.collections = idx.collections || {};
      this.collectionIds = idx.collectionIds || [];
      // Tonight (WEB-DESIGN §4.1b): {date: archiveID}, chosen by rule in the
      // pipeline (build_catalog_index.tonight_schedule).
      this.tonight = idx.tonight || {};
      // Decision 046 — keyword/studio facet names (schema 6; absent on older idx).
      this.facets = idx.facets || { keywords: [], studios: [] };
      this.rows.forEach(r => this.byID.set(r[0], r));
      if (featR.ok) this.featured = await featR.json();
      this.loadedAt = Date.now();
      // ~3 MB the first paint does not need: read after the index, in the
      // background.
      this.episodesReady = this.loadEpisodes();
    },

    // Episodes are first-class items (Decision 045): resolve by archiveID like
    // any film (favorites / playlists / share / Detail), but stay OUT of
    // Data.rows so Home/Browse film grids never include them.
    async loadEpisodes() {
      try {
        const epR = await fetch(EPISODES_URL);
        if (!epR.ok) return;
        const eps = (await epR.json()).episodes || [];
        this.episodes = eps;
        for (const [aid, slug, series, season, episode, title, still, year, url] of eps) {
          // Catalog-index row shape [id, title, year, type, poster, pro].
          this.byID.set(aid, [aid, title, year, 'tv-episode', still, 1]);
          this.episodeMeta.set(aid, { slug, series, season, episode, url: url || null });
        }
      } catch { /* episodes are an enrichment; films still resolve */ }
    },

    /**
     * Re-fetch the catalog when a long-open tab comes back to the foreground.
     * load() ran once from boot(), so a PWA left open for days kept serving the
     * rows parsed at first boot — the web twin of the native cold-resume bug.
     * The SW is network-first for data URLs, so this really does get fresh
     * bytes. Returns true when the caller should re-render.
     */
    async reloadIfStale(ttlMs = 6 * 60 * 60 * 1000) {
      if (!this.loadedAt || Date.now() - this.loadedAt < ttlMs) return false;
      try {
        await this.load();
        return true;
      } catch {
        return false;      // keep the last-good copy; try again next resume
      }
    },

    /** "S1 · E2" / "Ep. 2" byline for an episode archiveID, else null. */
    episodeNumberLabel(aid) {
      const m = this.episodeMeta.get(aid);
      if (!m) return null;
      if (m.season != null && m.episode != null) return `S${m.season} · E${m.episode}`;
      if (m.episode != null) return `Ep. ${m.episode}`;
      return null;
    },

    poster(row) {
      return (row && row[4]) || API.thumbnailURL(row ? row[0] : '');
    },

    /** Professional artwork (the apps' hasProfessionalArtwork): designed
        poster, NOT a generated frame cover. Schema-3 rows (no pro column)
        degrade to designed-art. Home admits only these. */
    isPro(row) {
      return row[5] === 1 || (row[5] === undefined && !!row[4]);
    },

    /** Byte-verified playable (index col 8 — check_liveness). Only the HERO used
        to check this, so a title whose archive.org copy had been removed could
        still headline a Home SHELF and spin forever when opened. Rows from an
        older index have no column 8; those pass, so the shelf degrades rather
        than emptying while probe coverage climbs. */
    plays(row) {
      return row[8] === undefined || row[8] === 1;
    },

    /** A film-surface row: never TV (series cards OR standalone tv-specials).
        TV has its own browse chips; it must never appear in film grids/shelves
        (owner directive 2026-06-18). */
    isFilm(row) {
      return !TV_TYPES.has(row[3]);
    },

    /** A featured shelf's row on Home. A Classic TV shelf is series cards
        by construction (shelfRows), and a series card is a spine, not a file:
        the film test and the byte-verified test (col 8 is 0 on every series)
        would each empty it. */
    homeShelfAdmits(shelf, row) {
      if (!this.isPro(row)) return false;
      return shelf.category === 'tv-series' ? row[3] === 'tv-series'
        : this.isFilm(row) && this.plays(row);
    },

    /** Recommendable (index col 18, Decision 149). Propaganda stays findable by
        Search and Browse, but no surface may CHOOSE it for the viewer. Older
        rows have no column 18 and pass. */
    rec(row) {
      return row[18] !== 1;
    },
    // The Documentary CATEGORY resolves by the genre flag (index col 9), not by
    // contentType — only ~8 items are typed documentary vs 1,109 carrying the
    // genre, so a contentType match would show almost nothing. Every other
    // category is still a plain contentType match. Matches the apps.
    matchesCategory(row, type) {
      // "All" is films: never television, and never a commercial, which is
      // reached by its own chip (the apps' notCommercial rule).
      if (!type) return !TV_TYPES.has(row[3]) && row[3] !== 'commercial';
      if (type === 'documentary') return row[9] === 1 && row[3] !== "animation";
      return row[3] === type;
    },

    /** Resolve a featured.json shelf through the index's editorial shelves
        map — the same curated item_shelves assignments the apps query, so
        Home inherits the rights audit + adult filter and every shelf has its
        own identity (live scrape did neither; see WEB-DESIGN §2.3). Shuffled
        fresh per visit, designed artwork leading. */
    shelfRows(shelf, limit = 16) {
      // TV shelves surface SERIES cards (professional TVDB/TVmaze posters,
      // tap → episodes), not individual tv-specials whose art is frame
      // grabs — the item-level pro coverage measured 1–10 per shelf
      // (owner direction 2026-06-10: pull the show poster).
      if (shelf.category === 'tv-series') {
        const m = shelf.id.match(/(\d{4})s?$/);
        const decade = m ? Number(m[1]) : null;
        const cards = this.rows.filter(r => r[3] === 'tv-series' && this.isPro(r)
          && (!decade || (r[2] && r[2] >= decade && r[2] < decade + 10)));
        return shuffle(cards).slice(0, limit);
      }
      let rows;
      if (shelf.type === 'curated' && Array.isArray(shelf.items)) {
        rows = shelf.items.map(i => this.byID.get(i.archiveID)).filter(Boolean);
      } else {
        rows = (this.shelves[shelf.id] || []).map(id => this.byID.get(id)).filter(Boolean);
      }
      const pro = shuffle(rows.filter(r => this.isPro(r)));
      const rest = shuffle(rows.filter(r => !this.isPro(r)));
      return pro.concat(rest).slice(0, limit);
    },
  };

  /* ---------------------------------------------------------------- *
   * Versions — every playable copy of a title, so the VIEWER chooses    *
   * (the apps' ArchiveVersions, ported). The title's own archive.org    *
   * item plus any upload the catalog merged into it (Decision 040):     *
   * owner, 2026-09-22, on Keaton's two Scarecrows — "folded together as *
   * different versions that can be pulled in the versions picker". The  *
   * choice is per title and per browser: the right copy depends on this *
   * screen and this network.                                            *
   * ---------------------------------------------------------------- */
  // --- copy plan ---
  /** Which copy answers one that will not play (Decision 194; Swift's and Kotlin's
   *  CopyPlan on the same cases, tools/test_web_copy_plan.mjs). A reel, a part or
   *  another episode is never offered: it would look as if it had worked. */
  const CopyPlan = {
    most: 4,
    key: v => `${v.item}/${v.name}`,
    /** "5534.12" or "1:32:14", in seconds; null when archive.org gives neither. */
    seconds(length) {
      const s = String(length == null ? '' : length).trim();
      if (/^\d+(\.\d+)?$/.test(s)) return Number(s);
      if (/^\d+(:\d{1,2}){1,2}$/.test(s)) return s.split(':').reduce((a, b) => a * 60 + Number(b), 0);
      return null;
    },
    /** The untried copies that are THIS film, best bet first: a lighter copy of the
     *  same file, then another upload, then the rest. On the title's own item only
     *  the same original's files; another upload must run as long (3%, 20 s at least). */
    order(all, failed, runtime, tried) {
      const key = CopyPlan.key;
      const root = v => v.original || v.name;
      const bad = all.find(v => key(v) === failed);
      const length = (bad && bad.seconds) || runtime;
      const ours = all.filter(v => {
        if (tried.has(key(v))) return false;
        if (bad && v.item === bad.item) return root(v) === root(bad);
        if (!(v.other || (bad && bad.other)) || !v.seconds || !(length > 0)) return false;
        return Math.abs(v.seconds - length) <= Math.max(20, length * 0.03);
      });
      const same = v => !!bad && v.item === bad.item;
      const size = bad ? bad.size : Infinity;
      const roomy = bad ? bad.size * 1.25 : 1.5e9;
      const better = (a, b) => {
        const fa = a.size <= roomy, fb = b.size <= roomy;
        if (fa !== fb) return fa ? -1 : 1;
        if (a.derivative !== b.derivative) return a.derivative ? -1 : 1;
        return fa ? b.size - a.size : a.size - b.size;
      };
      const lighter = ours.filter(v => same(v) && v.size < size / 2).sort((a, b) => b.size - a.size);
      const first = [lighter[0], ours.filter(v => !same(v)).sort(better)[0]].filter(Boolean);
      return first.concat(ours.filter(v => !first.includes(v)).sort(better));
    },
  };
  // --- end copy plan ---

  /** archive.org metadata, read once per item per visit: Detail's scenes,
   *  its copies and the player's no-picture fallback all read the same item.
   *  A failed read is forgotten, so the next asks again. Kept small — one
   *  item's file list can run to megabytes. */
  const Meta = {
    cache: new Map(),
    MAX: 12,
    get(id, opts) {
      let p = this.cache.get(id);
      if (p) { this.cache.delete(id); this.cache.set(id, p); return p; }
      p = API.fetchMetadata(id, opts);
      this.cache.set(id, p);
      p.catch(() => { if (this.cache.get(id) === p) this.cache.delete(id); });
      while (this.cache.size > this.MAX) this.cache.delete(this.cache.keys().next().value);
      return p;
    },
  };

  const Versions = {
    KEY: 'aw.versionChoice',
    // What every engine this site supports can play. .mov/.avi are left out:
    // Firefox plays neither, and a row that fails on one browser is worse
    // than no row.
    PLAYABLE: ['.mp4', '.m4v', '.webm'],
    cache: new Map(),
    url(item, name) {
      return `https://archive.org/download/${encodeURIComponent(item)}/` +
        name.split('/').map(encodeURIComponent).join('/');
    },
    /** The playable files of one item, or null when archive.org did not answer. */
    async files(item, other) {
      try {
        const meta = await Meta.get(item, { timeoutMs: 12000 });
        return (meta.files || [])
          .filter(f => this.PLAYABLE.some(x => String(f.name).toLowerCase().endsWith(x)))
          .filter(f => Number(f.size) > 5000000)            // stubs, samples, thumbnails
          .map(f => ({
            item, name: f.name, other, original: f.original || null,
            size: Number(f.size), height: Number(f.height) || 0,
            format: (f.format || '').replace(/h\.264/i, 'H.264'),
            derivative: f.source === 'derivative',
            seconds: CopyPlan.seconds(f.length),
          }));
      } catch { return null; }
    },
    /** {item, name} of an archive.org download URL, or null. */
    parse(url) {
      const m = /^https:\/\/archive\.org\/download\/([^/]+)\/(.+)$/.exec(url || '');
      return m ? { item: decodeURIComponent(m[1]), name: m[2].split('/').map(decodeURIComponent).join('/') }
        : null;
    },
    async list(id) {
      if (!this.cache.has(id)) {
        this.cache.set(id, (async () => {
          // A bundle episode (Decision 166) shares its item with every other
          // episode: its copies are its own file and that file's derivatives.
          if (id.includes('@')) {
            const own = this.parse(Data.episodeMeta.get(id)?.url);
            if (!own) return [];
            const files = await this.files(own.item, false);
            if (!files) { this.cache.delete(id); return Object.assign([], { unreached: true }); }
            return files
              .filter(v => v.name === own.name || v.original === own.name)
              .sort((a, b) => (b.height - a.height) || (b.size - a.size));
          }
          const merged = await this.merged(id);
          const got = await Promise.all([this.files(id, false),
            ...merged.map(m => this.files(m, true))]);
          // A read that failed is not "no copies": ask again next time.
          if (got.some(g => g === null)) this.cache.delete(id);
          const all = got.filter(Boolean).flat();
          // Resolution first, size to break ties: bytes measure the encoder.
          all.sort((a, b) => (b.height - a.height) || (b.size - a.size));
          // Nobody answered, which is not the same as there being no versions.
          return Object.assign(all, { unreached: got.every(g => g === null) });
        })());
      }
      return this.cache.get(id);
    },
    /** The uploads the catalog merged into this title (aliases.json). */
    async merged(id) {
      const map = await Aliases.all();
      return Object.keys(map).filter(k => map[k] === id && k !== id);
    },
    label(v) {
      const mb = v.size >= 1e9 ? `${(v.size / 1e9).toFixed(1)} GB` : `${Math.round(v.size / 1e6)} MB`;
      const parts = [v.height ? `${v.height}p` : '', v.format, mb, v.other ? 'another upload' : '']
        .filter(Boolean);
      return `${parts.join(' · ')} — ${v.derivative ? 'Archive derivative' : 'uploader original'}`;
    },
    /** A copy that played after another would not, kept two weeks (Decision 194). */
    WORKED: 'aw.copyWorked',
    worked(id) {
      try {
        const w = JSON.parse(localStorage.getItem(this.WORKED) || '{}')[id];
        return w && Date.now() - w.at < 14 * 86400000 ? w : null;
      } catch { return null; }
    },
    remember(id, url) {
      const v = this.parse(url);
      if (!v) return;
      try {
        const m = JSON.parse(localStorage.getItem(this.WORKED) || '{}');
        m[id] = { item: v.item, name: v.name, at: Date.now() };
        localStorage.setItem(this.WORKED, JSON.stringify(m));
      } catch { /* private mode */ }
    },
    read() { try { return JSON.parse(localStorage.getItem(this.KEY) || '{}'); } catch { return {}; } },
    chosen(id) { return this.read()[id] || null; },
    choose(id, v) {
      const m = this.read();
      if (v) m[id] = { item: v.item, name: v.name }; else delete m[id];
      try { localStorage.setItem(this.KEY, JSON.stringify(m)); } catch { /* private mode */ }
    },
    /** The copy to play: the viewer's choice, else the pipeline's pick. */
    preferred(id, fallback) {
      const c = this.chosen(id) || this.worked(id);
      return c ? this.url(c.item, c.name) : fallback;
    },
  };

  /* ---------------------------------------------------------------- *
   * Detail shards — the catalog's own per-item display fields           *
   * (downloadURL, synopsis, director, cast, genres, runtime, backdrop), *
   * sharded by FNV-1a low byte (keep in sync with build_web_details.py).*
   * ---------------------------------------------------------------- */
  // Ids the build's dedup dropped forward to the card that replaced them
  // (Decision 085). Fetched LAZILY — only when a saved id actually misses —
  // because the map is ~300 KB against a 6.2 MB index and a miss is rare. A
  // 404 means an older publish that predates the file, not an error.
  const Aliases = {
    map: null,
    async all() {
      if (!this.map) {
        const p = this.map = fetch(new URL('aliases.json', PAGES_ROOT),
          { signal: AbortSignal.timeout(10000) })
          .then(r => {
            if (r.status === 404) return {};
            if (!r.ok) throw new Error(String(r.status));
            return r.json();
          })
          .catch(() => { if (this.map === p) this.map = null; return {}; });
      }
      return this.map;
    },
    /** Survivor row for each id the index does NOT hold. Map(oldID -> row). */
    async rows(ids) {
      const out = new Map();
      const missing = ids.filter(id => !Data.byID.get(id));
      if (!missing.length) return out;          // the common case costs nothing
      const map = await this.all();
      for (const id of missing) {
        const row = map[id] && Data.byID.get(map[id]);
        if (row) out.set(id, row);
      }
      return out;
    },
    /** The id a dropped id forwards to, or null. */
    async survivor(id) {
      const map = await this.all();
      const n = map[id];
      return (n && Data.byID.get(n)) ? n : null;
    },
  };

  const Details = {
    cache: new Map(),
    shardOf(id) {
      let h = 0x811c9dc5;
      for (const b of new TextEncoder().encode(id)) {
        h ^= b;
        h = Math.imul(h, 0x01000193) >>> 0;
      }
      return (h & 0xff).toString(16).padStart(2, '0');
    },
    async get(id) {
      const shard = this.shardOf(id);
      if (!this.cache.has(shard)) {
        const p = fetch(new URL(`details/${shard}.json`, PAGES_ROOT),
          { signal: AbortSignal.timeout(10000) })
          .then(r => {
            if (!r.ok) throw new Error(String(r.status));
            return r.json();
          })
          // A shard that did not arrive is not an empty shard: forget it so
          // the next visit asks again instead of showing nothing for 1/256th
          // of the catalog until a reload.
          .catch(() => { if (this.cache.get(shard) === p) this.cache.delete(shard); return {}; });
        this.cache.set(shard, p);
      }
      const data = await this.cache.get(shard);
      // A bundle episode has no shard record; its own file is in the index.
      const epURL = Data.episodeMeta.get(id)?.url || null;
      const rec = data[id] || (epURL ? [] : null);
      if (!rec) return null;
      const x = rec[9] || null;     // rich-metadata extras (Decision 046)
      return {
        downloadURL: rec[0] || epURL,
        synopsis: rec[1] || null,
        director: rec[2] || null,
        directorProfilePath: x?.dp || null,
        cast: (rec[3] || []).map(c => Array.isArray(c)
          ? { name: c[0], profilePath: c[1] || null, tmdbPersonID: c[2] || null }
          : { name: c, profilePath: null, tmdbPersonID: null }),
        genres: rec[4] || null,
        runtimeSeconds: rec[5] || null,
        backdropURL: rec[6] || null,
        captions: rec[7] || null,   // [[lang, label, vttURL], …]
        community: rec[8] || null,  // {r:avgRating, v:views, f:favorites, rv:[[stars,title,body,reviewer,date],…]}
        // Decision 046 extras — present keys only (object omitted when empty).
        writer: x?.w || null,
        studios: x?.st || null,
        franchise: x?.fr || null,
        tagline: x?.tg || null,
        awards: x?.aw || null,
        composer: x?.co || null,
        cinematographer: x?.ci || null,
        releaseDate: x?.rd || null,
        originalTitle: x?.ot || null,
        canonicalTitle: x?.ct || null,
        synopsisSource: x?.ss || null,
        related: rec[10] || null,   // Decision 139: pipeline-ranked archiveIDs
      };
    },
  };

  /**
   * "Also known as", or '' when there is nothing useful to say.
   *
   * Mirrors `Catalog.Item.alsoKnownAs` on the Apple platforms — case, leading
   * article, parentheticals and punctuation all differ between an Archive
   * upload and a database record without naming a different film, and either
   * title containing the other means the page already says it.
   */
  // Ligatures folded identically on every platform: NFD handles combining
  // accents but does NOT split these (U+0153 has no decomposition mapping).
  const AKA_LIGATURES = { 'œ': 'oe', 'Œ': 'oe', 'æ': 'ae', 'Æ': 'ae', 'ß': 'ss',
                          'ø': 'o', 'Ø': 'o', 'ł': 'l', 'Ł': 'l', 'đ': 'd', 'Đ': 'd' };

  function titleKey(s) {
    return String(s || '')
      .replace(/[œŒæÆßøØłŁđĐ]/g, (c) => AKA_LIGATURES[c])
      // Accent folding suppresses 170 items whose "alternate" title is their
      // OWN name differently accented (Thais/Thaïs, Tannhauser/Tannhäuser).
      .normalize('NFD')
      .replace(/[\u0300-\u036f]/g, '')
      .toLowerCase()
      .replace(/\(.*?\)/g, ' ')
      .replace(/^(the|a|an)\s+/, '')
      .replace(/[^a-z0-9]+/g, '');
  }

  function alsoKnownAs(title, canonical) {
    const canon = String(canonical || '').trim();
    if (!canon) return '';
    const a = titleKey(canon), b = titleKey(title);
    if (!a || !b || a === b || a.includes(b) || b.includes(a)) return '';
    return canon;
  }

  /** Where are we? (iPadOS reports as Macintosh — the touch check catches it.) */
  const Platform = {
    iOS: /iPhone|iPad|iPod/.test(navigator.userAgent)
      || (/Macintosh/.test(navigator.userAgent) && navigator.maxTouchPoints > 1),
    android: /Android/.test(navigator.userAgent),
  };

  /** Era labels shared with the apps' decade tiles (same vocabulary). */
  function eraLabel(year) {
    if (!year) return '';
    if (year < 1910) return 'Earliest cinema';
    if (year <= 1927) return 'Silent era';
    if (year <= 1939) return 'Pre-code';
    if (year <= 1949) return 'Wartime';
    if (year <= 1959) return 'Atomic age';
    if (year <= 1969) return 'New wave';
    if (year <= 1979) return 'Analog';
    if (year <= 1989) return 'Home video';
    return 'Modern';
  }

  /** Per-visit shuffle (WEB-DESIGN §4.1): every page load deals a fresh hand
      from the pre-screened pools, so Home is never the same twice (owner
      direction 2026-06-10 — deliberately fresher than the apps' daily
      rotation). */
  function shuffle(arr) {
    const a = [...arr];
    for (let i = a.length - 1; i > 0; i--) {
      const j = Math.floor(Math.random() * (i + 1));
      [a[i], a[j]] = [a[j], a[i]];
    }
    return a;
  }

  /* ---------------------------------------------------------------- *
   * Rendering helpers                                                 *
   * ---------------------------------------------------------------- */
  const $ = id => document.getElementById(id);

  function card(row) {
    const [id, title, year, type] = row;
    const a = document.createElement('a');
    a.className = 'card';
    // TV series cards carry "series:<slug>" ids — they're spines on Pages,
    // not archive.org items, so they get the series surface (the same slug
    // rule as the apps; CATALOG-CONTRACT series section).
    a.href = type === 'tv-series'
      ? `#/series/${encodeURIComponent(id.replace(/^series:/, ''))}`
      : `#/item/${encodeURIComponent(id)}`;
    let art;
    // Designed poster ONLY — never the archive.org services/img thumbnail
    // (owner 2026-06-29). An art-less row gets the typographic placeholder, not
    // a frame grab.
    //
    // DECIDED UP FRONT, and that is the whole point. This used to hand an empty
    // chain to wireArt and rely on its onFail to swap the placeholder in — but
    // wireArt calls onFail SYNCHRONOUSLY for an empty chain, at which moment the
    // <img> has not been appended to the card yet, so `img.replaceWith(...)` was
    // a no-op on a parentless node. The art-less row then drew as an empty black
    // box. It went unseen because the OTHER failure path (art that 404s) fires
    // asynchronously, by which time the img is in the DOM and the swap works.
    // Measured on the live index: 11,090 of 24,377 rows — 45.5% of the
    // catalogue, Nosferatu and Betty Boop among them — had no chain to fetch.
    const artChain = (Data.isPro(row) ? [row[4]] : []).filter(Boolean);
    if (!artChain.length) {
      art = placeholderArt(row);
    } else {
      const img = document.createElement('img');
      img.loading = 'lazy';
      img.decoding = 'async';
      img.alt = '';
      wireArt(img, artChain, null, () => img.replaceWith(placeholderArt(row)), CARD_ART_PX);
      art = img;
    }
    const t = document.createElement('span'); t.className = 't'; t.textContent = title;
    const y = document.createElement('span'); y.className = 'y';
    y.textContent = year ? String(year) : '';
    a.append(art, t, y);
    return a;
  }

  function fillGrid(el, rows) {
    el.replaceChildren(...rows.map(card));
  }

  /** "42 min left" / "1 h 5 min left" — the apps' wording. */
  function leftLabel(p) {
    const m = Math.max(1, Math.round((p.duration - p.position) / 60));
    return m >= 60 ? `${Math.floor(m / 60)} h ${m % 60} min left` : `${m} min left`;
  }

  function markProgress(a, p) {
    if (!a || !p || !(p.duration > 0)) return;
    const bar = document.createElement('span');
    bar.className = 'card-progress';
    const fill = document.createElement('i');
    fill.style.setProperty('--p', `${Math.min(100, (p.position / p.duration) * 100).toFixed(1)}%`);
    bar.append(fill);
    a.firstChild ? a.firstChild.after(bar) : a.append(bar);   // under the poster
    const y = a.querySelector('.y');
    if (y) y.textContent = leftLabel(p);
  }

  // An uploader's HTML is parsed into an INERT document: markup set as
  // innerHTML on an element of this page runs its handlers even detached
  // (<img src=x onerror=...>), and these strings are anyone's.
  function stripHTML(s) {
    const doc = new DOMParser().parseFromString(String(s || ''), 'text/html');
    return (doc.body.textContent || '').trim();
  }

  /** archive.org throttles image bursts (transient 503s on /services/img and
      /download), so a one-shot onerror fallback left tiles broken until a
      manual refresh. Walk the fallback chain, then retry the whole chain up
      to twice with jittered backoff — removing src first so the browser
      actually re-requests instead of ignoring a same-value assignment. */
  /** TMDb serves one image at many widths; the index bakes in a large one so
   *  the DETAIL hero looks right, and every tile then paid for it. Measured on
   *  Home: 197 tiles fetched w500/w780 renditions to draw them at 148 CSS px --
   *  3.4x to 5.3x the pixels needed, on a site whose promise is "free, no
   *  account" to people arriving from a phone link.
   *
   *  Only the rendition changes; the path and the fallback chain are untouched,
   *  so a non-TMDb URL (commons, archive, our generated covers) passes through
   *  unmodified. Sizes are TMDb's own steps -- never invent one, an unknown
   *  width 404s. */
  const TMDB_STEPS = [92, 154, 185, 342, 500, 780, 1280];
  function tmdbAtWidth(url, cssPx) {
    if (typeof url !== 'string' || !url.includes('image.tmdb.org/t/p/')) return url;
    const want = Math.ceil(cssPx * (window.devicePixelRatio || 1));
    const step = TMDB_STEPS.find(w => w >= want) || 'original';
    return url.replace(/\/t\/p\/(w\d+|original)\//, `/t/p/${step === 'original' ? 'original' : 'w' + step}/`);
  }

  // A card's poster is wired before it is in the page, so it has no box to
  // measure; the widest tile it is drawn at (tv.css) stands in.
  const CARD_ART_PX = 200;

  function wireArt(img, urls, onLoad, onFail, cssWidth = 0) {
    // Ask for the rendition this element will actually draw at. Falls back to
    // the original url untouched when the box has not been laid out yet.
    const box = cssWidth || Math.round(img.getBoundingClientRect().width);
    if (box > 0) urls = urls.map(u => tmdbAtWidth(u, box));
    const chain = [...new Set(urls.filter(Boolean))];
    if (!chain.length) { if (onFail) onFail(); return; }
    // Persistent imgs (detail/series posters) get re-wired on navigation; the
    // token keeps a pending retry from clobbering the next title's art.
    const token = img.dataset.artToken = String(Number(img.dataset.artToken || 0) + 1);
    let step = 0, round = 0;
    const set = () => { img.removeAttribute('src'); img.src = chain[step]; };
    img.onerror = () => {
      if (step < chain.length - 1) { step++; set(); return; }
      if (round >= 2) { img.onerror = null; if (onFail) onFail(); return; }
      round++; step = 0;
      setTimeout(() => {
        if (img.isConnected && img.dataset.artToken === token) set();
      }, 1800 * round + Math.random() * 700);
    };
    if (onLoad) img.onload = () => onLoad(img.currentSrc || img.src);
    set();
  }

  /** What the browser's OWN <video controls> bar already shows, so our chrome
   *  never draws a second copy of it. Pure and parameterised so the contract
   *  can be tested for engines this machine cannot run -- Safari being the one
   *  the report came from. Returns:
   *    speed  — the bar (or its overflow/settings menu) offers playback speed
   *    pip    — the bar shows a picture-in-picture button
   *    canPiP — we could drive PiP ourselves via the standard API
   */
  function nativeControlSet(video, doc) {
    const webkit = typeof video.webkitSetPresentationMode === 'function';
    const canPiP = !!doc.pictureInPictureEnabled;
    return { speed: webkit || (!webkit && canPiP), pip: webkit, canPiP };
  }

  /** The cast sidecar (tools/build_people_index.py). Fetched once, on the
   *  first person search, and never on the cold-load path. A failure is
   *  silent by design: search still works on titles, keywords and director. */
  const People = {
    map: null,
    failed: false,
    async load() {
      if (this.map || this.failed) return this.map;
      try {
        const r = await fetch(new URL('people.json', PAGES_ROOT));
        if (!r.ok) throw new Error(String(r.status));
        const raw = await r.json();
        // Fold once, on load, so a keystroke never folds 27,000 names.
        this.map = Object.entries(raw).map(([name, ids]) => [foldText(name), ids]);
      } catch {
        this.failed = true;                 // one attempt; do not retry per keystroke
      }
      return this.map;
    },
    /** archiveIDs of every person whose name matches all the search terms. */
    async filmIDs(terms) {
      const out = new Set();
      if (!terms.length) return out;
      const map = await this.load();
      if (!map) return out;
      for (const [name, ids] of map) {
        if (terms.every(t => name.includes(t))) for (const id of ids) out.add(id);
      }
      return out;
    },
  };

  // --- arriving ---
  /** The films that enter the public domain next January 1 (WEB-DESIGN §3.2b): their
   *  pages are /<year>/<slug>/, and nothing here plays. The list is arriving.json,
   *  written at deploy without the films the catalog already has. */
  const Arriving = {
    list: undefined,
    async load() {
      if (this.list !== undefined) return this.list;
      try {
        const r = await fetch(new URL('arriving.json', PAGES_ROOT));
        this.list = r.ok ? await r.json() : null;
      } catch { this.list = null; }
      return this.list;
    },
    open(list, now) {
      const [y, m, d] = list.opens.split('-').map(Number);
      return (now || new Date()) >= Date.UTC(y, m - 1, d, 8);   // arriving.js isOpen
    },
    /** A search's films, those it names first; `named` puts them above the grid. */
    find(list, terms, now) {
      const none = { heading: '', films: [], named: false };
      if (!list || !terms.length) return none;
      // The list's words carry no punctuation: "Dr." is found as "dr".
      const words = terms.join(' ').replace(/['’]/g, '').split(/[^\p{L}\p{N}]+/u).filter(Boolean);
      const films = words.length ? list.films.filter(f => words.every(w => f[3].includes(w))) : [];
      const names = f => foldText(f[1]).replace(/^(the|a|an) /, '').startsWith(words.join(' ').replace(/^(the|a|an) /, ''));
      films.sort((a, b) => names(b) - names(a));
      return {
        heading: Arriving.open(list, now) ? 'Public Domain, Not Playing Here Yet' : 'Arriving January 1',
        films, named: films.length > 0 && names(films[0]),
      };
    },
    card(list, [slug, title, poster]) {
      const a = card([slug, title, list.class, 'feature-film', poster, poster ? 1 : 0]);
      a.href = `/${list.class}/${slug}/`;
      return a;
    },
    /** "See what arrives January 1", only until it has. */
    link(list) {
      const a = document.createElement('a');
      a.href = `/${list.class}/`;
      a.textContent = 'Arriving January 1';
      return a;
    },
  };
  // --- end arriving ---

  /** Lowercase and strip diacritics, so a viewer typing "melies" finds
   *  "Méliès". Used on BOTH sides of every search comparison — folding one
   *  side only is the same as not folding at all. */
  function foldText(s) {
    return (s || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase();
  }

  /** Search order, the Apple ranking (CatalogDB.search, tvOS-DESIGN 3.3b):
   *  exact title, then a title starting with the query (or "the " + it), then
   *  a title or director containing it, then professional art (`pro`); the
   *  index's own order (popularity) breaks ties, since the sort is stable. */
  function searchRank(r, fq) {
    const t = foldText(r[1]);
    const d = foldText(r[12]);
    // A show stands before the loose clips named after it (CatalogDB.search): a word
    // of its title starts with the query, and it is television, not a serial.
    const show = r[3] === 'tv-series' && (r[2] || 0) >= 1946 && fq.length >= 4 && (' ' + t).includes(' ' + fq);
    const tier = t === fq ? 0 : show ? 1
      : (t.startsWith(fq) || t.startsWith('the ' + fq)) ? 2
      : (t.includes(fq) || d.includes(fq)) ? 3 : 4;
    return tier * 2 + (r[5] ? 0 : 1);
  }

  /** "IMDb 7.8", or "TVmaze 8.9" for a series IMDb does not rate: a rating
   *  named by the crowd that gave it (Decision 171). archive.org's reviewers
   *  have their own stats row. */
  function ratingLine(imdb, tvmaze) {
    if (imdb > 0) return `IMDb ${imdb.toFixed(1)}`;
    if (tvmaze > 0) return `TVmaze ${tvmaze.toFixed(1)}`;
    return null;
  }

  /** Up to two real genres for the Detail meta line. */
  function metaGenres(genres) {
    if (!genres) return [];
    const list = Array.isArray(genres) ? genres : String(genres).split(/\s*,\s*/);
    return list.filter(g => g && /^[A-Z]/.test(g)).slice(0, 2);
  }

  /** The word each content type is called on screen. Kept beside the accents
   *  so a new type cannot gain a colour without gaining a name. */
  const TYPE_LABELS = {
    'feature-film': 'Feature film', 'tv-series': 'Classic TV',
    'silent-film': 'Silent film', 'animation': 'Animation',
    'newsreel': 'Newsreel', 'documentary': 'Documentary',
    'ephemeral': 'Ephemeral film', 'short-film': 'Short film',
    'commercial': 'Commercial', 'tv-special': 'Television',
    'tv-episode': 'Episode', 'home-movie': 'Home movie',
  };

  /** A sentence and a way to ask again (NAMES.md: Try Again). What went wrong
   *  is for the console, not the page. */
  function showFailure(el, sentence, retry) {
    const b = document.createElement('button');
    b.type = 'button';
    b.className = 'btn-ghost';
    b.textContent = 'Try Again';
    b.onclick = retry;
    el.replaceChildren(document.createTextNode(`${sentence} `), b);
    el.hidden = false;
  }

  const titleCount = n => `${n.toLocaleString()} ${n === 1 ? 'title' : 'titles'}`;

  /** Decision 013 semantic accents — content meaning only, never chrome. */
  const TYPE_ACCENTS = {
    'feature-film': '#FF5C35', 'tv-series': '#2D5BFF', 'silent-film': '#C9A66B',
    'animation': '#FF4D8D', 'newsreel': '#8A8F98', 'documentary': '#3FA796',
    'ephemeral': '#7C5BBA', 'short-film': '#E8A317',
  };

  /** The apps' procedural typographic card, web twin: shown when an item has
      no real/generated art to fetch (series: ids aren't archive.org items, so
      /services/img would return the Archive's generic placeholder) or when
      every fetch attempt failed. Never an archive.org placeholder. */
  function placeholderArt(row) {
    const d = document.createElement('div');
    d.className = 'card-ph';
    d.style.setProperty('--ph-accent', TYPE_ACCENTS[row[3]] || '#555');
    const s = document.createElement('span');
    s.textContent = row[1];
    d.append(s);
    return d;
  }

  /* ---------------------------------------------------------------- *
   * Feeds & Integrations (#/feeds, WEB-DESIGN §8.6): the IPTV playlist, *
   * the Xtream sign-in and the MCP address, each with a Copy button —  *
   * an address is pasted into another app, not opened in this one.    *
   * ---------------------------------------------------------------- */
  const FeedsView = {
    bound: false,
    render() {
      if (this.bound) return;
      this.bound = true;
      const status = $('feeds-copy-status');
      for (const b of document.querySelectorAll('.feed-copy')) {
        b.addEventListener('click', async () => {
          const el = $(b.dataset.copy);
          try {
            await navigator.clipboard.writeText(el.textContent.trim());
            b.textContent = 'Copied';
            setTimeout(() => { b.textContent = 'Copy'; }, 1600);
          } catch {
            // No clipboard permission (an embedded web view, an old
            // browser): select the address so it can be copied by hand.
            const r = document.createRange();
            r.selectNodeContents(el);
            const sel = getSelection();
            sel.removeAllRanges();
            sel.addRange(r);
            status.textContent = 'Could not copy; the address is selected.';
          }
        });
      }
    },
  };

  /* ---------------------------------------------------------------- *
   * Router — URL-driven state (the web superpower)                    *
   * ---------------------------------------------------------------- */
  const VIEWS = ['home', 'browse', 'search', 'library', 'item', 'series', 'about',
                 'surprise', 'playlist', 'channels', 'collections', 'collection',
                 'cartoons', 'list', 'together', 'details', 'feeds'];
  let browseObserver = null;   // disconnected on every view switch

  /* WHERE YOU WERE. Each history entry keeps its own scroll, how many cards
     were drawn and the card opened, so Back returns there. A new visit has no
     entry state and starts at the top. */
  const Place = {
    hash: null,          // the address of the view on screen
    timer: null,
    save(focus) {
      clearTimeout(this.timer);
      if (location.hash !== this.hash) return;
      const state = history.state || {};
      const shown = location.hash.startsWith('#/search') ? Search.shown : Browse.shown;
      history.replaceState({ ...state, place: {
        scroll: $('main').scrollTop, shown,
        focus: focus === undefined ? state.place?.focus : focus,
      } }, '');
    },
    watch() {
      $('main').addEventListener('scroll', () => {
        clearTimeout(this.timer);
        this.timer = setTimeout(() => this.save(), 200);
      }, { passive: true });
      document.addEventListener('click', e => {
        const a = e.target.closest?.('a[href^="#"]');
        if (a) this.save(a.closest('main') ? a.getAttribute('href') : null);
      }, true);
    },
    /** After the view has drawn. Content that arrives late is waited for,
     *  and a viewer who has started scrolling is left alone. */
    restore(place, view) {
      const main = $('main');
      const hash = this.hash;
      let tries = 0, last = 0;
      const step = () => {
        if (hash !== location.hash || Math.abs(main.scrollTop - last) > 2) return;
        main.scrollTop = place.scroll;
        last = main.scrollTop;
        if (Math.abs(last - place.scroll) > 2 && ++tries < 40) { setTimeout(step, 100); return; }
        const link = place.focus && [...view.querySelectorAll('a[href]')]
          .find(a => a.getAttribute('href') === place.focus);
        link?.focus({ preventScroll: true });
      };
      step();
    },
  };

  function route() {
    clearTimeout(Place.timer);
    const tv = document.documentElement.classList.contains('tv');   // tv.js keeps its own
    const place = tv ? null : history.state?.place || null;
    Place.hash = location.hash;
    let drawn = null;
    const hash = location.hash.replace(/^#\/?/, '');
    const [path, queryStr] = hash.split('?');
    const q = new URLSearchParams(queryStr || '');
    const seg = path.split('/').filter(Boolean);

    if (browseObserver) { browseObserver.disconnect(); browseObserver = null; }

    let name = seg[0] || 'home';
    if (!VIEWS.includes(name)) name = 'home';
    // Leaving the room's page leaves the room (launch audit A16): the
    // follower kept polling, kept telling the host "I'm here", and steered
    // the next film played in the same <video>.
    if (name !== 'together') TogetherView.stop();
    const shown = showView(name);
    updateSmartBanner(name, seg);
    const arrived = shown.then(() => arrive(name, path));

    if (name === 'home') Home.render();
    if (name === 'browse') Browse.render(q, place);
    if (name === 'search') drawn = Search.render(q, place);
    if (name === 'library') { Library.arranging = false; renderCategoryPrefs(); drawn = Library.render(); }
    if (name === 'item') Item.render(decodeURIComponent(seg[1] || ''));
    if (name === 'series') SeriesView.render(decodeURIComponent(seg[1] || ''));
    if (name === 'surprise') Surprise.render();
    if (name === 'playlist') { PlaylistView.arranging = false; PlaylistView.render(decodeURIComponent(seg[1] || '')); }
    // The blob can contain '/' after base64url? No — base64url is [A-Za-z0-9_-],
    // so seg[1] is the whole thing. Taking the join anyway costs nothing and
    // survives anyone "helpfully" re-encoding the link.
    if (name === 'list') SharedList.render(seg.slice(1).join(''));
    // A Watch Together room. The code and the film id ride in ONE segment
    // joined by a dash, and an archive id routinely contains dashes — so the
    // parser splits on the FIRST one only (js/together.js).
    if (name === 'together') TogetherView.render(seg.slice(1).join('/'));
    if (name === 'channels') ChannelsView.render();
    if (name === 'collections') Collections.renderList();
    if (name === 'collection') Collections.renderOne(decodeURIComponent(seg[1] || ''));
    if (name === 'cartoons') Cartoons.render();
    if (name === 'about') renderCategoryPrefs();     // a television's Settings
    if (name === 'feeds') FeedsView.render();
    if (name === 'details') ArchiveAddress.render(decodeURIComponent(seg[1] || ''));
    Promise.all([arrived, drawn]).then(() => {
      if (name === 'browse') Browse.showPressed();
      if (place) Place.restore(place, $(`view-${name}`));
    });
  }

  /** A new screen says where you are: the tab, history and a screen reader all
   *  get its heading (WCAG 2.4.2, 2.4.3). A heading filled after a fetch is
   *  followed. The first load leaves focus alone, and the TV layer manages its
   *  own. */
  const SITE_TITLE = document.title;
  let lastPath = null, titleWatch = null;
  function arrive(name, path) {
    if (titleWatch) { titleWatch.disconnect(); titleWatch = null; }
    const view = $(`view-${name}`);
    const h1 = view.querySelector('h1');
    const retitle = () => {
      const text = h1?.textContent.trim();
      document.title = text && name !== 'home' ? `${text} — Archive Watch` : SITE_TITLE;
    };
    retitle();
    if (h1) {
      titleWatch = new MutationObserver(retitle);
      titleWatch.observe(h1, { childList: true, characterData: true, subtree: true });
    }
    const moved = lastPath !== null && lastPath !== path;
    lastPath = path;
    if (!moved || !h1 || view.contains(document.activeElement) || $('player').open ||
        document.documentElement.classList.contains('tv')) return;
    h1.tabIndex = -1;
    h1.focus({ preventScroll: true });
  }

  /* ---------------------------------------------------------------- *
   * archive.org addresses (2026-09-26, the Orphaned Films research):  *
   * swap archive.org for archivewatch.org, or paste an archive.org    *
   * link into search, and land on the film — the one we keep, or the  *
   * film a merged upload became (aliases.json). Anything else says so  *
   * and links back: this site shows what its rights audit keeps.      *
   * ---------------------------------------------------------------- */
  /** "Something wrong with this film?" (2026-09-26, the Orphaned Films
   *  research): report.html, which offers an email and the GitHub issue form,
   *  with only what identifies the report — the film's id and where it was
   *  seen. Short, because the TVs show it as a QR code. Every platform builds
   *  the same URL (FilmProblem on Apple/Android/Roku). */
  function filmProblemURL(id, where) {
    return 'https://archivewatch.org/report.html' +
      `?film=${encodeURIComponent(id)}&where=${encodeURIComponent(where)}`;
  }

  const ArchiveAddress = {
    /** The archive.org identifier in a pasted link, or null. */
    idFrom(text) {
      const m = String(text || '').trim()
        .match(/^(?:https?:\/\/)?(?:www\.)?(?:archive\.org|archivewatch\.org)\/(?:details|download|embed)\/([^/?#\s]+)/i);
      return m ? decodeURIComponent(m[1]) : null;
    },
    async render(id) {
      const title = $('details-title'), link = $('details-archive');
      title.textContent = ''; link.hidden = true;
      // route() runs only after Data.load(), so the index is here already;
      // episodes arrive just after it.
      await Data.episodesReady;
      const here = Data.byID.get(id) ? id : await Aliases.survivor(id);
      if (here) { location.replace(`#/item/${encodeURIComponent(here)}`); return; }
      title.textContent = 'Not in Archive Watch';
      link.href = `https://archive.org/details/${encodeURIComponent(id)}`;
      link.hidden = false;
    },
  };

  /** Small on/off preferences kept in localStorage. Each reads its default on
   *  every access rather than caching, so a change in About takes effect on the
   *  next tune-in without a reload. */
  const Prefs = {
    read(key, dflt) {
      try {
        const v = localStorage.getItem(key);
        return v === null ? dflt : v === '1';
      } catch { return dflt; }
    },
    write(key, v) {
      try { localStorage.setItem(key, v ? '1' : '0'); } catch { /* private mode */ }
    },
    get commercials() { return this.read('aw_commercials', true); },
    set commercials(v) { this.write('aw_commercials', v); },
    // Default OFF. The end-of-film CHOOSER is the default behaviour because a
    // choice keeps the viewer deciding what to watch; autoplay is for people
    // who have decided they want the opposite, and it still shows the chooser
    // with a countdown they can stop.
    get autoplay() { return this.read('aw_autoplay', false); },
    set autoplay(v) { this.write('aw_autoplay', v); },
  };

  /** Categories the viewer has switched off. Parity with the apps' category
   *  visibility toggles. Stored as a list of contentType ids; an empty list
   *  (the default) shows everything.
   *
   *  Applied at the SAME single point as "hide watched" — inside
   *  shelfSection — plus the category tile row, so a category cannot be
   *  switched off yet still have a door standing open to it. */
  const Categories = {
    hidden: new Set(),
    load() {
      try {
        this.hidden = new Set(JSON.parse(localStorage.getItem('aw_hidden_cats') || '[]'));
      } catch { this.hidden = new Set(); }
      return this.hidden;
    },
    save() {
      try { localStorage.setItem('aw_hidden_cats', JSON.stringify([...this.hidden])); }
      catch { /* private mode */ }
    },
    hides(row) { return this.hidden.has(row[3]); },
  };

  /** "Hide films I've finished". The DATA has been there all along --
   *  saveProgress records a durable `everDone` (Decision 078 parity, a rewatch
   *  resets the position but never removes "you have watched this"). What was
   *  missing was somewhere to say so, which is why PARITY recorded this as
   *  blocked on a settings surface rather than on the feature.
   *
   *  The set is resident because Home.render() is synchronous; it is refreshed
   *  at boot and whenever playback persists progress. Default OFF: a viewer who
   *  has watched a lot should not open Home one day to a page that has quietly
   *  emptied itself. */
  const Watched = {
    ids: new Set(),
    get on() {
      try { return localStorage.getItem('aw_hide_watched') === '1'; } catch { return false; }
    },
    set on(v) {
      try { localStorage.setItem('aw_hide_watched', v ? '1' : '0'); } catch { /* private mode */ }
    },
    async refresh() {
      try {
        const rows = await DB.progress();
        this.ids = new Set(rows.filter(p => p.everDone).map(p => p.id));
      } catch { this.ids = new Set(); }
    },
    /** True when this row should be hidden from a discovery surface. */
    hides(row) { return this.on && this.ids.has(row[0]); },
  };

  /** Decade bucket for a row, or null. */
  function rowDecade(r) {
    const d = r[2] && Math.floor(r[2] / 10) * 10;
    return (d && d >= 1890 && d <= 2030) ? d : null;
  }

  function filterHits(hits, fType, fDecade) {
    return hits.filter(r =>
      (!fType || r[3] === fType) &&
      (!fDecade || rowDecade(r) === Number(fDecade)));
  }

  /** Which search-result chips to offer.
   *
   *  Each facet is computed against the OTHER facet's current selection, never
   *  against the whole result set. Offering decades from all hits while a type
   *  is active promises combinations that do not exist -- measured on the live
   *  index, five decade chips emptied the grid once "Silent film" was chosen.
   *  A chip that leads nowhere is worse than a chip that is absent, and
   *  tools/test_search_facets.mjs asserts exactly that property. */
  function searchFacets(hits, fType, fDecade) {
    const byDecade = fDecade ? hits.filter(r => rowDecade(r) === Number(fDecade)) : hits;
    const byType = fType ? hits.filter(r => r[3] === fType) : hits;
    return {
      types: [...new Set(byDecade.map(r => r[3]).filter(Boolean))],
      decades: [...new Set(byType.map(rowDecade).filter(Boolean))].sort((a, b) => a - b),
    };
  }

  /** The rows behind More Like This, as data. Shared with the end-of-film
   *  chooser so Detail and the player can never disagree about what is
   *  related. Same rule as before: same category, then YEAR proximity (±10y),
   *  then POPULARITY (index order). No shuffle — that made it random on every
   *  visit. (colorMode isn't in the index, so the apps' colour tiebreak is
   *  app-only.) */
  function relatedRows(row, limit, ranked = null) {
    const [id, , year, type] = row;
    // Decision 139: the pipeline's ranking (shared series, director, cast,
    // writer, keywords) leads when the detail shard carries it; the old rule
    // below only fills the rest of the row.
    const lead = (ranked || []).map(a => Data.byID.get(a)).filter(r => r && r[0] !== id);
    if (lead.length >= limit) return lead.slice(0, limit);
    const taken = new Set(lead.map(r => r[0]));
    return lead.concat(fallbackRelated(row, limit).filter(r => !taken.has(r[0]))).slice(0, limit);
  }

  function fallbackRelated(row, limit) {
    const [id, , year, type] = row;
    return Data.rows
      .filter(r => r[0] !== id && r[3] === type && Data.isPro(r) && Data.rec(r))
      .map((r, idx) => ({
        r, idx,
        near: (year && r[2] && Math.abs(r[2] - year) <= 10) ? 0 : 1,
        dy: (year && r[2]) ? Math.abs(r[2] - year) : 9999,
      }))
      .sort((a, b) => a.near - b.near || a.dy - b.dy || a.idx - b.idx)
      .slice(0, limit)
      .map(s => s.r);
  }

  /** Which store a visitor's device can actually install from: 'fire',
   *  'play', or null for everyone else (iOS has Safari's own banner, desktop
   *  has neither app).
   *
   *  Fire is tested FIRST and that order is load-bearing: a Fire tablet's UA
   *  contains "Android" too, so testing Android first sends every Fire visitor
   *  to Google Play, where this app cannot be installed at all. Fire devices
   *  announce themselves with Silk or an AFT<model> token. */
  function appStorePlatform(ua) {
    if (/\bSilk\b|\bAFT[A-Z0-9]/.test(ua)) return 'fire';
    if (/Android/.test(ua)) return 'play';
    return null;
  }

  /** The Android / Fire TV counterpart to iOS's native Smart App Banner.
   *
   *  Owner's goal for the site: someone arriving from a promotional post
   *  should reach the native app easily. iOS gets that from Safari's own
   *  banner (the meta tag in index.html, retargeted per page below). Android
   *  and Fire visitors had only a footer link at the bottom of a long page.
   *
   *  It links to the STORE listing rather than trying to open the app: a page
   *  cannot detect whether an app is installed, and Play/Amazon already show
   *  "Open" when it is. Dismissal is remembered, and the banner never returns
   *  -- an install offer that reappears is a nag, and the four-question test
   *  in CLAUDE.md rules that out.
   */
  function showAppBanner() {
    const host = $('app-banner');
    if (!host) return;
    const platform = appStorePlatform(navigator.userAgent || '');
    if (!platform) return;
    // Already installed as a PWA, or already dismissed: say nothing.
    if (matchMedia('(display-mode: standalone)').matches) return;
    try { if (localStorage.getItem('aw_appbanner_off')) return; } catch { /* private mode */ }

    const store = platform === 'fire'
      ? { href: 'https://www.amazon.com/gp/mas/dl/android?p=com.archivewatch.app',
          where: 'Amazon Appstore' }
      : { href: 'https://play.google.com/store/apps/details?id=com.archivewatch.app',
          where: 'Google Play' };

    const icon = document.createElement('img');
    icon.src = 'assets/app-icon/app-icon.png'; icon.alt = ''; icon.width = 40; icon.height = 40;
    const text = document.createElement('div');
    text.className = 'app-banner-text';
    text.innerHTML = '<strong>Archive Watch</strong>';
    const sub = document.createElement('span');
    sub.textContent = `Free on ${store.where}`;
    text.append(sub);
    const open = document.createElement('a');
    open.className = 'btn-primary app-banner-open';
    open.href = store.href; open.target = '_blank'; open.rel = 'noopener';
    open.textContent = 'Get';
    const close = document.createElement('button');
    close.className = 'app-banner-close';
    close.type = 'button';
    close.setAttribute('aria-label', 'Dismiss');
    close.textContent = '\u2715';
    close.onclick = () => {
      host.hidden = true;
      try { localStorage.setItem('aw_appbanner_off', '1'); } catch { /* private mode */ }
    };
    host.replaceChildren(icon, text, open, close);
    host.hidden = false;
  }

  /** Point the iOS Smart App Banner's `app-argument` at the current page's
      universal link, so "Open" in the native banner deep-links into the app
      (item/series open their detail; everything else opens to home). Native
      Safari renders the banner from the meta tag — we only refresh its target. */
  function updateSmartBanner(name, seg) {
    const meta = document.querySelector('meta[name="apple-itunes-app"]');
    if (!meta) return;
    let arg = 'https://archivewatch.org/';
    if (name === 'item' && seg[1]) arg += `item/${encodeURIComponent(decodeURIComponent(seg[1]))}`;
    else if (name === 'series' && seg[1]) arg += `series/${encodeURIComponent(decodeURIComponent(seg[1]))}`;
    meta.setAttribute('content', `app-id=6776697407, app-argument=${arg}`);
  }


  /** How many rows each category tile would show. Documentary is
   *  genre-resolved rather than a contentType, so a plain tally undercounts it
   *  — the tile row knew that and the preferences list did not, which left
   *  Documentary with a tile the viewer could not switch off. One function, so
   *  the two cannot disagree again. */
  function categoryCounts() {
    const counts = {};
    for (const r of Data.rows) counts[r[3]] = (counts[r[3]] || 0) + 1;
    counts['documentary'] = Data.rows.reduce(
      (n, r) => n + (r[9] === 1 && r[3] !== 'animation' ? 1 : 0), 0);
    return counts;
  }

  /** The Preferences category list. Rendered when About OPENS, not at boot:
   *  at boot `Data.rows` is still empty (the catalog has not loaded), so the
   *  list came out with zero switches — measured, not theorised. Rendering on
   *  the route also keeps it correct after the seed → full-index swap. */
  function renderCategoryPrefs() {
    const catHost = $('pref-categories');
    if (!catHost) return;
    // The same counts and the same >=30 floor the tile row uses, so the list
    // never offers a switch for a category that would show nothing either way
    // — and never omits one that has a tile.
    const counts = categoryCounts();
    const cats = (Data.featured?.categories || []).filter(c => (counts[c.id] || 0) >= 30);
    catHost.replaceChildren(...cats.map(c => {
      const label = document.createElement('label');
      label.className = 'pref-cat';
      const box = document.createElement('input');
      box.type = 'checkbox';
      box.checked = !Categories.hidden.has(c.id);
      box.onchange = () => {
        if (box.checked) Categories.hidden.delete(c.id); else Categories.hidden.add(c.id);
        Categories.save();
        Home.rendered = false;
        Home.render();
      };
      const span = document.createElement('span');
      span.textContent = c.displayName;
      label.append(box, span);
      return label;
    }));
  }

  function showView(name) {
    const swap = () => {
      VIEWS.forEach(v => { $(`view-${v}`).hidden = v !== name; });
      document.querySelectorAll('.topnav a').forEach(a => {
        a.setAttribute('aria-current',
          String(a.dataset.nav === (name === 'item' ? '' : name)));
      });
      $('main').scrollTop = 0;
    };
    // View Transitions: a cross-fade between surfaces, which is most of what
    // makes a hash-routed page feel like an app rather than a document. Pure
    // progressive enhancement — where the API is absent, or the viewer has
    // asked for reduced motion, the swap runs exactly as it did before.
    //
    // The callback MUST do the whole DOM update: the browser snapshots before
    // calling it and again after it resolves, so a swap left outside gets no
    // transition and, worse, can be captured half-done.
    if (!document.startViewTransition ||
        matchMedia('(prefers-reduced-motion: reduce)').matches) {
      swap();
      return Promise.resolve();
    }
    // A second navigation before the animation starts skips this one: `ready`
    // rejects, and nothing is wrong, because swap has still run.
    const transition = document.startViewTransition(swap);
    transition.ready.catch(e => {
      if (e.name !== 'AbortError') throw e;
    });
    return transition.updateCallbackDone || Promise.resolve();
  }

  /* ---------------------------------------------------------------- *
   * Home                                                              *
   * ---------------------------------------------------------------- */
  const Home = {
    heroTimer: null,
    rendered: false,

    render() {
      if (this.rendered) return;
      this.rendered = true;
      const heroIDs = this.hero();
      const host = $('home-shelves');
      // render() used to be one-shot (guarded by `rendered`), so it only ever
      // APPENDED. The preferences toggle re-renders, and without this the
      // shelves stacked: 28 -> 81 sections and 360 -> 1021 cards, with the
      // stale copy still showing films the new filter had removed.
      host.replaceChildren();
      // Cross-shelf dedup (the apps' Home rule): an item shows once, in the
      // first shelf that claims it, so Home isn't aliases of one popular list.
      // Keyed on normalized TITLE+year (not archiveID) so two uploads of the same
      // film — different ids, same title — can't repeat across shelves either.
      const dedupKey = r => {
        const t = String(r[1] || '').toLowerCase().normalize('NFKD').replace(/[^a-z0-9]/g, '');
        return (t && r[2]) ? `ty:${t}|${r[2]}` : `id:${r[0]}`;
      };
      const used = new Set(heroIDs.map(id => Data.byID.get(id)).filter(Boolean).map(dedupKey));
      const shelfSection = (title, subtitle, rows) => {
        // Every Home shelf funnels through here, so "hide watched" is applied
        // ONCE rather than at a dozen call sites. A shelf that thins below its
        // floor returns an empty fragment -- appending that is a no-op, so the
        // callers' `host.append(shelfSection(...))` needs no change.
        rows = rows.filter(r => !Watched.hides(r) && !Categories.hides(r));
        // A TV needs a FULL ROW. On a 1080p panel a rail of four tiles reads as
        // a shelf that failed to load rather than a short one — Roku raised its
        // floor to 7 for exactly this complaint (F2). On a phone four tiles is
        // a perfectly good shelf and more than fills the width, so the floor is
        // read from the context instead of one number being wrong somewhere:
        // tv.js stamps `tv` on <html>, checked live because the TV layer boots
        // after this script is parsed.
        const floor = document.documentElement.classList.contains('tv') ? 7 : 4;
        if (rows.length < floor) return document.createDocumentFragment();
        const sec = document.createElement('section');
        sec.className = 'shelf';
        const h = document.createElement('h2');
        h.textContent = title;
        sec.append(h);
        if (subtitle) {
          const s = document.createElement('p');
          s.className = 'muted shelf-sub';
          s.textContent = subtitle;
          sec.append(s);
        }
        const rail = document.createElement('div');
        rail.className = 'shelf-row';
        rail.append(...rows.map(card));
        sec.append(rail);
        return sec;
      };
      // Public Domain Day: this year's class, with the way to every class. From
      // December 26 to January 8 it leads the page (owner, 2026-12-16).
      const pdRow = () => {
        const y = PublicDomainDay.currentClass();
        const pd = shuffle(Data.rows.filter(r =>
          r[2] === y && Data.isPro(r) && Data.isFilm(r) && Data.plays(r) && Data.rec(r) && !used.has(dedupKey(r)))).slice(0, 16);
        if (pd.length < 6) return;
        pd.forEach(r => used.add(dedupKey(r)));
        const sec = shelfSection('Public Domain Day', PublicDomainDay.rowSubtitle(y), pd);
        const all = document.createElement('a');
        all.className = 'shelf-all';
        all.href = `#/browse?pd=${y}`;
        all.textContent = 'See All';
        sec.querySelector('h2')?.append(all);
        Arriving.load().then(list => {
          if (!list || Arriving.open(list)) return;
          const next = Arriving.link(list);
          next.className = 'shelf-all';
          sec.querySelector('h2')?.append(next);
        });
        host.append(sec);
      };
      const pdLeads = PublicDomainDay.isSeason() || /[?&]pdseason\b/.test(location.search);
      if (pdLeads) pdRow();
      host.append(this.categoryTiles());
      // Featured shelves in the CANONICAL Apple-TV order (not featured.json file order) — owner
      // 2026-06-29 shelf parity. Ids absent from the catalog are skipped.
      const shelfById = Object.fromEntries((Data.featured?.shelves || []).map(s => [s.id, s]));
      for (const sid of HOME_SHELF_PRIORITY) {
        const shelf = shelfById[sid];
        if (!shelf) continue;
        const rows = Data.shelfRows(shelf, 32)
          .filter(r => Data.homeShelfAdmits(shelf, r) && !used.has(dedupKey(r))).slice(0, 16);
        if (rows.length < 4) continue;
        rows.forEach(r => used.add(dedupKey(r)));
        host.append(shelfSection(shelf.title, shelf.subtitle, rows));
      }
      // Community shelves (archive.org usage signals; index computes them vote-
      // floored). Render from the index shelves map, dedup-aware like the apps.
      const indexShelf = (id, title, subtitle) => {
        const rows = (Data.shelves[id] || []).map(x => Data.byID.get(x))
          .filter(r => r && Data.isPro(r) && Data.isFilm(r) && Data.plays(r) && Data.rec(r) && !used.has(dedupKey(r))).slice(0, 16);
        if (rows.length >= 4) {
          rows.forEach(r => used.add(dedupKey(r)));
          host.append(shelfSection(title, subtitle, rows));
        }
      };
      // Top Rated. Membership is COMPUTED by build_catalog_index (the same
      // rating DESC / 1000-vote-floor rule as CatalogDB.topRated), never
      // restated here -- Decision 050 exists because a client that restated a
      // pipeline score left Hidden Gems empty on four platforms for five
      // weeks. So there is deliberately no client fallback: an index that
      // predates the shelf simply omits the row.
      indexShelf('top-rated', 'Top Rated', 'The highest-rated films in the archive');
      indexShelf('watching-now', 'Watching Now', 'Most-viewed on archive.org this month');
      indexShelf('community-favorites', 'Community Favorites', 'Most-favorited by archive.org viewers');
      indexShelf('most-discussed', 'Most Discussed', 'Most reviewed on archive.org');
      // Hidden Gems — the index's `hidden-gems` shelf, which the pipeline fills
      // from the SAME computed flag the apps query (build_sqlite _mark_hidden_gems).
      // This used to shuffle the popularity TAIL, which is "random obscure", not
      // "high craft, low traffic" — no quality signal took part at all.
      let gems = (Data.shelves['hidden-gems'] || []).map(x => Data.byID.get(x))
        .filter(r => r && Data.isPro(r) && Data.isFilm(r) && Data.plays(r) && !used.has(dedupKey(r))).slice(0, 16);
      if (!gems.length) {
        // Index predates the shelf: fall back to the old tail shuffle so the row
        // degrades rather than disappearing.
        const tail = Data.rows.slice(Math.floor(Data.rows.length * 0.4));
        gems = shuffle(tail.filter(r => Data.isPro(r) && Data.isFilm(r) && Data.plays(r) && Data.rec(r) && !used.has(dedupKey(r)))).slice(0, 16);
      }
      if (gems.length >= 6) {
        gems.forEach(r => used.add(dedupKey(r)));
        host.append(shelfSection('Hidden Gems', 'Lovingly restored, rarely watched', gems));
      }
      if (!pdLeads) pdRow();
      // Director shelves, the apps' topDirectors rule: a director with at
      // least 3 qualifying films, the top 4 by count then name, titled
      // "Directed by X" as on iOS/macOS.
      //
      // Computed HERE rather than in the pipeline, unlike Top Rated. Decision
      // 050 forbids a client RESTATING a pipeline SCORE -- an internal number
      // the client cannot see and will drift from. A director is not a score:
      // the name is a column the index already carries per row, so grouping on
      // it is reading the data, not re-deriving a judgement.
      const dirFilms = new Map();
      for (const r of Data.rows) {
        const d = r[12];
        if (!d || !Data.isPro(r) || !Data.isFilm(r) || !Data.plays(r) || !Data.rec(r)) continue;
        let list = dirFilms.get(d);
        if (!list) dirFilms.set(d, list = []);
        list.push(r);
      }
      // Order: the pipeline's popularity rank (index.directorRank, owner
      // 2026-09-25); unranked directors, or an older index, by film count.
      const rankOf = new Map((Data.directorRank || []).map((d, i) => [d, i]));
      const rk = (d, n) => rankOf.has(d) ? rankOf.get(d) : 1e6 - n;
      const topDirs = [...dirFilms.entries()]
        .filter(([, films]) => films.length >= 3)
        .sort((a, b) => rk(a[0], a[1].length) - rk(b[0], b[1].length) || a[0].localeCompare(b[0]))
        // Take more candidates than shelves: the apps show 4, and skipping a
        // director a curated shelf already covers must not cost us a row.
        .slice(0, 12);
      // A curated shelf may already be ABOUT this director -- featured.json
      // carries a "Georges Melies" shelf, and adding "Directed by Georges
      // Meliès" below it reads as padding even though dedup keeps the films
      // distinct. Skip a director the page has already introduced.
      const shelfTitles = [...host.querySelectorAll('.shelf h2')]
        .map(h => h.textContent.toLowerCase());
      const alreadyOnPage = (name) => {
        const n = name.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '');
        return shelfTitles.some(t =>
          t.normalize('NFD').replace(/[\u0300-\u036f]/g, '').includes(n));
      };
      let directorRows = 0;
      for (const [name, films] of topDirs) {
        if (directorRows >= 4) break;
        if (alreadyOnPage(name)) continue;
        const rows = films.filter(r => !used.has(dedupKey(r))).slice(0, 16);
        if (rows.length < 4) continue;
        rows.forEach(r => used.add(dedupKey(r)));
        host.append(shelfSection(`Directed by ${name}`,
          `${films.length} films in the archive`, rows));
        directorRows++;
      }
      host.append(this.eraTiles());   // last row, matching the apps
      if (!host.children.length) {
        const p = document.createElement('p');
        p.className = 'muted';
        p.textContent = 'Shelves are unavailable right now — try Browse.';
        host.append(p);
      }
    },

    /** Category tiles (apps' Browse-by-Category row): featured.json accents,
        count-gated ≥30 so a near-empty grid never ships behind a tile. */
    categoryTiles() {
      const counts = categoryCounts();
      const sec = document.createElement('section');
      sec.className = 'shelf';
      const h = document.createElement('h2');
      h.textContent = 'Browse by Category';
      const rail = document.createElement('div');
      rail.className = 'shelf-row tile-row';
      for (const cat of Data.featured?.categories || []) {
        if ((counts[cat.id] || 0) < 30) continue;
        if (Categories.hidden.has(cat.id)) continue;   // no door to a hidden room
        const a = document.createElement('a');
        a.className = 'cat-tile';
        a.href = `#/browse?type=${encodeURIComponent(cat.id)}`;
        a.style.setProperty('--tile-accent', cat.accent || '#555');
        a.textContent = cat.displayName;
        rail.append(a);
      }
      sec.append(h, rail);
      return sec;
    },

    /** Era tiles (apps' Browse-by-Era row) — the LAST Home row. */
    eraTiles() {
      const counts = {};
      for (const r of Data.rows) {
        // The count the tile's grid will show: #/browse?decade=d is "All".
        if (!r[2] || !Data.matchesCategory(r, '')) continue;
        const d = Math.floor(r[2] / 10) * 10;
        if (d >= 1890 && d <= 2020) counts[d] = (counts[d] || 0) + 1;
      }
      const sec = document.createElement('section');
      sec.className = 'shelf';
      const h = document.createElement('h2');
      h.textContent = 'Browse by Era';
      const rail = document.createElement('div');
      rail.className = 'shelf-row tile-row';
      for (const d of Object.keys(counts).map(Number).sort((a, b) => a - b)) {
        const a = document.createElement('a');
        a.className = 'era-tile';
        a.href = `#/browse?decade=${d}`;
        const big = document.createElement('strong');
        big.textContent = `${d}s`;
        const sub = document.createElement('span');
        sub.textContent = eraLabel(d + 5).toUpperCase();
        const n = document.createElement('em');
        n.textContent = titleCount(counts[d]);
        a.append(big, sub, n);
        rail.append(a);
      }
      sec.append(h, rail);
      return sec;
    },

    /** Marquee hero (WEB-DESIGN §4.1): a native scroll-snap carousel over the
        day-shuffled designed-art pool. Auto-advance pauses on hover/touch and
        hidden tabs, and is off entirely under prefers-reduced-motion. */
    hero() {
      // Prefer WIDE backdrops (col 7) so the hero is well-composed art, never a cropped 2:3 poster
      // (owner 2026-06-29). Fall back to the poster pool only if too few backdrops exist (e.g. before
      // the index carries the backdrop column).
      // THE APPS' MARQUEE RULE, carried by the index (col 16, schema 13 —
      // tools/build_catalog_index.hero_safe): positive rights evidence only.
      // Without it 46% of this pool was presumed-PD or renewal-zone films the
      // apps refuse (2026-09-24). An older index has no column 16 and falls
      // back to the year test below.
      const heroOK = r => r.length <= 16 || r[16] === 1;
      const filmPool = Data.rows.filter(r => Data.isPro(r) && Data.isFilm(r) && heroOK(r) && Data.rec(r));
      const wide = filmPool.filter(r => r[7]).slice(0, 300);
      const useWide = wide.length >= 4;
      let base = useWide ? wide : filmPool.slice(0, 300);
      // Never marquee a title that doesn't play (index col 8, schema 8 — verified
      // from the video's own bytes, not its metadata). Matches the app gate.
      // Falls back to the ungated pool while probe coverage climbs, and on an
      // older index that has no column 8, so the hero can never go empty.
      const verified = base.filter(r => r[8] === 1);
      if (verified.length >= 4) base = verified;
      // THE MARQUEE IS ARCHIVAL CINEMA. Owner, 2026-09-21: "Dollar Store
      // Killers" (2025) reached the hero with a modern TMDb poster, because
      // the rights audit bucketed it `safe_gov` off its archive item's
      // `collections: ["prelinger"]` while recording the evidence as
      // `source_unverified` -- a field the index does not carry. The index
      // has no rights column either, so the portable half of the apps' rule
      // is the one that does the work: the apps reject year >= 1978 unless
      // the bucket is `safe_pd_age`, and `safe_pd_age` measures 1065-1928,
      // so on a year alone the two rules agree exactly. A row with no year
      // passes, as it does on the apps.
      const archival = base.filter(r => !r[2] || Number(r[2]) < 1978);
      if (archival.length >= 4) base = archival;
      // Tonight leads (WEB-DESIGN §4.1b): the same film for everyone on this
      // LOCAL date, from the pipeline's schedule. The rest stay per-visit.
      const d = new Date();
      const today = `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`;
      const tonight = Data.byID.get(Data.tonight?.[today]);
      const pool = tonight
        ? [tonight, ...shuffle(base.filter(r => r[0] !== tonight[0])).slice(0, 5)]
        : shuffle(base).slice(0, 6);
      if (!pool.length) return [];
      const el = $('hero');
      const rail = $('hero-rail');
      const dots = $('hero-dots');
      el.hidden = false;

      rail.replaceChildren(...pool.map((row, i) => {
        const [id, title, year, type] = row;
        const slide = document.createElement('article');
        slide.className = 'hero-slide';
        slide.setAttribute('role', 'group');
        slide.setAttribute('aria-roledescription', 'slide');
        slide.setAttribute('aria-label', `${i + 1} of ${pool.length}: ${title}`);
        slide.onclick = () => { location.hash = `#/item/${encodeURIComponent(id)}`; };

        const ambient = document.createElement('div');
        ambient.className = 'hero-ambient';

        const wideArt = useWide && row[7];
        const poster = document.createElement('img');
        poster.className = wideArt ? 'hero-poster hero-wide' : 'hero-poster';
        poster.alt = '';
        poster.loading = i === 0 ? 'eager' : 'lazy';
        // Ambient mirrors whatever art actually loaded (it shares the HTTP
        // cache entry), so a throttled poster can't strand a blank backdrop.
        wireArt(poster, wideArt ? [row[7]] : [Data.poster(row), API.thumbnailURL(id)],
          src => { ambient.style.backgroundImage = `url("${src}")`; },
          () => { const ph = placeholderArt(row); ph.classList.add('hero-poster'); poster.replaceWith(ph); },
          wideArt ? 560 : 230);   // .hero-poster's widest (watch.css)

        const copy = document.createElement('div');
        copy.className = 'hero-copy';
        const eyebrow = document.createElement('p');
        eyebrow.className = 'hero-eyebrow';
        eyebrow.textContent = row === tonight ? 'Tonight'
          : [eraLabel(year), (type || '').replace(/-/g, ' ')].filter(Boolean).join(' · ');
        const h = document.createElement('h2');
        h.className = 'hero-title';
        h.textContent = title;
        const meta = document.createElement('p');
        meta.className = 'hero-meta';
        meta.textContent = year ? String(year) : '';
        // A real anchor, not a span. The slide's onclick serves a mouse and
        // NOTHING else: a D-pad remote reaches `a[href]`/`button` and no other
        // element, so with a span here the hero — the first thing on a TV
        // screen, and the marquee — could not be reached or opened at all.
        // Desktop keyboard users were equally stranded. The TV apps all put
        // focus on the hero's CTA (tvOS, Roku, Google TV), so this is the
        // matching idiom rather than a workaround.
        const cta = document.createElement('a');
        cta.className = 'hero-cta';
        cta.href = `#/item/${encodeURIComponent(id)}`;
        cta.textContent = 'Details';
        cta.onclick = e => e.stopPropagation();   // the slide would re-navigate
        copy.append(eyebrow, h, meta, cta);

        slide.append(ambient, poster, copy);
        return slide;
      }));

      dots.replaceChildren(...pool.map((row, i) => {
        const b = document.createElement('button');
        b.setAttribute('aria-label', `Show featured film ${i + 1}: ${row[1]}`);
        b.setAttribute('aria-current', String(i === 0));
        b.onclick = e => {
          e.stopPropagation();
          rail.scrollTo({ left: i * rail.clientWidth, behavior: 'smooth' });
        };
        return b;
      }));

      const current = () => Math.round(rail.scrollLeft / Math.max(1, rail.clientWidth));
      const sync = () => {
        const c = current();
        [...dots.children].forEach((d, i) => d.setAttribute('aria-current', String(i === c)));
      };
      rail.addEventListener('scroll', () => requestAnimationFrame(sync), { passive: true });
      // A resized window keeps the slide it was on: the offset is in pixels, so a wider
      // window showed the end of one slide and a title cut off at the edge.
      let shown = 0, railW = rail.clientWidth;
      rail.addEventListener('scroll', () => { if (rail.clientWidth === railW) shown = current(); }, { passive: true });
      if (window.ResizeObserver) new ResizeObserver(() => {
        if (rail.clientWidth === railW) return;
        railW = rail.clientWidth;
        rail.scrollLeft = shown * railW;
      }).observe(rail);

      // Auto-advance: the one ambient motion moment. Hover/touch pauses it;
      // reduced-motion users never see it (the snap rail stays manual).
      clearInterval(this.heroTimer);
      if (!matchMedia('(prefers-reduced-motion: reduce)').matches) {
        let paused = false;
        el.addEventListener('pointerenter', () => { paused = true; });
        el.addEventListener('pointerleave', () => { paused = false; });
        el.addEventListener('touchstart', () => { paused = true; }, { passive: true });
        this.heroTimer = setInterval(() => {
          if (paused || document.hidden || !el.isConnected) return;
          const next = (current() + 1) % pool.length;
          rail.scrollTo({ left: next * rail.clientWidth, behavior: 'smooth' });
        }, 7000);
      }
      return pool.map(r => r[0]);
    },
  };

  /* ---------------------------------------------------------------- *
   * Browse — filters live in the URL (#/browse?type=…&decade=…)       *
   * ---------------------------------------------------------------- */
  const TYPES = [
    ['', 'All'], ['feature-film', 'Films'], ['tv-series', 'TV Shows'],
    ['tv-special', 'TV Specials'],
    ['silent-film', 'Silent'], ['animation', 'Animation'],
    ['short-film', 'Shorts'], ['newsreel', 'Newsreels'],
    ['documentary', 'Documentary'], ['ephemeral', 'Ephemera'],
    ['commercial', 'Commercials'],
  ];
  /** A type's one name (NAMES.md): every filter, link and form reads it here.
   *  TYPE_LABELS is the singular, for the line above one film's title. */
  const TYPE_NAMES = { ...Object.fromEntries(TYPES), 'home-movie': 'Home Movies' };
  const typeName = t => TYPE_NAMES[t] || TYPE_LABELS[t] || t.replace(/-/g, ' ');
  // What a channel can be made of.
  const CHANNEL_TYPES = ['feature-film', 'silent-film', 'animation', 'short-film',
                         'newsreel', 'tv-special'];
  // TV never appears in the "All" film grid (owner directive 2026-06-18) — both
  // series cards and standalone tv-specials are reachable only via their chips.
  const TV_TYPES = new Set(['tv-series', 'tv-special', 'tv-episode']);

  // How long a film runs (2026-09-26): the SAME bands as Apple and Android's
  // RuntimeBand, over index column 17 (minutes; 0 = unknown, never matched).
  const LENGTHS = [
    ['under', 'Under 60 minutes', m => m > 0 && m < 60],
    ['hour', '60 to 90 minutes', m => m >= 60 && m <= 90],
    ['over', 'Over 90 minutes', m => m > 90],
  ];

  /* SORT RULES — the apps' own (SortMemory.swift, CatalogDB.Sort, UserState
   * Playlist.inMyOrder / PlaylistSort). tools/test_web_sort_rules.mjs reads
   * this block out of the shipped file. */
  // --- sort rules ---
  const SortRules = {
    /** Memory is per KIND of grid: television (series, specials) or films. */
    surface(type) { return type === 'tv-series' || type === 'tv-special' ? 'tv' : 'browse'; },
    /** Television is found by name; everything else leads with Popular. */
    defaultSort(surface) { return surface === 'tv' ? 'az' : 'pop'; },
    BROWSE: ['pop', 'rate', 'az', 'za', 'new', 'old'],
    key(surface) { return 'browseSort.' + surface; },
    /** Where a title is filed (iOS-DESIGN §4.2d, every app): past any opening mark,
     *  past The, A and An, at its first word. */
    fileAt(title) {
      const past = s => s.replace(/^[^\p{L}\p{N}]+/u, '');
      const k = past(String(title || '').toLowerCase());
      const rest = past(k.replace(/^(?:the|an|a) /, ''));
      return rest || k;
    },
    /** Letters first, then titles that begin with a number or anything else. */
    byTitle(a, b) {
      const x = SortRules.fileAt(a), y = SortRules.fileAt(b);
      const lx = /^\p{L}/u.test(x), ly = /^\p{L}/u.test(y);
      if (lx !== ly) return lx ? -1 : 1;
      return x.localeCompare(y, undefined, { sensitivity: 'base' });
    },
    /** Index rows: [id, title, year, type, …, rating10 (10), votes (11)]. */
    sortRows(rows, sort) {
      const t = SortRules.byTitle;
      const yr = r => r[2] || 0;
      if (sort === 'az') return [...rows].sort((a, b) => t(a[1], b[1]) || yr(a) - yr(b));
      if (sort === 'za') return [...rows].sort((a, b) => -t(a[1], b[1]) || yr(a) - yr(b));
      if (sort === 'new') return [...rows].sort((a, b) => (b[2] || 0) - (a[2] || 0));
      if (sort === 'old') return [...rows].sort((a, b) => (a[2] || 9999) - (b[2] || 9999));
      if (sort === 'rate') {
        // The pipeline's rank, column 19 (Decision 171): the largest crowd's
        // rating against that crowd's own average, discounted for a small
        // crowd. Unrated rows last; ties fall to votes, then title.
        if (rows.some(r => r.length > 19)) {
          const k = r => (r[19] == null ? -Infinity : r[19]);
          return [...rows].sort((a, b) =>
            (k(b) - k(a)) || ((b[11] || 0) - (a[11] || 0)) || t(a[1], b[1]));
        }
        // An index from before the rank: a film's score needs 100 votes to
        // count (a 9.8 from six people is noise); a series counts as it is.
        const score = r => {
          if (r[10] == null) return -1;
          return r[3] === 'tv-series' || (r[11] || 0) >= 100 ? r[10] : -1;
        };
        return [...rows].sort((a, b) =>
          (score(b) - score(a)) || ((b[11] || 0) - (a[11] || 0)) || t(a[1], b[1]));
      }
      return rows;
    },

    PLAYLIST: [['myOrder', 'My Order'], ['alphabetical', 'A–Z'],
               ['reverseAlphabetical', 'Z–A'], ['newest', 'Newest'], ['oldest', 'Oldest']],
    listKey: 'playlistSort.lists',
    contentsKey(id) { return 'playlistSort.' + id; },
    /** My Order: a list with no place (new since the last arrangement, or
     *  from before places existed) comes FIRST, newest first; then the
     *  arranged lists, ascending. */
    inMyOrder(lists) {
      const has = p => Number.isInteger(p.sortIndex);
      const newer = (a, b) => (b.createdAt || 0) - (a.createdAt || 0);
      return [...lists].sort((a, b) => {
        if (has(a) && has(b)) return (a.sortIndex - b.sortIndex) || newer(a, b);
        if (has(a) !== has(b)) return has(a) ? 1 : -1;
        return newer(a, b);
      });
    },
    /** Places for lists already in the viewer's order. Only a list whose
     *  place changed is stamped, so sync carries the move and nothing else. */
    arrange(ordered, now) {
      const at = now || Date.now();
      const changed = [];
      ordered.forEach((p, i) => {
        if (p.sortIndex !== i) { p.sortIndex = i; p.modifiedAt = at; changed.push(p); }
      });
      return changed;
    },
    sortLists(lists, sort) {
      const t = SortRules.byTitle;
      if (sort === 'alphabetical') return [...lists].sort((a, b) => t(a.name, b.name));
      if (sort === 'reverseAlphabetical') return [...lists].sort((a, b) => t(b.name, a.name));
      if (sort === 'newest') return [...lists].sort((a, b) => (b.createdAt || 0) - (a.createdAt || 0));
      if (sort === 'oldest') return [...lists].sort((a, b) => (a.createdAt || 0) - (b.createdAt || 0));
      return SortRules.inMyOrder(lists);
    },
    /** A playlist's films, as index rows, in the order asked; My Order is
     *  the list's own order. */
    sortFilms(items, sort, rowOf) {
      const t = SortRules.byTitle;
      const r = rowOf || (x => x);
      const newest = x => r(x)[2] || -Infinity;
      const oldest = x => r(x)[2] || Infinity;
      if (sort === 'alphabetical') return [...items].sort((a, b) => t(r(a)[1], r(b)[1]));
      if (sort === 'reverseAlphabetical') return [...items].sort((a, b) => t(r(b)[1], r(a)[1]));
      if (sort === 'newest') return [...items].sort((a, b) => newest(b) - newest(a));
      if (sort === 'oldest') return [...items].sort((a, b) => oldest(a) - oldest(b));
      return items;
    },
  };
  // --- end sort rules ---

  /* A PLAYLIST PLAYS (iOS-DESIGN §4.3b). tools/test_web_playlist_play.mjs reads
   * this block out of the shipped file. */
  // --- playlist play ---
  const ListPlay = {
    /** A series card has no file of its own; column 8 is 0 for it, and for a
     *  title whose copy the liveness check could not reach. */
    playable(row) {
      return row[3] !== 'tv-series' && (row[8] === undefined || row[8] === 1);
    },
    /** The player's queue from the page's [listed id, row] pairs, in the order
     *  on screen. Two listed ids can be one film after a merge: it plays once. */
    queue(films) {
      const seen = new Set();
      return films.filter(([, row]) => {
        if (!ListPlay.playable(row) || seen.has(row[0])) return false;
        seen.add(row[0]);
        return true;
      }).map(([listed, row]) => ({ id: row[0], title: row[1], listed }));
    },
    /** The first title not watched, or the top when every one is. */
    startAt(queue, watched) {
      const at = queue.findIndex(q => !watched.has(q.id) && !watched.has(q.listed));
      return at < 0 ? 0 : at;
    },
  };
  // --- end playlist play ---
  const LIST_STUCK = 'Nothing more in this list can be played right now.';

  /** A remembered choice on this browser; storage may be absent or refuse. */
  const Remembered = {
    get(key, allowed, fallback) {
      try {
        const v = localStorage.getItem(key);
        return allowed.indexOf(v) >= 0 ? v : fallback;
      } catch { return fallback; }
    },
    set(key, v) {
      try { localStorage.setItem(key, v); } catch { /* private mode */ }
    },
  };

  const Browse = {
    filtered: [],
    shown: 0,

    render(q, place) {
      const type = q.get('type') || '';
      const decade = q.get('decade') || '';
      const len = q.get('len') || '';
      const lenTest = (LENGTHS.find(l => l[0] === len) || [])[2];
      // The hash wins (a link, back/forward); otherwise the sort this kind of
      // grid was last given, otherwise its default.
      const surface = SortRules.surface(type);
      const asked = q.get('sort');
      const sort = SortRules.BROWSE.indexOf(asked) >= 0 ? asked
        : Remembered.get(SortRules.key(surface), SortRules.BROWSE, SortRules.defaultSort(surface));
      // A theme or a studio is the index's own column (21, 22: places in the facet
      // lists), so a choice finds what was tagged with it and not text that mentions it.
      const f = { type, decade, len, genre: q.get('genre') || '', collection: q.get('collection') || '', pd: q.get('pd') || '',
                  kw: (q.get('kw') || '').toLowerCase(), studio: (q.get('studio') || '').toLowerCase() };
      this.filtered = SortRules.sortRows(Data.rows.filter(r => this.passes(r, f, '')), sort);
      this.controls(f, sort);

      const n = this.filtered.length;
      const noun = type === 'tv-series' ? 'show' : 'title';
      $('browse-count').textContent = `${n.toLocaleString()} ${noun}${n === 1 ? '' : 's'}`;
      $('browse-empty').hidden = n > 0;
      $('browse-clear').href = f.pd ? `#/browse?pd=${encodeURIComponent(f.pd)}` : f.collection ? `#/browse?collection=${encodeURIComponent(f.collection)}`
        : type ? `#/browse?type=${encodeURIComponent(type)}` : '#/browse';
      this.heading(f);
      this.shown = 0;
      $('browse-grid').replaceChildren();
      do this.more(); while (this.shown < Math.min(place?.shown || 0, n));

      browseObserver = new IntersectionObserver(es => {
        if (es.some(e => e.isIntersecting)) this.more();
      });
      browseObserver.observe($('browse-sentinel'));
    },

    /** The places of a named theme or studio in a row's column, or its text in an
     *  index from before the columns. */
    tagged(r, col, list, name) {
      if (!name) return true;
      const at = (list || []).findIndex(x => x.toLowerCase() === name);
      if (r.length > col && at >= 0) return String(r[col] || '').includes(`|${at}|`);
      return !!r[6] && r[6].includes(name);
    },
    /** Does a row pass every filter but `skip`? A list counts its choices that way. */
    passes(r, f, skip) {
      const lenTest = (LENGTHS.find(l => l[0] === f.len) || [])[2];
      // A collection is every kind it holds; the type chips are for the whole catalog.
      const kind = f.collection ? Collections.holds(r, f.collection) : Data.matchesCategory(r, f.type);
      // A class of Public Domain Day: its year, and only what may be recommended.
      return kind && (skip === 'pd' || !f.pd || (r[2] === Number(f.pd) && Data.rec(r))) &&
        (skip === 'decade' || !f.decade || (r[2] && Math.floor(r[2] / 10) * 10 === Number(f.decade))) &&
        (skip === 'len' || !lenTest || lenTest(r[17] || 0)) &&
        (skip === 'genre' || !f.genre || String(r[13] || '').split('|').includes(f.genre)) &&
        (skip === 'kw' || this.tagged(r, 21, Data.facets.keywords, f.kw)) &&
        (skip === 'studio' || this.tagged(r, 22, Data.facets.studios, f.studio));
    },
    /** A collection's grid wears its own name (the apps: the Browse grid under the
     *  collection's title, with the same filters). */
    async heading(f) {
      const title = $('browse-title'), blurb = $('browse-blurb');
      $('browse-type-chips').hidden = !!f.collection;
      title.textContent = f.pd ? 'Public Domain Day' : 'Browse';
      blurb.textContent = f.pd ? PublicDomainDay.sentence(Number(f.pd)) : '';
      if (f.pd) {
        Arriving.load().then(list => {
          if (list && !Arriving.open(list) && blurb.textContent === PublicDomainDay.sentence(Number(f.pd))) {
            blurb.append(' ', Arriving.link(list));
          }
        });
      }
      blurb.hidden = !f.pd;
      if (!f.collection) return;
      title.textContent = '';
      const m = ((await Collections.loadMeta()) || []).find(x => x.id === f.collection);
      if ((location.hash.split('?')[1] || '').indexOf('collection=') < 0) return;   // left meanwhile
      const known = m || Collections.members(f.collection).length;
      title.textContent = m ? m.title : known ? f.collection.replace(/_/g, ' ') : 'Not in Archive Watch';
      blurb.textContent = m ? (m.blurb || '') : '';
      blurb.hidden = !blurb.textContent;
      if (!known) {
        $('browse-empty').hidden = true;
        $('browse-count').textContent = '';
      }
    },
    /** One list: its "any" row, then each choice that finds something, with how many. */
    fill(sel, any, f, key, choices, param) {
      const rows = Data.rows.filter(r => this.passes(r, f, key));
      const opts = choices(rows).filter(o => o.n > 0 || o.value === f[key]);
      // What is chosen is always listed, so it can be seen and undone.
      if (f[key] && !opts.some(o => o.value === f[key])) {
        opts.unshift({ value: f[key], label: key === 'decade' ? `${f[key]}s` : f[key], n: 0 });
      }
      sel.replaceChildren(new Option(any, ''),
        ...opts.map(o => new Option(`${o.label} (${o.n.toLocaleString()})`, o.value)));
      sel.value = f[key];
      sel.hidden = opts.length === 0;
      sel.onchange = () => this.setParam(param || key, sel.value);
    },

    more() {
      const next = this.filtered.slice(this.shown, this.shown + PAGE_SIZE);
      this.shown += next.length;
      $('browse-grid').append(...next.map(card));
    },

    setParam(k, v) {
      const q = new URLSearchParams((location.hash.split('?')[1]) || '');
      if (v) q.set(k, v); else q.delete(k);
      location.hash = `#/browse?${q.toString()}`;
    },

    /** On a phone the chips scroll sideways; the chosen one is brought into
     *  view. Not scrollIntoView, which would move the page too. */
    showPressed() {
      const host = $('browse-type-chips');
      const on = host.querySelector('[aria-pressed="true"]');
      if (!on) return;
      const box = host.getBoundingClientRect(), chip = on.getBoundingClientRect();
      if (chip.left < box.left || chip.right > box.right) {
        host.scrollLeft += chip.left - box.left - (box.width - chip.width) / 2;
      }
    },

    controls(f, sort) {
      const type = f.type;
      // The set never changes, so the chips are kept and only marked: redrawing
      // them threw a keyboard's focus off the page.
      const chips = $('browse-type-chips');
      if (!chips.children.length) {
        chips.append(...TYPES.map(() => document.createElement('button')));
      }
      TYPES.forEach(([val, label], i) => {
        const b = chips.children[i];
        b.type = 'button';
        b.textContent = label;
        b.setAttribute('aria-pressed', String(val === type));
        // A new kind of grid starts on ITS remembered sort, not this one's.
        b.onclick = () => {
          const q = new URLSearchParams((location.hash.split('?')[1]) || '');
          if (SortRules.surface(val) !== SortRules.surface(type)) q.delete('sort');
          if (val) q.set('type', val); else q.delete('type');
          location.hash = `#/browse?${q.toString()}`;
        };
      });

      const tally = (rows, each) => {
        const n = new Map();
        for (const r of rows) for (const k of each(r)) n.set(k, (n.get(k) || 0) + 1);
        return n;
      };
      const byCount = (a, b) => b.n - a.n || a.label.localeCompare(b.label);
      this.fill($('browse-genre'), 'All genres', f, 'genre', rows => {
        const n = tally(rows, r => (r[13] ? String(r[13]).split('|') : []));
        return [...n].map(([g, c]) => ({ value: g, label: g, n: c })).sort(byCount);
      });
      // The classes, newest first, each with how many of its works are here.
      if (f.pd) {
        this.fill($('browse-year'), 'Every year', f, 'pd', rows => {
          const n = tally(rows, r => (r[2] && Data.rec(r) ? [r[2]] : []));
          return PublicDomainDay.classes().map(y => ({ value: String(y), label: String(y), n: n.get(y) || 0 }));
        });
        $('browse-year').options[0].remove();
        $('browse-year').value = f.pd;
      } else $('browse-year').hidden = true;
      this.fill($('browse-decade'), 'All decades', f, 'decade', rows => {
        const n = tally(rows, r => (r[2] >= 1890 && r[2] <= 2029 ? [Math.floor(r[2] / 10) * 10] : []));
        return [...n].sort((a, b) => a[0] - b[0]).map(([d, c]) => ({ value: String(d), label: `${d}s`, n: c }));
      });
      // Minutes are index column 17; an unknown length matches no band.
      if (f.pd) $('browse-decade').hidden = true;
      this.fill($('browse-length'), 'Any length', f, 'len', rows =>
        LENGTHS.map(([v, label, test]) => ({ value: v, label, n: rows.filter(r => test(r[17] || 0)).length })));
      const named = (list, col) => rows =>
        (list || []).map(name => ({ value: name.toLowerCase(), label: name,
          n: rows.filter(r => this.tagged(r, col, list, name.toLowerCase())).length })).sort(byCount);
      this.fill($('browse-keyword'), 'All themes', f, 'kw', named(Data.facets.keywords, 21));
      this.fill($('browse-studio'), 'All studios', f, 'studio', named(Data.facets.studios, 22));

      $('browse-sort').value = sort;
      $('browse-sort').onchange = () => {
        const v = $('browse-sort').value;
        Remembered.set(SortRules.key(SortRules.surface(type)), v);
        this.setParam('sort', v);
      };
    },
  };

  /* ---------------------------------------------------------------- *
   * Search — client-side over the popularity-sorted index             *
   * ---------------------------------------------------------------- */
  const Search = {
    wired: false,
    shown: 0,
    hits: [], filtered: [], fType: '', fDecade: '',
    render(q, place) {
      const input = $('search-input');
      if (!this.wired) {
        this.wired = true;
        let t = null;
        input.addEventListener('input', () => {
          clearTimeout(t);
          t = setTimeout(() => {
            this.fType = ''; this.fDecade = '';
            this.writeHash(input.value.trim());
            this.run(input.value.trim(), true);
          }, 180);
        });
      }
      const initial = q.get('q') || '';
      input.value = initial;
      this.fType = q.get('type') || '';
      this.fDecade = q.get('decade') || '';
      return this.run(initial, false, place?.shown || 0);
    },
    /** The query and its filters live in the address (WEB-DESIGN §3.1). */
    writeHash(qs) {
      const q = new URLSearchParams();
      if (qs) q.set('q', qs);
      if (qs && this.fType) q.set('type', this.fType);
      if (qs && this.fDecade) q.set('decade', this.fDecade);
      const text = q.toString().replace(/\+/g, '%20');
      history.replaceState(history.state, '', text ? `#/search?${text}` : '#/search');
      Place.hash = location.hash;
    },
    _serial: 0,

    /** WAYS IN WITHOUT TYPING (TV-DESIGN §3.6, the ten-foot skill §6): an
        empty search offers the catalog's own doors — its kinds and decades —
        and Surprise, one press from a shelf. Nothing here is written by a
        model; the doors are Browse's own filters. */
    doors() {
      const box = document.createElement('div');
      box.className = 'search-doors';
      const h = document.createElement('p');
      h.className = 'muted';
      h.textContent = 'Or browse';
      const row = document.createElement('div');
      row.className = 'chips';
      const link = (text, href) => {
        const a = document.createElement('a');
        a.className = 'btn-ghost';
        a.href = href;
        a.textContent = text;
        return a;
      };
      for (const [val, label] of TYPES) if (val) row.append(link(label, `#/browse?type=${val}`));
      const decades = [...new Set(Data.rows.map(r => r[2] && Math.floor(r[2] / 10) * 10)
        .filter(d => d && d >= 1900 && d <= 1990))].sort();
      for (const d of decades) row.append(link(`${d}s`, `#/browse?decade=${d}`));
      row.append(link('Surprise Me', '#/surprise'));
      box.append(h, row);
      return box;
    },

    /** Sixty at a time, as Browse draws. */
    more() {
      const next = this.filtered.slice(this.shown, this.shown + PAGE_SIZE);
      this.shown += next.length;
      $('search-grid').append(...next.map(card));
    },
    /** Every match, narrowed by the chips; the count is of all of them. */
    narrow() {
      this.filtered = filterHits(this.hits, this.fType, this.fDecade);
      const n = this.filtered.length;
      $('search-count').textContent = n ? titleCount(n) : '';
    },
    watchEnd() {
      if (browseObserver) browseObserver.disconnect();
      browseObserver = new IntersectionObserver(es => {
        if (es.some(e => e.isIntersecting)) this.more();
      });
      browseObserver.observe($('search-sentinel'));
    },

    async run(qs, fromInput = false, want = 0) {
      const grid = $('search-grid');
      const status = $('search-status');
      status.textContent = '';
      if (!qs) {
        // A run still in flight for the last query must not paint over this.
        this._serial++;
        this.hits = []; this.filtered = []; this.shown = 0;
        $('search-count').textContent = '';
        const f = $('search-filters');
        if (f) { f.hidden = true; f.replaceChildren(); }
        grid.replaceChildren(this.doors()); this.renderEpisodes([]); this.renderArriving(null, Arriving.find(null, [])); return;
      }
      // A pasted archive.org link opens what it points at (ArchiveAddress) —
      // only as it is pasted. Forwarding from the URL too made Back land on
      // #/search?q=<link>, which forwarded again: a page Back could not leave.
      const pasted = fromInput && ArchiveAddress.idFrom(qs);
      if (pasted) { location.hash = `#/details/${encodeURIComponent(pasted)}`; return; }
      const terms = foldText(qs).split(/\s+/).filter(Boolean);
      // Commercials stay out of search unless the viewer asks for them.
      const adsAsked = terms.some(t => t.startsWith('commercial'));
      const hits = [];
      // Title + the rich-metadata search blob (Decision 046, schema 6: TMDb
      // keyword, AKA/original title, writer, studio) + the DIRECTOR, which the
      // index has carried since schema 10 and search never looked at: measured
      // on the live index, "dave fleischer" found 2 films and now finds 274,
      // "griffith" 90 -> 227, "hitchcock" 14 -> 34.
      //
      // Everything is accent-folded, query and haystack alike. Without it a
      // viewer typing "melies" gets 1 result while the column says "Méliès" —
      // 112 with folding, and "bunuel" goes 0 -> 4. Decision 100 called this
      // rule load-bearing for "also known as"; it is load-bearing here too.
      //
      // Built ONCE per loaded index rather than per keystroke, and keyed on the
      // rows array itself so the seed -> full-index swap rebuilds it.
      if (Data._hayFor !== Data.rows) {
        Data._hay = Data.rows.map(r =>
          foldText(r[1]) + ' ' + foldText(r[6]) + ' ' + foldText(r[12]));
        Data._hayFor = Data.rows;
      }
      for (let i = 0; i < Data.rows.length; i++) {
        const hay = Data._hay[i];
        if ((adsAsked || Data.rows[i][3] !== 'commercial') && terms.every(t => hay.includes(t))) {
          hits.push(Data.rows[i]);
        }
      }
      const fq = foldText(qs).trim();
      hits.sort((a, b) => searchRank(a, fq) - searchRank(b, fq));

      // Titles and directors are drawn at once. Cast lives in people.json, an
      // inverted index fetched only here, the first time someone searches; its
      // matches are added at the end when it lands. A fast typist can have two
      // runs in flight, so a stale one is dropped by its serial number.
      const serial = ++this._serial;
      this.hits = hits;
      this.narrow();
      this.shown = 0;
      grid.replaceChildren();
      do this.more(); while (this.shown < Math.min(want, this.filtered.length));
      this.renderEpisodes([]);
      this.renderArriving(null, Arriving.find(null, []));
      this.renderFilters();
      this.watchEnd();

      if (!People.map && !People.failed) status.textContent = 'Searching cast…';
      const [castIDs, , arriving] = await Promise.all(
        [People.filmIDs(terms), Data.episodesReady, Arriving.load()]);
      if (serial !== this._serial) return;
      status.textContent = '';
      if (castIDs.size) {
        const seen = new Set(hits.map(r => r[0]));
        for (const id of castIDs) {
          const r = Data.byID.get(id);
          if (r && !seen.has(id) && (adsAsked || r[3] !== 'commercial')) { hits.push(r); seen.add(id); }
        }
        this.narrow();
        while (this.shown < Math.min(Math.max(want, PAGE_SIZE), this.filtered.length)) this.more();
        this.renderFilters();
      }
      // Episode items (Decision 045): match the episode title OR its series name.
      // Row: [archiveID, slug, series, season, episode, title, still, year].
      const ehits = [];
      for (const e of Data.episodes) {
        const hay = foldText((e[5] || '') + ' ' + (e[2] || ''));
        if (terms.every(t => hay.includes(t))) { ehits.push(e); if (ehits.length >= 60) break; }
      }
      this.renderEpisodes(ehits);
      const coming = Arriving.find(arriving, terms);
      this.renderArriving(arriving, coming);

      // A filter from the address that nothing matches is dropped, not obeyed.
      if ((this.fType || this.fDecade) && !this.filtered.length) this.applyFilters();
      if (!hits.length && !ehits.length && !coming.films.length) {
        const p = document.createElement('p');
        p.className = 'muted';
        p.textContent = `Nothing matches “${qs}”.`;
        grid.append(p);
      }
    },


    /** Chips for the types and decades actually present in the current
        results. Rebuilt per query; hidden when there is nothing to choose
        between, because a filter row offering one option is chrome. */
    renderFilters() {
      const host = $('search-filters');
      if (!host) return;
      const hits = this.hits || [];
      const { types, decades } = searchFacets(hits, this.fType, this.fDecade);
      // A chosen filter always keeps its row, so it can be undone.
      const chosen = this.fType || this.fDecade;
      if (!chosen && (hits.length < 2 || (types.length < 2 && decades.length < 2))) {
        host.hidden = true; host.replaceChildren(); return;
      }
      // The row is rebuilt, so the chip that had focus is found again by key.
      const held = host.contains(document.activeElement) ? document.activeElement.dataset.key : null;
      const chip = (label, active, on, key) => {
        const b = document.createElement('button');
        b.type = 'button';
        b.dataset.key = key;
        b.textContent = label;
        b.setAttribute('aria-pressed', String(active));
        b.onclick = on;
        return b;
      };
      // Two rows in Browse's chip style (§4.3a): one of types, one of decades,
      // each scrolling sideways rather than wrapping into a block.
      const row = (kids) => {
        const d = document.createElement('div');
        d.className = 'chips';
        d.append(...kids);
        return d;
      };
      const rows = [];
      if (types.length > 1 || this.fType) {
        const kids = [chip('All types', !this.fType, () => { this.fType = ''; this.applyFilters(); }, 'type:')];
        for (const t of types) {
          kids.push(chip(typeName(t), this.fType === t,
            () => { this.fType = t; this.applyFilters(); }, `type:${t}`));
        }
        rows.push(row(kids));
      }
      if (decades.length > 1 || this.fDecade) {
        const kids = [chip('All decades', !this.fDecade,
          () => { this.fDecade = ''; this.applyFilters(); }, 'decade:')];
        for (const d of decades) {
          kids.push(chip(`${d}s`, this.fDecade === String(d),
            () => { this.fDecade = String(d); this.applyFilters(); }, `decade:${d}`));
        }
        rows.push(row(kids));
      }
      host.replaceChildren(...rows);
      host.hidden = false;
      if (held) host.querySelector(`[data-key="${held}"]`)?.focus({ preventScroll: true });
    },

    applyFilters() {
      // The other facet may have made this selection impossible.
      const hits = this.hits || [];
      if (this.fType && !hits.some(r => r[3] === this.fType)) this.fType = '';
      if (this.fDecade && !hits.some(r =>
          r[2] && Math.floor(r[2] / 10) * 10 === Number(this.fDecade))) this.fDecade = '';
      this.narrow();
      this.shown = 0;
      $('search-grid').replaceChildren();
      this.more();
      this.writeHash($('search-input').value.trim());
      this.renderFilters();          // repaint pressed states
    },

    /** Films that are not here yet, apart from the ones that play, under a heading
        that says when (§3.2b). Each opens its own page. A film searched for by name
        stands above the grid: "Dracula" has a hundred others under it. */
    renderArriving(list, { heading, films, named }) {
      let sec = document.getElementById('search-arriving');
      if (!sec) { sec = document.createElement('div'); sec.id = 'search-arriving'; }
      // Below means past the sentinel, so the grid still draws its next sixty.
      if (named) $('search-grid').before(sec); else $('search-sentinel').after(sec);
      sec.replaceChildren();
      if (!films.length) return;
      const h = document.createElement('h2'); h.textContent = heading;
      const grid = document.createElement('div'); grid.className = 'grid';
      const cards = fs => fs.map(f => Arriving.card(list, f));
      const first = named ? 3 : 12;
      grid.append(...cards(films.slice(0, first)));
      sec.append(h, grid);
      if (films.length > first) {
        const more = document.createElement('button');
        more.className = 'btn-ghost';
        more.textContent = `Show all ${films.length} films`;
        more.onclick = () => { grid.append(...cards(films.slice(first))); more.remove(); };
        sec.append(more);
      }
    },

    // The "Episodes" section above the film grid. Each row opens the episode's
    // OWN Detail (#/item/{archiveID}) — favorite / playlist / share all work there.
    renderEpisodes(hits) {
      let sec = document.getElementById('search-episodes');
      // Films and shows first, then episodes (tvOS-DESIGN §3.3b): five, and the rest behind a button.
      if (!sec) { sec = document.createElement('div'); sec.id = 'search-episodes'; $('search-sentinel').after(sec); }
      sec.replaceChildren();
      if (!hits.length) return;
      const h = document.createElement('h2'); h.textContent = 'Episodes'; sec.append(h);
      const rowFor = ([aid, , series, season, episode, title, still]) => {
        const a = document.createElement('a');
        a.className = 'episode-row';
        a.href = `#/item/${encodeURIComponent(aid)}`;
        const thumb = document.createElement('span'); thumb.className = 'episode-still';
        if (still) { const img = document.createElement('img'); img.loading = 'lazy'; img.alt = ''; img.src = still; thumb.append(img); }
        const meta = document.createElement('div'); meta.className = 'episode-meta';
        const t = document.createElement('strong'); t.textContent = title || 'Episode';
        const num = (season != null && episode != null) ? `S${season} · E${episode}`
          : (episode != null ? `Ep. ${episode}` : '');
        const s = document.createElement('span'); s.textContent = [series, num].filter(Boolean).join(' · ');
        meta.append(t, s); a.append(thumb, meta);
        return a;
      };
      sec.append(...hits.slice(0, 5).map(rowFor));
      if (hits.length > 5) {
        const more = document.createElement('button');
        more.className = 'btn-ghost';
        more.textContent = `Show all ${hits.length} episodes`;
        more.onclick = () => more.replaceWith(...hits.slice(5).map(rowFor));
        sec.append(more);
      }
    },
  };

  /* ---------------------------------------------------------------- *
   * Library — favorites + continue watching (IndexedDB, this browser) *
   * ---------------------------------------------------------------- */
  // Cross-device sync (js/drivesync.js): a no-op until the owner sets
  // AW_GOOGLE_CLIENT_ID in index.html. Init after DB exists.
  setTimeout(() => {
    const host = document.getElementById('library-sync');
    const apple = document.getElementById('library-sync-apple');
    // The Sync card shows when either provider is configured: each module
    // unhides its own host, and the card follows them (WEB-DESIGN §4.5).
    const card = document.getElementById('library-sync-card');
    const follow = () => { card.hidden = host.hidden && apple.hidden; };
    const mo = new MutationObserver(follow);
    for (const el of [host, apple]) mo.observe(el, { attributes: true, attributeFilter: ['hidden'] });
    window.AWDriveSync?.init(DB, host);
    window.AWCloudKitSync?.init(DB, apple);
    follow();
  }, 0);
  /** Tell both sync islands an edit is waiting (each is a no-op signed out). */
  function syncNudge() {
    window.AWDriveSync?.nudge?.();
    window.AWCloudKitSync?.nudge?.();
  }

  /** Move up / Move down for item `i` of `n`: the way to arrange with a
   *  keyboard, a touch screen or a remote, where dragging does not work. */
  function moveButtons(name, i, n, move) {
    const mk = (dir, glyph, label, to) => {
      const b = document.createElement('button');
      b.type = 'button';
      b.className = 'move-btn';
      b.dataset.dir = dir;
      b.textContent = glyph;
      b.setAttribute('aria-label', `${label}: ${name}`);
      b.disabled = to < 0 || to >= n;
      b.onclick = () => move(i, to);
      return b;
    };
    return [mk('up', '↑', 'Move up', i - 1), mk('down', '↓', 'Move down', i + 1)];
  }

  /** After a move the list is redrawn; focus follows the item to its new
   *  place, so a second press moves it again. */
  function focusMover(host, i, dir) {
    const row = host.children[i];
    if (!row) return;
    const b = row.querySelector(`.move-btn[data-dir="${dir}"]:not(:disabled)`)
      || row.querySelector('.move-btn:not(:disabled)');
    if (b) b.focus();
  }

  /** Native drag and drop, where a pointer offers it. */
  function dragToMove(row, i, move) {
    row.draggable = true;
    row.addEventListener('dragstart', e => {
      e.dataTransfer.effectAllowed = 'move';
      e.dataTransfer.setData('text/plain', String(i));
      row.classList.add('dragging');
    });
    row.addEventListener('dragend', () => row.classList.remove('dragging'));
    row.addEventListener('dragover', e => { e.preventDefault(); e.dataTransfer.dropEffect = 'move'; });
    row.addEventListener('drop', e => {
      e.preventDefault();
      const from = Number(e.dataTransfer.getData('text/plain'));
      if (Number.isInteger(from)) move(from, i);
    });
  }

  // A pull that landed while the Library is open must show up without a
  // reload — the first web sync (2026-09-03) merged the phone's progress
  // into IndexedDB and the page kept saying "Nothing in progress".
  window.addEventListener('aw-sync-done', () => {
    if (location.hash.startsWith('#/library')) Library.render();
  });

  const Library = {
    arranging: false,

    /** The viewer's lists, in the order they chose (My Order by default);
     *  Edit arranges them, and only in My Order, where a move means something. */
    async renderPlaylists() {
      const all = await DB.playlists().catch(() => []);
      const values = SortRules.PLAYLIST.map(o => o[0]);
      const sort = Remembered.get(SortRules.listKey, values, 'myOrder');
      const playlists = SortRules.sortLists(all, sort);
      const canArrange = sort === 'myOrder' && playlists.length > 1;
      if (!canArrange) this.arranging = false;

      const sel = $('library-playlists-sort');
      sel.replaceChildren(...SortRules.PLAYLIST.map(([v, label]) => new Option(label, v)));
      sel.value = sort;
      sel.hidden = playlists.length < 2;
      sel.onchange = () => { Remembered.set(SortRules.listKey, sel.value); this.renderPlaylists(); };
      const edit = $('library-playlists-edit');
      edit.hidden = !canArrange;
      edit.textContent = this.arranging ? 'Done' : 'Edit';
      edit.setAttribute('aria-pressed', String(this.arranging));
      edit.onclick = () => { this.arranging = !this.arranging; this.renderPlaylists(); };

      const host = $('library-playlists');
      const move = async (from, to) => {
        if (to < 0 || to >= playlists.length || from === to) return;
        const ordered = [...playlists];
        ordered.splice(to, 0, ordered.splice(from, 1)[0]);
        await DB.arrangePlaylists(ordered).catch(() => {});
        syncNudge();
        await this.renderPlaylists();
        focusMover(host, to, from < to ? 'down' : 'up');
      };
      host.classList.toggle('arranging', this.arranging);
      host.replaceChildren(...playlists.map((pl, i) => {
        const a = document.createElement('a');
        a.className = 'playlist-card';
        a.href = `#/playlist/${encodeURIComponent(pl.id)}`;
        const t = document.createElement('strong');
        t.textContent = pl.name;
        const n = document.createElement('span');
        n.textContent = titleCount(pl.archiveIDs.length);
        a.append(t, n);
        if (!this.arranging) return a;
        const row = document.createElement('div');
        row.className = 'arrange-row';
        a.draggable = false;
        row.append(a, ...moveButtons(pl.name, i, playlists.length, move));
        dragToMove(row, i, move);
        return row;
      }));
      host.hidden = !playlists.length;
      $('library-playlists-empty').hidden = playlists.length > 0;
    },

    async render() {
      await Data.episodesReady;
      const progress = (await DB.progress())
        .filter(p => p.duration > 0 && p.position > 10 && p.position / p.duration < 0.95)
        .sort((a, b) => b.at - a.at);
      // Episodes aren't index rows — synthesize a card from the saved title.
      const contAlias = await Aliases.rows(progress.map(p => p.id));
      const cont = progress.map(p => Data.byID.get(p.id) || contAlias.get(p.id)
        || [p.id, p.title || p.id, null, '', null]);
      fillGrid($('library-continue'), cont);
      // HOW FAR IN, on every card (the apps' Continue Watching, 2026-09-28/29):
      // a bar and the time left in place of the year.
      [...$('library-continue').children].forEach((a, i) => markProgress(a, progress[i]));
      $('library-continue').hidden = !cont.length;
      $('library-continue-empty').hidden = cont.length > 0;

      const favIDs = (await DB.favorites()).sort((a, b) => b.addedAt - a.addedAt)
        .map(f => f.id);
      const favAlias = await Aliases.rows(favIDs);
      const favs = favIDs.map(id => Data.byID.get(id) || favAlias.get(id))
        .filter(Boolean);
      fillGrid($('library-favs'), favs);
      $('library-favs').hidden = !favs.length;
      $('library-favs-empty').hidden = favs.length > 0;

      await this.renderPlaylists();

      // The complete watch record (Decision 078): everything ever played,
      // newest first — finished or not, resumable or not.
      const all = (await DB.progress()).sort((a, b) => b.at - a.at);
      const histAlias = await Aliases.rows(all.map(p => p.id));
      const hist = all.map(p => Data.byID.get(p.id) || histAlias.get(p.id)
        || [p.id, p.title || p.id, null, '', null]);
      $('library-history').replaceChildren(...hist.map((row, i) => {
        // The id the history holds: a merged-away title DRAWS as its survivor,
        // and removing the survivor's id would leave this record in place.
        const heldID = all[i].id;
        const wrap = document.createElement('div');
        wrap.className = 'hist-item';
        const drop = document.createElement('button');
        drop.type = 'button';
        drop.className = 'hist-remove';
        drop.textContent = '\u00D7';
        drop.setAttribute('aria-label', `Remove ${row[1]} from history`);
        const remove = async () => {
          await DB.removeFromHistory(heldID).catch(() => {});
          wrap.remove();
          const left = $('library-history').children.length;
          $('library-history').hidden = !left;
          $('library-history-empty').hidden = left > 0;
        };
        drop.onclick = () => {
          const q = `Remove “${row[1]}” from history?`;
          if (window.AWTV?.confirm && document.documentElement.classList.contains('tv')) {
            window.AWTV.confirm(q, 'Remove', remove);
            return;
          }
          if (confirm(q)) remove();
        };
        wrap.append(card(row), drop);
        return wrap;
      }));
      $('library-history').hidden = !hist.length;
      $('library-history-empty').hidden = hist.length > 0;
    },
  };

  /* ---------------------------------------------------------------- *
   * Surprise — the serendipity grid (apps' re-rollable tiles)         *
   * ---------------------------------------------------------------- */
  const Surprise = {
    wired: false,
    render() {
      if (!this.wired) {
        this.wired = true;
        $('surprise-reroll').onclick = () => this.deal();
      }
      $('surprise-pd').href = `#/browse?pd=${PublicDomainDay.currentClass()}`;
      this.deal();
    },
    deal() {
      // One tile per major category plus extra popular picks — every tile a
      // designed-art random draw, fresh on every visit/re-roll.
      const byType = {};
      for (const r of Data.rows) {
        if (!Data.isPro(r) || !Data.matchesCategory(r, '') || !Data.rec(r)) continue;   // Random Film never lands on TV or an ad
        (byType[r[3]] ??= []).push(r);
      }
      const picks = [];
      const seen = new Set();
      for (const t of Object.keys(byType)) {
        const pool = byType[t];
        const pick = pool[Math.floor(Math.random() * pool.length)];
        if (pick && !seen.has(pick[0])) { seen.add(pick[0]); picks.push(pick); }
      }
      const pro = Data.rows.filter(r => Data.isPro(r) && Data.matchesCategory(r, '') && Data.rec(r) && !seen.has(r[0]));
      while (picks.length < 12 && pro.length) {
        const pick = pro.splice(Math.floor(Math.random() * pro.length), 1)[0];
        seen.add(pick[0]); picks.push(pick);
      }
      fillGrid($('surprise-grid'), shuffle(picks));
    },
  };

  /* ---------------------------------------------------------------- *
   * Playlist view                                                     *
   * ---------------------------------------------------------------- */
  /* ---------------------------------------------------------------- *
   * A shared playlist — the whole list travels in the link            *
   * ---------------------------------------------------------------- */

  /** Encode/decode a playlist as a URL fragment.
   *
   *  WHY IN THE LINK. This project has no backend and no accounts (Decisions
   *  009 and 028), and privacy.html promises that playlists never leave the
   *  device except through the viewer's OWN cloud. A sharing SERVICE would
   *  undo both. Measured against the live catalog, it is unnecessary: archive
   *  ids are short (median 23 chars), so deflated and base64url'd a 25-title
   *  playlist is ~756 characters and 50 titles ~1,368 — inside the ~2,000 that
   *  chat apps, mail clients and QR codes handle without mangling.
   *
   *  RAW DEFLATE on purpose: every platform here already inflates it — Apple
   *  through the Compression framework (Decision 019) and Android for the .zz
   *  catalog — so the native apps can read this link with code they have.
   */
  const ShareList = {
    LIMIT: 50,                    // titles; beyond this a link starts to break

    async encode(name, ids) {
      const body = new TextEncoder().encode(
        JSON.stringify({ n: String(name || '').slice(0, 80), i: ids }));
      // A television's engine may have no raw deflate (Chromium 85 has none):
      // the uncompressed form every decoder already reads (see decode).
      let cs;
      try { cs = new CompressionStream('deflate-raw'); }
      catch { return '0' + ShareList.b64url(body); }
      const w = cs.writable.getWriter();
      // The writer's promises must be OWNED. Left dangling they reject
      // unhandled when the stream errors — which on a malformed link is a
      // console error in the viewer's browser and, under Node, a crash.
      const wrote = w.write(body).then(() => w.close());
      const buf = new Uint8Array(await new Response(cs.readable).arrayBuffer());
      await wrote;
      return ShareList.b64url(buf);
    },

    /** bytes -> base64url, no padding. */
    b64url(buf) {
      let bin = ''; for (const b of buf) bin += String.fromCharCode(b);
      return btoa(bin).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
    },

    async decode(blob) {
      // A LEADING '0' MEANS UNCOMPRESSED. BrightScript has base64 on
      // roByteArray and no deflate at all, so a Roku can only share if the
      // format allows an uncompressed variant. Every decoder takes both;
      // only encoders choose, and everything that can compress does.
      if (blob.startsWith('0')) return ShareList.parse(ShareList.b64(blob.slice(1)));
      const b64 = blob.replace(/-/g, '+').replace(/_/g, '/');
      const bin = atob(b64 + '==='.slice(0, (4 - b64.length % 4) % 4));
      const bytes = Uint8Array.from(bin, c => c.charCodeAt(0));
      const ds = new DecompressionStream('deflate-raw');
      const w = ds.writable.getWriter();
      // Swallow the writer's own rejection (see encode): the READER below is
      // what reports a bad link, and it reports it as one throw rather than
      // two — one of which nobody is waiting for.
      w.write(bytes).then(() => w.close()).catch(() => {});
      const out = await new Response(ds.readable).arrayBuffer();
      return ShareList.parse(new Uint8Array(out));
    },

    /** base64url -> bytes. */
    b64(s) {
      const t = s.replace(/-/g, '+').replace(/_/g, '/');
      const bin = atob(t + '==='.slice(0, (4 - t.length % 4) % 4));
      return Uint8Array.from(bin, c => c.charCodeAt(0));
    },

    /** The one place the payload shape is enforced, so both variants agree. */
    parse(bytes) {
      const o = JSON.parse(new TextDecoder().decode(bytes));
      if (!o || !Array.isArray(o.i)) throw new Error('not a playlist');
      return { name: String(o.n || 'Shared playlist'), ids: o.i.map(String) };
    },

    /** The share link. the PATH is /list/ and the playlist rides the FRAGMENT: a browser never sends a fragment to a server, so the list stays off ours, while the path is what a native app can match (an Android intent filter cannot see a fragment at all). /list/ is also a real 200 page, and several crawlers decline to preview a 404 — which matters for a link made to be posted. */
    // From the site root, never location.origin: a packaged TV app's origin is
    // file:// ("null"), and the link would open nowhere on the phone.
    url(blob) { return `${new URL('list/', PAGES_ROOT)}#${blob}`; },
  };

  /** Play and Shuffle for a list page (iOS-DESIGN §4.3b). `films` is the page's
   *  [listed id, row] pairs in the order on screen; what is watched is always
   *  this viewer's own. */
  function wireListPlay(films, play, shuffled, failed) {
    const queue = ListPlay.queue(films);
    failed.hidden = true;
    const begin = async (q, at) => {
      failed.hidden = true;
      // A copy: a title that turns out to have no file leaves the queue it is in.
      const plan = { queue: [...q], queueIndex: at, persist: true,
                     list: { heading: 1, stuck: () => { failed.hidden = false; } } };
      if (!await Player.goTo(plan, at, 1)) {
        $('video').pause();
        plan.list.stuck();
      }
    };
    play.hidden = queue.length < 1;
    play.onclick = async () => {
      Player.bless();
      await Watched.refresh();
      begin(queue, ListPlay.startAt(queue, Watched.ids));
    };
    shuffled.hidden = queue.length < 2;
    shuffled.onclick = () => {
      Player.bless();
      begin(shuffle(queue), 0);
    };
  }

  const SharedList = {
    async render(blob) {
      const title = $('list-title'), note = $('list-note'), imp = $('list-import');
      imp.hidden = true;
      $('list-play').hidden = true;
      $('list-shuffle').hidden = true;
      $('list-error').hidden = true;
      let pl;
      try { pl = await ShareList.decode(blob); }
      catch {
        title.textContent = 'Shared playlist';
        note.textContent = '';
        fillGrid($('list-grid'), []);
        $('list-empty').hidden = false;
        return;
      }
      title.textContent = pl.name;
      await Data.episodesReady;
      const alias = await Aliases.rows(pl.ids);
      const films = pl.ids.map(aid => [aid, Data.byID.get(aid) || alias.get(aid)])
        .filter(f => f[1]);
      const rows = films.map(f => f[1]);
      fillGrid($('list-grid'), rows);
      wireListPlay(films, $('list-play'), $('list-shuffle'), $('list-error'));
      $('list-empty').hidden = rows.length > 0;

      // A title in the link that this catalog no longer serves is a fact worth
      // stating rather than a silently shorter list: the sharer sees a
      // different collection from the viewer otherwise.
      const missing = pl.ids.length - rows.length;
      note.textContent = missing > 0
        ? `${rows.length} of ${pl.ids.length} titles — ${missing} `
          + `${missing === 1 ? 'is' : 'are'} no longer in the catalog.`
        : `${rows.length} ${rows.length === 1 ? 'title' : 'titles'}.`;

      // IMPORT is offered only to someone who has somewhere to put it. Signed
      // out, this is a collection to browse and play — which is the whole app
      // signed out, so nothing is being withheld.
      if (!SharedList.signedIn()) return;
      imp.hidden = false;
      imp.textContent = 'Add to my library';
      imp.disabled = false;
      imp.onclick = async () => {
        imp.disabled = true; imp.textContent = 'Adding…';
        try {
          const now = Date.now();
          // createdAt too: Apple's PlaylistEntry requires it, and a list
          // without one sorts as the oldest everywhere.
          await DB.savePlaylistRaw({
            id: (crypto.randomUUID?.() || String(now)),
            name: pl.name, archiveIDs: pl.ids, createdAt: now, modifiedAt: now,
          });
          window.AWDriveSync?.nudge?.();
          window.AWCloudKitSync?.nudge?.();
          imp.textContent = 'Added to your library';
        } catch {
          imp.textContent = 'Could not add it'; imp.disabled = false;
        }
      };
    },

    /** Signed in to EITHER island (Decision 102) — Apple through CloudKit JS,
     *  Google through Drive appData. Either one gives the playlist somewhere to
     *  live beyond this browser. */
    signedIn() {
      return Boolean(window.AWCloudKitSync?.isSignedIn?.()
                  || window.AWDriveSync?.isSignedIn?.());
    },
  };

  const PlaylistView = {
    arranging: false,

    async render(id) {
      const pl = (await DB.playlists().catch(() => [])).find(p => p.id === id);
      // replace, not a new entry: Back from the Library must not return to
      // a list that no longer exists and be sent forward again.
      if (!pl) { location.replace('#/library'); return; }
      await Data.episodesReady;
      $('playlist-title').textContent = pl.name;
      const plAlias = await Aliases.rows(pl.archiveIDs);
      // [the list's own id, the row to draw]: a merged-away id draws as its
      // survivor, and is still removed or moved by the id the list holds.
      const films = pl.archiveIDs.map(aid => [aid, Data.byID.get(aid) || plAlias.get(aid)])
        .filter(f => f[1]);
      const values = SortRules.PLAYLIST.map(o => o[0]);
      const key = SortRules.contentsKey(id);
      let sort = Remembered.get(key, values, 'myOrder');
      // Arranging is My Order by definition: the grid shows the order being made.
      if (this.arranging && sort !== 'myOrder') { sort = 'myOrder'; Remembered.set(key, sort); }
      const shown = SortRules.sortFilms(films, sort, f => f[1]);

      const sel = $('playlist-sort');
      sel.replaceChildren(...SortRules.PLAYLIST.map(([v, label]) => new Option(label, v)));
      sel.value = sort;
      sel.hidden = films.length < 2;
      sel.disabled = this.arranging;
      sel.onchange = () => { Remembered.set(key, sel.value); this.render(id); };
      wireListPlay(shown, $('playlist-play'), $('playlist-shuffle'), $('playlist-error'));
      const edit = $('playlist-edit');
      if (!films.length) this.arranging = false;
      edit.hidden = !films.length;
      edit.textContent = this.arranging ? 'Done' : 'Edit';
      edit.setAttribute('aria-pressed', String(this.arranging));
      edit.onclick = () => { this.arranging = !this.arranging; this.render(id); };

      const grid = $('playlist-grid');
      grid.classList.toggle('arranging', this.arranging);
      if (!this.arranging) {
        fillGrid(grid, shown.map(f => f[1]));
      } else {
        const save = async ids => {
          // A film the catalog no longer serves is not shown, so it cannot be
          // placed; it keeps its place after the rest.
          const seen = new Set(shown.map(f => f[0]));
          await DB.setPlaylistItems(id, ids.concat(pl.archiveIDs.filter(a => !seen.has(a))))
            .catch(() => {});
          syncNudge();
        };
        const ids = shown.map(f => f[0]);
        const move = async (from, to) => {
          if (to < 0 || to >= ids.length || from === to) return;
          const next = [...ids];
          next.splice(to, 0, next.splice(from, 1)[0]);
          await save(next);
          await this.render(id);
          focusMover(grid, to, from < to ? 'down' : 'up');
        };
        grid.replaceChildren(...shown.map(([aid, row], i) => {
          const wrap = document.createElement('div');
          wrap.className = 'arrange-item';
          const c = card(row);
          c.draggable = false;
          const drop = document.createElement('button');
          drop.type = 'button';
          drop.className = 'card-remove';
          drop.textContent = '\u00D7';
          drop.setAttribute('aria-label', `Remove ${row[1]} from the playlist`);
          drop.onclick = async () => {
            await save(ids.filter(x => x !== aid));
            await this.render(id);
          };
          const tools = document.createElement('div');
          tools.className = 'arrange-tools';
          tools.append(...moveButtons(row[1], i, shown.length, move));
          wrap.append(c, drop, tools);
          dragToMove(wrap, i, move);
          return wrap;
        }));
      }
      $('playlist-empty').hidden = films.length > 0;
      $('playlist-rename').onclick = async () => {
        const name = (prompt('Playlist name', pl.name) || '').trim();
        if (!name || name === pl.name) return;
        await DB.renamePlaylist(id, name).catch(() => {});
        syncNudge();
        this.render(id);
      };
      // SHARE. The link carries the playlist itself, so it keeps working for
      // anyone, on any platform, with nothing hosted and nothing about the
      // sharer attached to it.
      const share = $('playlist-share');
      if (share) {
        const tooLong = pl.archiveIDs.length > ShareList.LIMIT;
        share.disabled = tooLong || pl.archiveIDs.length === 0;
        share.textContent = tooLong
          ? `Too long to share (${pl.archiveIDs.length}/${ShareList.LIMIT})` : 'Share';
        share.onclick = async () => {
          share.disabled = true;
          try {
            const url = ShareList.url(await ShareList.encode(pl.name, pl.archiveIDs));
            // A TELEVISION has neither of the routes below: there is no share
            // sheet, and a clipboard the viewer cannot paste out of is not a
            // way to share anything. tv.js draws the link as a QR code the
            // viewer points a phone at — feature-detected, so a phone build
            // behaves exactly as it did.
            if (window.AWTV && window.AWTV.shareQR
                && document.documentElement.classList.contains('tv')) {
              window.AWTV.shareQR(url, pl.name);
              share.textContent = 'Share';
            } else if (navigator.share) {
              try { await navigator.share({ title: pl.name, url }); share.textContent = 'Share'; }
              catch { share.textContent = 'Share'; }      // dismissed, not failed
            } else {
              await navigator.clipboard.writeText(url);
              share.textContent = 'Link copied';
            }
          } catch {
            share.textContent = 'Could not make a link';
          }
          share.disabled = false;
        };
      }
      $('playlist-delete').onclick = async () => {
        // A television gets a TV sheet, not the platform's own modal
        // (tv.js § tvConfirm). Feature-detected, so the phone and desktop
        // keep the native confirm they should have.
        if (window.AWTV?.confirm && document.documentElement.classList.contains('tv')) {
          window.AWTV.confirm(`Delete “${pl.name}”? It is removed from your other devices too.`,
            'Delete Playlist', async () => {
              await DB.deletePlaylist(id).catch(() => {});
              syncNudge();
              location.replace('#/library');
            });
          return;
        }
        if (!confirm(`Delete “${pl.name}”?\n\nIt is removed from your other devices too.`)) return;
        await DB.deletePlaylist(id).catch(() => {});
        syncNudge();
        location.replace('#/library');
      };
    },
  };


  /* ---------------------------------------------------------------- *
   * Party Play — the apps' muted eye-candy lineup                     *
   * ---------------------------------------------------------------- */
  const Party = {
    /** Drawn from the CHANNEL POOLS, not the catalog index: the index has no
     *  downloadURL, and a lineup needs one per entry. The pools already carry
     *  [id, title, runtime, url, contentType] for 15 channels.
     *
     *  Colour is a PREFERENCE, never a filter (Decision 084 measured the
     *  saturation reading as a coin flip near the threshold, so a film must
     *  never be hidden by it). Silent films are dropped because this lineup is
     *  muted — a silent film with the sound off is just a film. */
    async start() {
      const pools = (await ChannelsView.loadPools())?.channels;
      if (!pools?.length) return false;
      const seen = new Set();
      const all = [];
      for (const ch of pools) {
        for (const prog of (ch.programs || [])) {
          const [id, title, , url, type] = prog;
          if (!id || !url || seen.has(id) || type === 'silent-film') continue;
          seen.add(id);
          const row = Data.byID.get(id);
          // Never chosen for the viewer (Decisions 149, 174): a pool file built
          // before a title was flagged must not put it on screen.
          if (row && !Data.rec(row)) continue;
          all.push({ id, title, url, colour: row && row[14] === 'c' });
        }
      }
      if (!all.length) return false;
      const colour = shuffle(all.filter(p => p.colour));
      const rest = shuffle(all.filter(p => !p.colour));
      const queue = [...colour, ...rest].slice(0, 40);
      Player.start({ ...queue[0], queue, queueIndex: 0, persist: false, muted: true,
                     lineup: 'party' });
      return true;
    },

    /** The button's press: held while the pools load, and a failure is said. */
    async press() {
      const button = $('party-start');
      const failed = $('party-error');
      failed.hidden = true;
      button.disabled = true;
      let started = false;
      try {
        started = await this.start();
      } catch (err) {
        console.warn('[party]', err);
      } finally {
        button.disabled = false;
      }
      if (!started) showFailure(failed, "Party Play couldn't load.", () => this.press());
    },
  };

  /* ---------------------------------------------------------------- *
   * Collections — curated Archive collections (PARITY §3)             *
   * ---------------------------------------------------------------- */
  const Collections = {
    meta: null,
    /** The collections' titles and blurbs, or null when they did not arrive
     *  (not cached, so the next visit asks again). */
    async loadMeta() {
      if (this.meta) return this.meta;
      try {
        const r = await fetch(new URL('ArchiveWatch/ArchiveWatch/collection_metadata.json',
                                      PAGES_ROOT), { signal: AbortSignal.timeout(10000) });
        if (!r.ok) throw new Error(String(r.status));
        this.meta = (await r.json()).collections || [];
      } catch { return null; }
      return this.meta;
    },
    failed(which, meta) {
      const e = $(which);
      e.hidden = !!meta;
      if (!meta) showFailure(e, "Collections couldn't load.", () => this.renderList());
      return !meta;
    },
    /** Every member: the index's column 20 holds the places of a title's
     *  collections in `collectionIds`. `Data.collections` is only the first 120. */
    holds(r, id) {
      const at = Data.collectionIds.indexOf(id);
      if (at >= 0 && r.length > 20) return String(r[20] || '').includes(`|${at}|`);
      return (Data.collections[id] || []).includes(r[0]);
    },
    members(id) { return Data.rows.filter(r => this.holds(r, id)); },
    /** A card shows its films (TV-DESIGN §4.9a): three of its posters, the count,
     *  the name and its words. Ten titles or no card. */
    async renderList() {
      const metas = await this.loadMeta();
      const host = $('collections-list');
      if (this.failed('collections-error', metas)) { host.replaceChildren(); return; }
      const counts = new Map();
      for (const r of Data.rows) {
        if (r.length <= 20 || !r[20]) continue;
        for (const at of String(r[20]).split('|')) if (at) counts.set(+at, (counts.get(+at) || 0) + 1);
      }
      const size = id => counts.get(Data.collectionIds.indexOf(id)) || (Data.collections[id] || []).length;
      host.replaceChildren(...metas.filter(m => size(m.id) >= 10).map(m => {
        const a = document.createElement('a');
        a.className = 'coll-card';
        a.href = `#/browse?collection=${encodeURIComponent(m.id)}`;
        a.style.setProperty('--coll-accent', m.accent || '#555');
        const art = document.createElement('div');
        art.className = 'coll-art';
        // Posters before stills: the other sources hold wide pictures too.
        const sheet = r => /image\.tmdb\.org|media-amazon\.com|fanart\.tv/.test(r[4]) ? 0 : 1;
        const three = (Data.collections[m.id] || []).map(id => Data.byID.get(id))
          .filter(r => r && Data.isPro(r) && Data.rec(r) && r[4]).sort((a, b) => sheet(a) - sheet(b)).slice(0, 3);
        for (const row of three) {
          const img = document.createElement('img');
          img.alt = ''; img.loading = 'lazy';
          wireArt(img, [Data.poster(row)], null, () => img.remove(), 160);
          art.append(img);
        }
        const n = document.createElement('em');
        n.textContent = titleCount(size(m.id));
        const t = document.createElement('strong'); t.textContent = m.title;
        const b = document.createElement('span'); b.textContent = m.blurb || '';
        a.append(art, n, t, b);
        return a;
      }));
    },
    /** The old address of a collection's page. */
    renderOne(id) { location.replace(`#/browse?collection=${encodeURIComponent(id)}`); },
  };

  /* ---------------------------------------------------------------- *
   * Cartoon Mode — kid-leaning animation surface (PARITY §5)          *
   * ---------------------------------------------------------------- */
  // --- public domain day ---
  /** Every app's rule (Taxonomy.swift PublicDomainDay, Decision 137): the class that
   *  entered on January 1 is the year 96 before; nothing entered by age from 1998 to
   *  2018, so 1923 is the first. */
  const PublicDomainDay = {
    first: 1923,
    /** The US Pacific year (tools/us_date.py): January 1 has come only when it has come
     *  across the continental US, whatever this device's clock says. */
    currentClass(now) { return new Date((now || new Date()) - 8 * 3600e3).getUTCFullYear() - 96; },
    classes(now) {
      const out = [];
      for (let y = PublicDomainDay.currentClass(now); y >= PublicDomainDay.first; y--) out.push(y);
      return out;
    },
    /** December 26 to January 8 on this device's calendar: Home's row leads. */
    isSeason(now) {
      const d = now || new Date(), m = d.getMonth() + 1, day = d.getDate();
      return (m === 12 && day >= 26) || (m === 1 && day <= 8);
    },
    rowSubtitle(y) { return `Published in ${y}, public domain since January 1`; },
    sentence(y) {
      return `The Class of ${y} — works that entered the U.S. public domain on January 1, ${y + 96}.`;
    },
  };
  // --- end public domain day ---

  // --- cartoon rules ---
  /** Cartoon Mode's rows and its children's rule, every app's (KidsContent.swift,
   *  CartoonMode.kt, Roku's cartoonGroups). A character is matched anywhere in the
   *  title and search text; a theme's words only whole ("car" is in "Oscar"). */
  const CartoonRules = {
    GROUPS: [
      ['Popeye', { any: ['popeye'] }], ['Betty Boop', { any: ['betty boop'] }],
      ['Porky Pig', { any: ['porky'] }], ['Mr. Magoo', { any: ['magoo'] }],
      ['Looney Tunes', { any: ['looney'] }], ['Felix the Cat', { any: ['felix'] }],
      ['Daffy Duck', { any: ['daffy'] }], ['Bosko', { any: ['bosko'] }],
      ['Mighty Mouse', { any: ['mighty mouse'] }], ['Casper', { any: ['casper'] }],
      ['Mickey Mouse', { any: ['mickey mouse'] }], ['Superman', { any: ['superman'] }],
      ['Little Lulu', { any: ['little lulu'] }], ['Gulliver', { any: ['gulliver'] }],
      ['Gerald McBoing-Boing', { any: ['mcboing'] }], ['Bimbo', { any: ['bimbo'] }],
      ['Funny Animals', { words: ['mouse', 'cat', 'dog', 'rabbit', 'bear', 'duck', 'pig', 'fox', 'squirrel'] }],
      ['Sing-Along', { words: ['song', 'music', 'sing', 'musical', 'jazz', 'band', 'melody'] }],
      ['Fairy Tales', { words: ['fairy', 'tale', 'prince', 'princess', 'king', 'queen', 'castle', 'giant', 'witch'] }],
      ['Under the Sea', { words: ['sea', 'ocean', 'fish', 'underwater', 'mermaid', 'whale', 'pirate', 'sailor'] }],
      ['Space & Robots', { words: ['space', 'rocket', 'planet', 'moon', 'robot', 'mars', 'martian', 'future'] }],
      ['Spooky Fun', { words: ['ghost', 'spooky', 'haunted', 'skeleton', 'goblin'] }],
      ['Holidays', { words: ['christmas', 'santa', 'holiday', 'new year', 'easter', 'halloween'] }],
      ['Things That Go', { words: ['car', 'auto', 'airplane', 'plane', 'train', 'truck', 'race'] }],
      ['Big Adventures', { words: ['adventure', 'jungle', 'island', 'treasure', 'explorer', 'safari'] }],
      ['1930s Toons', { decade: 1930 }], ['1940s Toons', { decade: 1940 }], ['1950s Toons', { decade: 1950 }],
    ],
    // Nothing frightening, and none of archive.org's health and sex-education films,
    // which are typed as animation too.
    NEVER: [' horror ', ' war ', ' wars ', ' nightmare', ' death', ' ghost story', ' macabre', ' sex ',
            ' contracept', ' birth control', ' reproduction', ' venereal', ' puberty', ' menstruat'],
    text(r) { return ' ' + `${r[1] || ''} ${r[6] || ''} ${r[13] || ''}`.toLowerCase().replace(/[^a-z]+/g, ' ') + ' '; },
    /** Index rows fit for the page: animation with professional art that may be recommended. */
    pool(rows, pro, rec) {
      return rows.filter(r => r[3] === 'animation' && pro(r) && rec(r))
        .map(r => ({ r, t: CartoonRules.text(r) }))
        .filter(x => !CartoonRules.NEVER.some(w => x.t.includes(w)));
    },
    holds(x, g) {
      if (g.any) return g.any.some(w => x.t.includes(w));
      if (g.words) return g.words.some(w => x.t.includes(` ${w} `) || x.t.includes(` ${w}s `));
      return x.r[2] >= g.decade && x.r[2] < g.decade + 10;
    },
    /** [name, rows]: a character needs three films, a theme or a decade six. */
    shelves(pool) {
      return CartoonRules.GROUPS.map(([name, g]) => [name, pool.filter(x => CartoonRules.holds(x, g)).map(x => x.r), g])
        .filter(([, rows, g]) => rows.length >= (g.any ? 3 : 6)).map(([name, rows]) => [name, rows.slice(0, 20)]);
    },
    /** Play All: mostly color, as on every app (index column 14). */
    lineup(pool, shuffle, n) {
      const old = r => r[2] > 0 && r[2] < 1930;
      const color = shuffle(pool.filter(x => x.r[14] === 'c' || (x.r[14] !== 'b' && !old(x.r))).map(x => x.r));
      const rest = shuffle(pool.filter(x => !(x.r[14] === 'c' || (x.r[14] !== 'b' && !old(x.r)))).map(x => x.r));
      return shuffle(color.concat(rest.slice(0, Math.max(3, Math.floor(color.length * 0.15))))).slice(0, n);
    },
  };
  // --- end cartoon rules ---

  const Cartoons = {
    rendered: false,
    async render() {
      if (this.rendered) return;
      this.rendered = true;
      const pool = CartoonRules.pool(Data.rows, r => Data.isPro(r), r => Data.rec(r));
      // Play All is a lineup like Party Play, with sound: nothing is written to
      // Continue Watching, and each film's file is found as its turn comes.
      $('cartoons-marathon').hidden = !pool.length;
      $('cartoons-marathon').onclick = async () => {
        const queue = CartoonRules.lineup(pool, shuffle, 60).map(r => ({ id: r[0], title: r[1] }));
        for (let i = 0; i < Math.min(queue.length, 6); i++) {
          const url = await Player.urlFor(queue[i].id);
          if (url) {
            Player.start({ ...queue[i], url, queue, queueIndex: i, persist: false, lineup: 'marathon' });
            return;
          }
        }
      };
      const host = $('cartoons-shelves');
      host.replaceChildren(...CartoonRules.shelves(pool).map(([name, rows]) => {
        const sec = document.createElement('section');
        sec.className = 'shelf';
        const h = document.createElement('h2'); h.textContent = name;
        const rail = document.createElement('div'); rail.className = 'shelf-row';
        rail.append(...rows.map(card));
        sec.append(h, rail);
        return sec;
      }));
      if (!pool.length) {
        const p = document.createElement('p');
        p.className = 'muted';
        p.textContent = Categories.hidden.has('animation') ? 'Animation is hidden in About.' : 'No cartoons could be loaded.';
        host.append(p);
      }
    },
  };

  /* ---------------------------------------------------------------- *
   * Channels — the EPG guide (PARITY §5, the apps' date-seeded grid)  *
   *                                                                   *
   * One clock (ORPHANED-FILMS #2): the preset channels' programs     *
   * come from channel-schedule.json, one UTC timeline per channel     *
   * built in the pipeline, so every viewer on every platform is on    *
   * the same film at the same moment; times are drawn in the         *
   * viewer's own zone. User channels are personal and keep the local  *
   * scheduler below. Sticky rail + ruler = the web-native way to pin  *
   * both axes of a TV listing.                                        *
   * ---------------------------------------------------------------- */
  // --- channel rules ---
  const Scheduler = (() => {
    const MASK = (1n << 64n) - 1n;
    function fnv1a(str) {
      let h = 0xcbf29ce484222325n;
      for (const b of new TextEncoder().encode(str)) {
        h ^= BigInt(b);
        h = (h * 0x100000001b3n) & MASK;
      }
      return h;
    }
    function splitMix(seed) {
      let state = seed & MASK;
      return () => {
        state = (state + 0x9e3779b97f4a7c15n) & MASK;
        let z = state;
        z = ((z ^ (z >> 30n)) * 0xbf58476d1ce4e5b9n) & MASK;
        z = ((z ^ (z >> 27n)) * 0x94d049bb133111ebn) & MASK;
        return (z ^ (z >> 31n)) & MASK;
      };
    }
    function dayAnchor(now) {
      const d = new Date(now);
      d.setHours(6, 0, 0, 0);
      if (now < d) d.setDate(d.getDate() - 1);
      return d;
    }
    function runtimeSec(prog) {
      const [, , run, , type] = prog;
      if (run && run > 120) return Math.min(run, 3 * 3600);
      if (type === 'feature-film' || type === 'silent-film') return 90 * 60;
      if (type === 'tv-special' || type === 'documentary') return 50 * 60;
      if (['short-film', 'animation', 'newsreel', 'ephemeral'].includes(type)) return 12 * 60;
      return 3600;
    }
    /** [{prog, start, end}] covering anchor → now+26h, deterministic per day. */
    function schedule(channelID, programs, now) {
      if (!programs.length) return [];
      const anchor = dayAnchor(now);
      const key = `${channelID}${anchor.getFullYear()}-${anchor.getMonth() + 1}-${anchor.getDate()}`;
      const next = splitMix(fnv1a(key));
      const pool = [...programs];
      for (let i = pool.length - 1; i > 0; i--) {
        const j = Number(next() % BigInt(i + 1));
        [pool[i], pool[j]] = [pool[j], pool[i]];
      }
      const slots = [];
      let cursor = anchor.getTime();
      const until = now.getTime() + 26 * 3600e3;
      let i = 0;
      while (cursor < until && slots.length < 2000) {
        const prog = pool[i % pool.length];
        const end = cursor + runtimeSec(prog) * 1000;
        slots.push({ prog, start: cursor, end });
        cursor = end + 120e3;   // 2-minute inter-program buffer
        i++;
      }
      return slots;
    }
    /** A playlist channel (Apple's ChannelScheduler.loop): the programs in
        their order, looping on one clock that started 2026-01-01 UTC and
        packed from the broadcast-day anchor, so a day picks up where the
        last left off. */
    const LOOP_EPOCH = 1767225600e3;
    function loop(programs, now) {
      if (!programs.length) return [];
      const anchor = dayAnchor(now).getTime();
      const lengths = programs.map(p => (runtimeSec(p) + 120) * 1000);
      const cycle = lengths.reduce((a, b) => a + b, 0);
      let into = (anchor - LOOP_EPOCH) % cycle;
      if (into < 0) into += cycle;
      let i = 0;
      while (into >= lengths[i]) { into -= lengths[i]; i = (i + 1) % programs.length; }
      const slots = [];
      let cursor = anchor - into;
      const until = now.getTime() + 26 * 3600e3;
      while (cursor < until && slots.length < 2000) {
        const prog = programs[i];
        const end = cursor + runtimeSec(prog) * 1000;
        slots.push({ prog, start: cursor, end });
        cursor = end + 120e3;
        i = (i + 1) % programs.length;
      }
      return slots;
    }
    /** The published timeline for one channel, as the same slot shape:
        a slot starts where the previous ended plus the file's gap, and
        days run back to back. Only slots that touch [from, until). */
    function published(file, ch, from, until) {
      const slots = [];
      for (const key of Object.keys(ch.days).sort()) {
        const day = ch.days[key];
        let t = day.start * 1000;
        for (const [id, secs] of day.slots) {
          const end = t + secs * 1000;
          const p = file.programs[id];
          if (p && end > from && t < until) {
            slots.push({ prog: [id, p[0], p[1], p[2], p[3]], start: t, end });
          }
          t = end + file.gap * 1000;
        }
      }
      return slots;
    }
    return { schedule, loop, dayAnchor, published };
  })();

  /** The viewer's channel order (Apple's GuideChannel.arranged): the ids the
      order names first, in its order, then every other channel where it
      already stood. Ids are the apps' guide ids ("drama", "user-<id>"). */
  const ChannelOrder = {
    arrange(channels, order) {
      if (!order || !order.length) return channels;
      const rank = new Map();
      order.forEach((id, i) => { if (!rank.has(id)) rank.set(id, i); });
      const named = channels.filter(c => rank.has(c.id))
        .sort((a, b) => rank.get(a.id) - rank.get(b.id));
      return [...named, ...channels.filter(c => !rank.has(c.id))];
    },
    /** The order to store after a move: the guide as the viewer left it, then
        any stored id this device does not show, so a channel only another
        device can draw keeps its place ahead of the unarranged. */
    toStore(shownIDs, prior) {
      const shown = new Set(shownIDs);
      return [...shownIDs, ...(prior || []).filter(id => !shown.has(id))];
    },
  };
  // --- end channel rules ---

  /** Where a synopsis came from, in words a viewer can weigh (Decision 124);
      the same words as the apps'. */
  function synopsisSourceName(source) {
    return { tmdb: 'Synopsis from TMDb', omdb: 'Synopsis from OMDb',
      wikipedia: 'Synopsis from Wikipedia', tvmaze: 'Synopsis from TVmaze',
      'agent-reviewed': 'Synopsis, reviewed' }[(source || '').toLowerCase()]
      || "Uploader's description on archive.org";
  }

  // Web stand-ins for the apps' SF Symbol channel icons.
  const CHANNEL_ICONS = {
    drama: '🎭', comedy: '😄', noir: '🔍', thrill: '⚡', horror: '🌙',
    western: '🤠', scifi: '🚀', silent: '🎞️', cartoon: '🖌️', news: '📰',
    docs: '🌍', tv: '📺', 'tv-comedy': '📺', 'tv-drama': '📺',
    'tv-western': '📺',
  };

  const ChannelsView = {
    data: null,
    built: false,

    schedule: null,

    async loadPools() {
      const get = async name => {
        const r = await fetch(new URL(name, PAGES_ROOT), { signal: AbortSignal.timeout(15000) });
        if (!r.ok) throw new Error(`HTTP ${r.status}`);
        return r.json();
      };
      if (!this.data || !this.schedule) {
        // The pools still carry the commercials; the schedule carries the
        // programs and their times.
        [this.data, this.schedule] = await Promise.all([
          get('channel-pools.json'), get('channel-schedule.json')]);
      }
      return this.data;
    },

    /** One build at a time; a change made while one runs is drawn after it. */
    building: null,
    async render() {
      while (this.building) await this.building;
      if (this.built) return;
      this.building = this.build().finally(() => { this.building = null; });
      return this.building;
    },
    async build() {
      const host = $('epg');
      $('channels-error').hidden = true;
      $('channels-loading').hidden = !!host.children.length;
      try {
        await this.loadPools();
      } catch (err) {
        console.warn('[guide]', err);
        $('channels-loading').hidden = true;
        showFailure($('channels-error'), "The channel guide couldn't load.", () => this.render());
        return;
      }
      $('channels-loading').hidden = true;
      this.built = true;
      const now = new Date();
      const anchor = Scheduler.dayAnchor(now);
      // px per minute — tighter on phones so a feature film isn't two screens
      // wide and shorts stay tappable.
      const PPM = window.innerWidth < 600 ? 3 : 4;
      const totalMin = 26 * 60 + (now.getTime() - anchor.getTime()) / 60e3;
      const stripW = Math.ceil(totalMin * PPM);

      // Ruler: corner + a tick every 30 min from the anchor.
      const ruler = document.createElement('div');
      ruler.className = 'epg-ruler';
      const corner = document.createElement('div');
      corner.className = 'epg-corner';
      ruler.append(corner);
      const ticksHost = document.createElement('div');
      ticksHost.className = 'epg-strip';
      ticksHost.style.width = `${stripW}px`;
      const fmt = t => new Date(t).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' });
      for (let m = 0; m < totalMin; m += 30) {
        const tick = document.createElement('span');
        tick.className = 'epg-tick';
        tick.style.left = `${m * PPM}px`;
        tick.textContent = fmt(anchor.getTime() + m * 60e3);
        ticksHost.append(tick);
      }
      ruler.append(ticksHost);
      host.replaceChildren(ruler);

      // User channels first (type/era filters over the index — the web can't
      // filter by genre; the create form says so). Program entries resolve
      // their playback URLs lazily at tune time via the detail shards. A
      // playlist channel plays the viewer's own choices in their order, with
      // no recommendation filter.
      const userChannels = await DB.userChannels().catch(() => []);
      const playlists = await DB.playlists().catch(() => []);
      const userGuide = await Promise.all(userChannels.map(async uc => {
        const base = { id: `user-${uc.id}`, title: uc.name, accent: '#0047FF', user: true };
        if (uc.playlistID) {
          const pl = playlists.find(p => p.id === uc.playlistID);
          return { ...base, playlist: true,
                   programs: pl ? await this.playlistPrograms(pl.archiveIDs) : [] };
        }
        return { ...base, programs: this.matching(uc.type, uc.decade)
          .slice(0, 150)
          .map(r => [r[0], r[1], null, null, r[3]]) };
      }));
      const order = (await DB.channelOrder().catch(() => null))?.ids || [];
      const playsSomething = c => c.programs.length >= (c.playlist ? 1 : this.FEWEST);
      // Saved, but with nothing to play: listed in Arrange so it can be deleted.
      this.empty = userGuide.filter(c => !playsSomething(c));
      const guideChannels = ChannelOrder.arrange([
        ...userGuide.filter(playsSomething),
        ...this.schedule.channels,
      ], order);
      const tv = document.documentElement.classList.contains('tv');
      const hint = document.getElementById('channels-hint');
      if (hint) {
        const mine = guideChannels.some(c => c.user);
        // On a television only: elsewhere a channel's own delete button shows it.
        hint.textContent = mine ? "Select a channel's name to move or delete it."
                                : "Select a channel's name to move it.";
        hint.hidden = !tv;
      }
      const until = now.getTime() + 26 * 3600e3;
      this.guide = [];
      let published = 0;
      for (const ch of guideChannels) {
        const slots = ch.playlist ? Scheduler.loop(ch.programs, now)
          : ch.user ? Scheduler.schedule(ch.id, ch.programs, now)
          : Scheduler.published(this.schedule, ch, anchor.getTime(), until);
        if (!slots.length) { if (ch.user) this.empty.push(ch); continue; }
        if (!ch.user) published++;
        this.guide.push({ ch, slots });
        const row = document.createElement('div');
        row.className = 'epg-row';
        const rail = document.createElement('div');
        rail.className = 'epg-rail';
        rail.style.setProperty('--ch-accent', ch.accent);
        const dot = document.createElement('span');
        dot.className = 'epg-dot';
        dot.textContent = ch.user ? '📡' : (CHANNEL_ICONS[ch.id] || '📺');
        const name = document.createElement('span');
        name.textContent = ch.title;
        rail.append(dot, name);
        rail.dataset.ch = ch.id;
        if (tv && window.AWTV?.choose) {
          // A remote has no drag: a channel's options move it (TV-DESIGN §4.6e).
          rail.tabIndex = 0;
          rail.onclick = () => this.channelOptions(ch);
        } else if (ch.user) {
          // Its own button: a click on the channel's name did this, and no key could.
          const remove = document.createElement('button');
          remove.type = 'button';
          remove.className = 'epg-delete';
          remove.textContent = '×';
          remove.setAttribute('aria-label', `Delete channel ${ch.title}`);
          remove.onclick = async () => {
            if (!confirm(`Delete the channel “${ch.title}”?`)) return;
            await DB.deleteUserChannel(ch.id.slice(5)).catch(() => {});
            syncNudge();
            this.built = false;
            this.render();
          };
          rail.append(remove);
        }
        const strip = document.createElement('div');
        strip.className = 'epg-strip';
        strip.style.width = `${stripW}px`;
        for (const slot of slots) {
          // A program already running at the guide's first hour is drawn
          // from that hour; its time label still says when it began.
          const from = Math.max(slot.start, anchor.getTime());
          const left = (from - anchor.getTime()) / 60e3 * PPM;
          const width = Math.max(16, (slot.end - from) / 60e3 * PPM - 3);
          const b = document.createElement('button');
          b.className = 'epg-block';
          b.title = slot.prog[1];   // tooltip carries the title for tiny blocks
          if (slot.start <= now.getTime() && slot.end > now.getTime()) {
            b.classList.add('airing');
            b.style.setProperty('--ch-accent', ch.accent);
          } else if (slot.end <= now.getTime()) {
            b.classList.add('past');   // already aired — recede, don't shout
          }
          if (width < 52) b.classList.add('tiny');   // no readable room: art only
          b.style.left = `${left}px`;
          b.style.width = `${width}px`;
          const t = document.createElement('span');
          t.className = 'epg-bt';
          t.textContent = slot.prog[1];
          const when = document.createElement('span');
          when.className = 'epg-bw';
          when.textContent = fmt(slot.start);
          b.append(t, when);
          b.onclick = () => this.tune(ch, slots, slot);
          strip.append(b);
        }
        row.append(rail, strip);
        host.append(row);
      }
      // The published file covers a few days. Past them (a copy kept from the
      // last visit, a clock that is wrong) it was a ruler with nothing under it.
      if (!published) {
        this.schedule = null;
        this.built = false;
        showFailure($('channels-error'), 'The channel guide is out of date.', () => this.render());
        if (!this.guide.length) { host.replaceChildren(); if (hint) hint.hidden = true; return; }
      }
      // The red now-line, then scroll the viewport to ~30 min before now.
      const nowX = (now.getTime() - anchor.getTime()) / 60e3 * PPM;
      const line = document.createElement('div');
      line.className = 'epg-now';
      line.style.left = `calc(var(--epg-rail-w) + ${nowX}px)`;
      host.append(line);
      $('channels-arrange').disabled = false;
      // The guide can render while its view is still hidden, and a scroll
      // written to a box with no size is dropped (measured: 1 run in 3 opened
      // at 6 AM). Wait for the box to have a width.
      const toNow = () => { host.scrollLeft = Math.max(0, nowX - 30 * PPM); };
      requestAnimationFrame(() => {
        if (host.clientWidth) { toNow(); return; }
        if (typeof ResizeObserver === 'undefined') { setTimeout(toNow, 300); return; }
        const ro = new ResizeObserver(() => {
          if (host.clientWidth) { ro.disconnect(); toNow(); }
        });
        ro.observe(host);
      });
    },

    FEWEST: 5,           // a channel of titles needs this many
    matching(type, decade) {
      return Data.rows.filter(r => (!type || r[3] === type) &&
        (!decade || (r[2] && Math.floor(r[2] / 10) * 10 === decade)));
    },
    /** The types and decades that make a channel together, with how many. */
    choices(type, decade) {
      const types = CHANNEL_TYPES
        .map(t => ({ value: t, label: typeName(t), n: this.matching(t, decade).length }))
        .filter(o => o.n >= this.FEWEST);
      const n = new Map();
      for (const r of this.matching(type, null)) {
        const d = r[2] && Math.floor(r[2] / 10) * 10;
        if (d >= 1890 && d <= 2020) n.set(d, (n.get(d) || 0) + 1);
      }
      const decades = [...n].filter(([, c]) => c >= this.FEWEST).sort((a, b) => a[0] - b[0])
        .map(([d, c]) => ({ value: d, label: `${d}s`, n: c }));
      return { types, decades };
    },

    /** Tune in: lineup from the tapped slot, commercials woven, join live
        slots in progress. Channel playback never persists resume progress
        (the apps' rule). */
    async tune(ch, slots, slot) {
      const idx = slots.indexOf(slot);
      const lineup = slots.slice(idx);
      // Vintage commercials between programmes are half the pleasure of a
      // channel and an interruption to some viewers, so it is a preference —
      // parity with the tvOS/iOS toggle. Default ON, which is what a channel
      // IS; the switch lives in Library → Preferences.
      const ads = Prefs.commercials ? shuffle(this.data.commercials || []) : [];
      const queue = [];
      lineup.forEach((s, i) => {
        queue.push({ id: s.prog[0], title: `${s.prog[1]} · ${ch.title}`, url: s.prog[3] });
        if (ads.length && i < lineup.length - 1) {
          const ad = ads[i % ads.length];
          queue.push({ id: ad[0], title: `${ad[1]} · Commercial break`, url: ad[3] });
        }
      });
      // User-channel entries carry no baked URL — resolve the first few from
      // the detail shards (shared shard fetches are cached); unplayable items
      // drop out of the queue.
      const unresolved = queue.filter(q => !q.url).slice(0, 12);
      if (unresolved.length) {
        await Promise.all(unresolved.map(async q => {
          const det = await Details.get(q.id).catch(() => null);
          q.url = det?.downloadURL ? Versions.preferred(q.id, det.downloadURL) : null;
        }));
      }
      const playable = queue.filter(q => q.url);
      if (!playable.length) return;
      const now = Date.now();
      const startAt = (slot.start <= now && slot.end > now && playable[0].id === slot.prog[0])
        ? Math.max(0, (now - slot.start) / 1000) : 0;
      Player.start({ ...playable[0], queue: playable, queueIndex: 0, startAt, persist: false,
                     lineup: 'channel', channel: ch.id });
    },

    /** Channel up/down from inside the player (TV-DESIGN §5.2a, §7.7): the
        row above or below in the guide, joined at the current second. */
    surf(delta) {
      const guide = this.guide || [];
      const at = guide.findIndex(g => g.ch.id === Player.ctx?.channel);
      if (at < 0 || guide.length < 2) return false;
      const { ch, slots } = guide[(at + delta + guide.length) % guide.length];
      const now = Date.now();
      const slot = slots.find(s => s.start <= now && s.end > now) || slots[0];
      Player.persist();
      this.tune(ch, slots, slot);
      return true;
    },

    /** A playlist's playable titles in its order, each with its runtime so
        the loop keeps the apps' clock. */
    async playlistPrograms(archiveIDs) {
      await Data.episodesReady;
      const progs = await Promise.all((archiveIDs || []).slice(0, 300).map(async id => {
        const row = Data.byID.get(id);
        if (!row || row[3] === 'tv-series') return null;
        const det = await Details.get(id).catch(() => null);
        if (!det?.downloadURL) return null;
        return [id, row[1], det.runtimeSeconds || null,
                Versions.preferred(id, det.downloadURL), row[3]];
      }));
      return progs.filter(Boolean);
    },

    /** Stores the guide with one channel moved; `to` is its new index. */
    async moveChannel(id, to) {
      const ids = (this.guide || []).map(g => g.ch.id);
      const from = ids.indexOf(id);
      if (from < 0 || to < 0 || to >= ids.length || from === to) return false;
      ids.splice(to, 0, ids.splice(from, 1)[0]);
      const prior = (await DB.channelOrder().catch(() => null))?.ids;
      await DB.saveChannelOrder(ChannelOrder.toStore(ids, prior)).catch(() => {});
      syncNudge();
      this.built = false;
      await this.render();
      return true;
    },

    /** A channel's options on a television: Move to top / up / down, and
        Delete for a channel the viewer made. */
    channelOptions(ch) {
      const at = (this.guide || []).findIndex(g => g.ch.id === ch.id);
      const n = (this.guide || []).length;
      const choices = [];
      if (at > 0) choices.push(['top', 'Move to top'], ['up', 'Move up']);
      if (at >= 0 && at < n - 1) choices.push(['down', 'Move down']);
      if (ch.user) choices.push(['delete', 'Delete channel']);
      if (!choices.length) return;
      window.AWTV.choose(ch.title, choices, async pick => {
        if (pick === 'delete') {
          window.AWTV.confirm(`Delete the channel “${ch.title}”?`, 'Delete', async () => {
            await DB.deleteUserChannel(ch.id.slice(5)).catch(() => {});
            syncNudge();
            this.built = false;
            this.render();
          });
          return;
        }
        const to = pick === 'top' ? 0 : pick === 'up' ? at - 1 : at + 1;
        await this.moveChannel(ch.id, to);
        // Focus follows the channel to its new row, so a second press moves it again.
        const rail = [...document.querySelectorAll('#epg .epg-rail')]
          .find(r => r.dataset.ch === ch.id);
        if (rail) window.AWTV.focus ? window.AWTV.focus(rail) : rail.focus();
      });
    },

    /** Arrange channels: Move up / Move down per channel (a keyboard, a
        touch screen), and drag where a pointer offers it. */
    arrangeDialog() {
      const dlg = $('channelorder');
      const host = $('channelorder-list');
      const idle = () => (this.empty || []).map(ch => {
        const row = document.createElement('div');
        row.className = 'arrange-row';
        const name = document.createElement('span');
        name.className = 'channel-order-name';
        name.textContent = `${ch.title} (nothing to play)`;
        const remove = document.createElement('button');
        remove.type = 'button';
        remove.className = 'btn-ghost';
        remove.textContent = 'Delete';
        remove.setAttribute('aria-label', `Delete channel ${ch.title}`);
        remove.onclick = async () => {
          await DB.deleteUserChannel(ch.id.slice(5)).catch(() => {});
          syncNudge();
          this.built = false;
          await this.render();
          draw();
        };
        row.append(name, remove);
        return row;
      });
      const draw = () => {
        const chans = (this.guide || []).map(g => g.ch);
        const move = async (from, to) => {
          if (!(await this.moveChannel(chans[from].id, to))) return;
          draw();
          focusMover(host, to, from < to ? 'down' : 'up');
        };
        host.replaceChildren(...chans.map((ch, i) => {
          const row = document.createElement('div');
          row.className = 'arrange-row';
          const name = document.createElement('span');
          name.className = 'channel-order-name';
          name.textContent = ch.title;
          row.append(name, ...moveButtons(ch.title, i, chans.length, move));
          dragToMove(row, i, move);
          return row;
        }), ...idle());
      };
      $('channelorder-done').onclick = () => dlg.close();
      draw();
      dlg.showModal();
    },

    /** Create a channel: it plays a playlist, or the titles that match a
        type and a decade (the web index has no genre; the apps' genre
        channels stay preset-only here). Only choices that make a channel are
        offered. */
    async createDialog() {
      // A playlist with nothing a channel can play is not offered.
      const playlists = SortRules.inMyOrder(await DB.playlists().catch(() => []))
        .filter(p => (p.archiveIDs || []).some(id => {
          const row = Data.byID.get(id);
          return row && row[3] !== 'tv-series';
        }));
      const save = async ({ type = null, decade = null, playlistID = null, name }) => {
        const id = Date.now().toString(36);
        await DB.saveUserChannel({
          id, name: (name || '').trim() || 'My Channel',
          type: type || null, decade: decade || null,
          ...(playlistID ? { playlistID } : {}), createdAt: Date.now(),
        }).catch(() => {});
        syncNudge();
        this.built = false;
        await this.render();
        const made = [...document.querySelectorAll('#epg .epg-rail')]
          .find(r => r.dataset.ch === `user-${id}`);
        made?.scrollIntoView({ block: 'nearest' });
      };
      const autoName = (type, decade) =>
        [decade ? `${decade}s` : '', type ? typeName(type) : ''].filter(Boolean).join(' ')
        || 'My Channel';
      // A TV chooses from lists (tv.js); a form is the web's.
      if (window.AWTV?.newChannel && document.documentElement.classList.contains('tv')) {
        window.AWTV.newChannel((type, decade, playlistID) => {
          const pl = playlistID && playlists.find(p => p.id === playlistID);
          save(pl ? { playlistID, name: pl.name } : { type, decade, name: autoName(type, decade) });
        }, playlists.map(p => [p.id, p.name]), (type, decade) => this.choices(type, decade));
        return;
      }
      const dlg = $('channelnew');
      const source = $('channelnew-source'), type = $('channelnew-type');
      const decade = $('channelnew-decade'), name = $('channelnew-name');
      const create = $('channelnew-create');
      source.replaceChildren(new Option('Titles that match', ''),
        ...playlists.map(p => new Option(p.name, p.id)));
      source.value = ''; name.value = '';
      const fill = (sel, any, list, value) => {
        sel.replaceChildren(new Option(any, ''),
          ...list.map(o => new Option(`${o.label} (${o.n.toLocaleString()})`, o.value)));
        sel.value = list.some(o => String(o.value) === value) ? value : '';
      };
      // Each list is narrowed by the other's choice.
      const lists = (t, d) => {
        const { types, decades } = this.choices(t, Number(d) || null);
        fill(type, 'All types', types, t);
        fill(decade, 'All decades', decades, d);
      };
      lists('', '');
      let named = false;
      const update = () => {
        lists(type.value, decade.value);
        const pl = playlists.find(p => p.id === source.value);
        $('channelnew-filters').hidden = !!pl;
        if (!named) name.value = pl ? pl.name : autoName(type.value, Number(decade.value));
        const ok = !!pl || !!type.value || !!decade.value;
        create.disabled = !ok;
        $('channelnew-refusal').hidden = ok;
      };
      source.onchange = type.onchange = decade.onchange = update;
      name.oninput = () => { named = !!name.value.trim(); };
      update();
      create.onclick = async () => {
        const pl = playlists.find(p => p.id === source.value);
        dlg.close();
        await save(pl ? { playlistID: pl.id, name: name.value || pl.name }
          : { type: type.value, decade: Number(decade.value) || null,
              name: name.value || autoName(type.value, Number(decade.value)) });
      };
      $('channelnew-cancel').onclick = () => dlg.close();
      dlg.showModal();
    },
  };

  /* ---------------------------------------------------------------- *
   * Detail + player                                                   *
   * ---------------------------------------------------------------- */
  const Item = {
    current: null,

    async render(id) {
      if (!id) { location.hash = '#/'; return; }
      if (id.startsWith('series:')) {   // shared/old links to a series card
        location.replace(`#/series/${encodeURIComponent(id.slice(7))}`);
        return;
      }
      if (!Data.byID.get(id)) await Data.episodesReady;
      if (!Data.byID.get(id)) {
        // A shared or saved link to a copy the build merged away: send it to
        // the card that replaced it, so playback and Details resolve too.
        const survivor = await Aliases.survivor(id);
        if (survivor) {
          location.replace(`#/item/${encodeURIComponent(survivor)}`);
          return;
        }
        // Not served at all — hidden by the rights audit, or never here. This
        // page drew it from archive.org and played it; it now says what it is.
        location.replace(`#/details/${encodeURIComponent(id)}`);
        return;
      }
      const row = Data.byID.get(id);
      this.current = { id, row, summary: null, detail: null };

      $('item-title').textContent = row[1];
      // The kind lives in the eyebrow above, so the meta line never repeats it
      // (the same correction the Android TV Detail took, TV-DESIGN §4.8).
      $('item-meta').textContent = [row[2]].filter(Boolean).join(' · ');
      wireArt($('item-poster'), [Data.poster(row), API.thumbnailURL(id)]);

      // Category eyebrow + ambient wash. The eyebrow carries the Decision 013
      // SEMANTIC accent (content meaning, never chrome); the wash prefers a
      // real backdrop and falls back to the poster, which is what every native
      // Detail does. It is set as a background-image so the blur can crop it
      // freely -- the POSTER beside it is still never reshaped (Decision 097).
      const ctype = Data.searchOnly?.[id] || row[3];
      const eyebrow = $('item-eyebrow');
      if (eyebrow) {
        const label = TYPE_LABELS[ctype] || '';
        eyebrow.textContent = label;
        eyebrow.hidden = !label;
        eyebrow.style.color = TYPE_ACCENTS[ctype] || 'var(--color-primary)';
      }
      const ambient = $('item-ambient');
      if (ambient) {
        const art = row[7] || Data.poster(row);
        if (art) {
          // A wash is blurred to 34px, so it needs no detail: ask for a small
          // rendition rather than the hero-sized one the index carries.
          const pre = new Image();
          pre.onload = () => {
            ambient.style.backgroundImage = `url("${pre.src}")`;
            ambient.classList.add('on');
          };
          pre.src = tmdbAtWidth(art, 320);
        } else {
          ambient.classList.remove('on');
          ambient.style.backgroundImage = '';
        }
      }

      // Episode item (Decision 045): a link back to the full series.
      const epMeta = Data.episodeMeta.get(id);
      let epLink = document.getElementById('item-series');
      if (!epLink) {
        epLink = document.createElement('a');
        epLink.id = 'item-series';
        epLink.className = 'item-series-link';
        $('item-meta').after(epLink);
      }
      epLink.hidden = !epMeta;
      if (epMeta) {
        epLink.textContent = `Part of ${epMeta.series || 'the series'}`;
        epLink.href = `#/series/${encodeURIComponent(epMeta.slug)}`;
      }
      $('item-desc').textContent = '';
      $('item-aka').textContent = '';
      $('item-aka').hidden = true;
      $('item-tagline').textContent = '';
      $('item-tagline').hidden = true;
      $('item-facts').replaceChildren();
      $('item-facts').hidden = true;
      $('item-cast').replaceChildren();
      $('item-cast').hidden = true;
      $('item-community').replaceChildren();
      $('item-community').hidden = true;
      $('item-error').hidden = true;
      $('item-play').disabled = true;
      $('item-play').textContent = '▶ Play';
      // RESUME SAYS SO, and how long is left (the apps' and Roku's label).
      DB.progressFor(id).then(p => {
        if (this.current.id !== id || !p) return;
        if (p.duration > 0 && p.position > 10 && p.position / p.duration < 0.95) {
          $('item-play').textContent = `▶ Resume · ${leftLabel(p)}`;
        }
      }).catch(() => {});

      // Storage can be unavailable (private browsing) — never let it take
      // down the whole detail render.
      const fav = await DB.isFavorite(id).catch(() => false);
      this.favUI(fav);
      $('item-fav').onclick = async () =>
        this.favUI(await DB.toggleFavorite(id).catch(() => false));
      $('item-share').onclick = () => this.shareMenu(row);
      $('item-playlist').onclick = () => this.playlistMenu(id);
      $('item-report').href = filmProblemURL(id, 'Web');
      $('item-report').onclick = e => {
        if (!(window.AWTV?.shareQR && document.documentElement.classList.contains('tv'))) return;
        e.preventDefault();
        window.AWTV.shareQR(filmProblemURL(id, 'TV'), 'Something wrong with this film?', 'form');
      };
      $('item-version').hidden = true;
      $('item-version').closest('.detail-actions').classList.remove('has-version');
      $('item-scenes').hidden = true;
      $('item-scenes-row').replaceChildren();
      this.related(row);
      $('item-play').onclick = async () => {
        const d = this.current.detail;
        if (d?.downloadURL) {
          const url = Versions.preferred(id, d.downloadURL);
          // An episode plays on into the rest of its season (the series
          // page's binge), not as a film that ends alone.
          const q = epMeta ? await this.seasonQueue(id, epMeta.slug) : null;
          if (this.current.id !== id) return;
          Player.start({ id, title: row[1], url, ...(q || {}) });
        } else {
          Player.play(this.current);
        }
      };

      // The catalog's own record first (synopsis, cast, the build-time picked
      // downloadURL) — instant, and immune to archive.org metadata-API hangs.
      const det = await Details.get(id);
      if (this.current.id !== id) return;     // navigated away mid-fetch
      if (det) {
        this.current.detail = det;
        if (det.related) this.related(row, det.related);
        this.scenes(id, row, det);
        const meta = [
          row[2] && String(row[2]),
          det.runtimeSeconds && `${Math.round(det.runtimeSeconds / 60)} min`,
          // Genres in place of the kind the eyebrow already states. TMDb
          // carries lowercase descriptor tags ("comedy drama") beside real
          // Title-Case genres; only the latter say something the eyebrow does
          // not, so the lowercase ones are dropped rather than Title-Cased.
          ...metaGenres(det.genres),
          det.director && `Dir. ${det.director}`,
          ratingLine(row[10] != null ? row[10] / 10 : null),
        ].filter(Boolean).join(' · ');
        if (meta) $('item-meta').textContent = meta;
        // "Also known as" (Decision 100) — shown only when the film's primary
        // title genuinely differs from the Archive uploader's, which is the
        // case that reads as a wrong match.
        const aka = alsoKnownAs(row[1], det.canonicalTitle);
        if (aka) {
          $('item-aka').textContent = `Also known as ${aka}`;
          $('item-aka').hidden = false;
        }
        if (det.tagline) {
          $('item-tagline').textContent = det.tagline;
          $('item-tagline').hidden = false;
        }
        if (det.synopsis) $('item-desc').textContent = det.synopsis;
        // Provenance under every synopsis (2026-09-16): the owner found
        // uploader notes and reviews standing in for plots, and a viewer
        // could not tell. Every source is named; "archive" is the uploader.
        if (det.synopsis) {
          $('item-desc-source').textContent = synopsisSourceName(det.synopsisSource);
          $('item-desc-source').hidden = false;
        }
        this.factsRow(det);
        this.castRow(det);
        this.communityRow(det);
        if (det.downloadURL) {
          $('item-play').disabled = false;
          this.versionButton(id);
          return;                              // playable — done
        }
      }
      // A bundle episode's item holds the whole series: its metadata would
      // play some other episode.
      if (id.includes('@')) {
        this.fail('No playable video file for this episode.');
        return;
      }
      // Fallback (item not in the shards yet, or no baked URL): resolve via
      // the metadata API, bounded so a hung response can't strand the page.
      try {
        const meta = await Meta.get(id, { timeoutMs: 12000 });
        const s = API.summarize(meta);
        if (this.current.id !== id) return;
        this.current.summary = s;
        if (!$('item-desc').textContent) {
          $('item-desc').textContent = stripHTML(s.description).slice(0, 1200);
        }
        if (s.videoFile) {
          $('item-play').disabled = false;
        } else if (!det?.downloadURL) {
          this.fail('No playable video file on this item.');
        }
      } catch (err) {
        if (det) return;                       // shard gave us a page; good enough
        this.fail(`Couldn't reach archive.org for this title (${err.message}). ` +
                  'Playback and synopsis are unavailable right now.');
      }
    },

    /** {queue, queueIndex} for an episode's season, or null. */
    async seasonQueue(id, slug) {
      try {
        const r = await fetch(new URL(`series/${encodeURIComponent(slug)}.json`, PAGES_ROOT),
          { signal: AbortSignal.timeout(10000) });
        if (!r.ok) return null;
        return episodeQueue(await r.json(), id, Versions.preferred.bind(Versions));
      } catch { return null; }
    },

    /** Cast & crew bubbles (the iOS CastRow's web twin): TMDb w185 photos,
        initial-letter fallback, director leads the row. */
    castRow(det) {
      const host = $('item-cast');
      const people = [];
      if (det.director) people.push({ name: det.director, role: 'Director', profilePath: det.directorProfilePath || null });
      // A director who is also in the cast stands once, as the director.
      for (const c of det.cast || []) if (c.name !== det.director) people.push(c);
      host.replaceChildren(...people.slice(0, 10).map(p => {
        // A cast bubble LINKS to a search for that name. Search resolves a
        // person through people.json, so "cast -> filmography" needs no route
        // of its own -- one mechanism, and it degrades to a title search if
        // the sidecar cannot be fetched.
        const fig = document.createElement('a');
        fig.href = `#/search?q=${encodeURIComponent(p.name)}`;
        fig.className = 'person';
        if (p.profilePath) {
          const img = document.createElement('img');
          img.loading = 'lazy'; img.alt = '';
          img.src = p.profilePath.startsWith('http')
            ? p.profilePath
            : `https://image.tmdb.org/t/p/w185${p.profilePath}`;
          img.onerror = () => fig.replaceChild(this.initial(p.name), img);
          fig.append(img);
        } else {
          fig.append(this.initial(p.name));
        }
        const cap = document.createElement('figcaption');
        cap.textContent = p.name;
        if (p.role) {
          const r = document.createElement('span');
          r.textContent = p.role;
          cap.append(r);
        }
        fig.append(cap);
        return fig;
      }));
      host.hidden = !people.length;
    },

    initial(name) {
      const d = document.createElement('div');
      d.className = 'person-initial';
      d.textContent = (name || '?').trim()[0].toUpperCase();
      return d;
    },

    /** Rich-metadata facts (Decision 046): writer / studios / franchise / awards
        and the lesser crew, surfaced only when present. Studios + franchise link
        into Browse so a fact becomes a door to more of the same. */
    factsRow(det) {
      const dl = $('item-facts');
      dl.replaceChildren();
      const addText = (label, value) => {
        if (!value) return;
        const dt = document.createElement('dt'); dt.textContent = label;
        const dd = document.createElement('dd'); dd.textContent = value;
        dl.append(dt, dd);
      };
      const addLinks = (label, values, href) => {
        const list = (values || []).filter(Boolean);
        if (!list.length) return;
        const dt = document.createElement('dt'); dt.textContent = label;
        const dd = document.createElement('dd');
        list.forEach((v, i) => {
          if (i) dd.append(', ');
          const a = document.createElement('a');
          a.href = href(v); a.textContent = v;
          dd.append(a);
        });
        dl.append(dt, dd);
      };
      addText('Writer', det.writer);
      addText('Composer', det.composer);
      addText('Cinematography', det.cinematographer);
      addLinks('Studio', det.studios,
        v => `#/browse?studio=${encodeURIComponent(v.toLowerCase())}`);
      if (det.franchise) {
        addLinks('Series', [det.franchise],
          v => `#/search?q=${encodeURIComponent(v)}`);
      }
      addText('Original title', det.originalTitle);
      addText('Awards', det.awards);
      dl.hidden = !dl.children.length;
    },

    /** archive.org community stats + pipeline-filtered reviews (P2). The reviews
        are already filtered upstream (comment_fit.py) to genuine reviews of the
        title — never file-quality or inappropriate comments. */
    communityRow(det) {
      const host = $('item-community');
      const c = det && det.community;
      if (!c) { host.hidden = true; return; }
      host.replaceChildren();
      const compact = n => n >= 1e6 ? (n / 1e6).toFixed(1) + 'M'
        : n >= 1e3 ? (n / 1e3).toFixed(1) + 'K' : String(n);
      const stats = [];
      if (c.r) stats.push(`★ ${c.r.toFixed(1)}`);
      if (c.v) stats.push(`▶ ${compact(c.v)} views`);
      if (c.f) stats.push(`♥ ${compact(c.f)} favorites`);
      if (stats.length) {
        const p = document.createElement('p');
        p.className = 'muted community-stats';
        p.textContent = stats.join('   ');
        host.append(p);
      }
      const reviews = c.rv || [];
      if (reviews.length) {
        const h = document.createElement('h2');
        h.textContent = 'From archive.org viewers';
        host.append(h);
        for (const [stars, title, body, reviewer, date] of reviews.slice(0, 6)) {
          const card = document.createElement('div');
          card.className = 'review-card';
          const head = [stars ? '★'.repeat(stars) : '', title || ''].filter(Boolean).join('  ');
          if (head) {
            const t = document.createElement('p');
            t.className = 'review-head';
            t.textContent = head;
            card.append(t);
          }
          if (body) {
            const b = document.createElement('p');
            b.className = 'review-body';
            b.textContent = body;
            card.append(b);
          }
          const m = document.createElement('p');
          m.className = 'review-meta muted';
          m.textContent = (reviewer || 'Archive viewer') + (date ? ` · ${date}` : '');
          card.append(m);
          host.append(card);
        }
      }
      host.hidden = !host.children.length;
    },

    /** The share menu (§4.6): one Share button opens a small dialog with
        every outbound action — system share/copy, open-in-app (mobile),
        archive.org — so the action row stays Play · ♡ · Share. */
    shareMenu(row) {
      // A TELEVISION hands a link to a phone as a code: no share sheet, no
      // clipboard to paste out of, no browser to open archive.org in (the
      // playlist rule, applied to a film — TV-DESIGN §1.3).
      if (window.AWTV?.shareQR && document.documentElement.classList.contains('tv')) {
        window.AWTV.shareQR(`${PAGES_ROOT}item/${encodeURIComponent(row[0])}`, row[1], 'film');
        return;
      }
      const dlg = $('sharemenu');
      $('sharemenu-app').hidden = !(Platform.iOS || Platform.android);
      $('sharemenu-app').onclick = () => {
        dlg.close();
        location.href = Platform.android
          ? `intent://item/${encodeURIComponent(row[0])}#Intent;scheme=archivewatch;` +
            `package=com.archivewatch.app;S.browser_fallback_url=` +
            `${encodeURIComponent(location.href)};end`
          : `archivewatch://item/${encodeURIComponent(row[0])}`;
      };
      $('sharemenu-share').onclick = async () => { dlg.close(); await this.share(row); };
      $('sharemenu-archive').onclick = () => {
        dlg.close();
        window.open(API.detailsURL(row[0]), '_blank', 'noopener');
      };
      $('sharemenu-cancel').onclick = () => dlg.close();
      dlg.showModal();
    },

    favUI(on) {
      const b = $('item-fav');
      b.setAttribute('aria-pressed', String(on));
      b.textContent = on ? '♥ Favorited' : '♡ Favorite';
    },

    /** More Like This (apps' related query): same category, then YEAR proximity (±10y),
        then POPULARITY (index order). No shuffle — that made it random on every visit.
        (colorMode isn't in the index, so the apps' color tiebreak is app-only.) */
    /* Scenes (WEB-DESIGN §4.4e, ORPHANED-FILMS #7): archive.org keeps a frame
       a minute for every video file, named by its second (`_000054.jpg`).
       Only the frames of the copy that will PLAY are used — two uploads of
       one film differ in length, and a frame from another copy would start
       the film at the wrong moment. Read after the page is up; archive.org
       never holds Detail back. */
    async scenes(id, row, det) {
      const url = Versions.preferred(id, det.downloadURL || '');
      const m = /^https:\/\/archive\.org\/download\/([^/]+)\/(.+)$/.exec(url);
      if (!m) return;
      const item = decodeURIComponent(m[1]);
      const file = m[2].split('/').map(decodeURIComponent).join('/');
      let frames;
      try {
        const meta = await Meta.get(item, { timeoutMs: 12000 });
        frames = (meta.files || [])
          .filter(f => f.format === 'Thumbnail' && f.original === file)
          .map(f => ({ name: f.name, t: Number((/_(\d{6})\.jpg$/.exec(f.name) || [])[1]) }))
          .filter(f => f.t >= 30)
          .sort((a, b) => a.t - b.t);
      } catch { return; }
      if (this.current?.id !== id || frames.length < 4) return;
      const want = Math.min(12, frames.length);
      const picked = Array.from({ length: want },
        (_, k) => frames[Math.floor(k * frames.length / want)]);
      const two = n => String(n).padStart(2, '0');
      const clock = t => (t >= 3600 ? `${Math.floor(t / 3600)}:${two(Math.floor(t / 60) % 60)}`
        : `${Math.floor(t / 60)}`) + `:${two(t % 60)}`;
      $('item-scenes-row').replaceChildren(...picked.map(f => {
        const b = document.createElement('button');
        b.className = 'scene';
        b.setAttribute('aria-label', `Play from ${clock(f.t)}`);
        const img = document.createElement('img');
        img.loading = 'lazy'; img.alt = '';
        img.src = Versions.url(item, f.name);
        const time = document.createElement('span');
        time.textContent = clock(f.t);
        b.append(img, time);
        b.onclick = () => Player.start({ id, title: row[1], url, startAt: f.t });
        return b;
      }));
      $('item-scenes').hidden = false;
    },

    related(row, ranked = null) {
      const rows = relatedRows(row, 12, ranked);
      $('item-related-row').replaceChildren(...rows.map(card));
      $('item-related').hidden = rows.length < 4;
    },

    /** Version appears only when there is a choice to make — the apps' rule:
     *  another upload merged into this title (aliases.json). The copies are
     *  read from archive.org when the menu opens, not on every Detail. */
    async versionButton(id) {
      const merged = await Versions.merged(id);
      if (this.current.id !== id || !merged.length) return;
      const btn = $('item-version');
      btn.hidden = false;
      btn.closest('.detail-actions').classList.add('has-version');
      btn.onclick = () => this.versionMenu(id);
    },

    /** Opens at once; the list is read from archive.org and filled in. */
    async versionMenu(id) {
      const dlg = $('versionmenu');
      const host = $('versionmenu-list');
      const row = (text, on, pick) => {
        const b = document.createElement('button');
        b.className = 'btn-ghost';
        b.textContent = `${on ? '✓ ' : ''}${text}`;
        b.onclick = () => { pick(); dlg.close(); };
        return b;
      };
      const usual = () => row('Default Version', !Versions.chosen(id), () => Versions.choose(id, null));
      const note = document.createElement('p');
      note.className = 'muted';
      note.setAttribute('role', 'status');
      note.textContent = 'Loading versions…';
      host.replaceChildren(usual(), note);
      $('versionmenu-cancel').onclick = () => dlg.close();
      if (!dlg.open) dlg.showModal();
      const run = this.versionRun = {};
      const list = await Versions.list(id);
      if (this.versionRun !== run || !dlg.open) return;
      if (list.unreached) {
        showFailure(note, "Couldn't reach archive.org.", () => this.versionMenu(id));
        return;
      }
      const c = Versions.chosen(id);
      host.replaceChildren(usual(), ...list.map(v => row(Versions.label(v),
        !!c && c.item === v.item && c.name === v.name,
        () => Versions.choose(id, v))));
    },

    /** Add-to-playlist dialog: toggle membership per playlist, create new. */
    async playlistMenu(archiveID) {
      const dlg = $('playlistmenu');
      const renderList = async () => {
        const playlists = SortRules.inMyOrder(await DB.playlists().catch(() => []));
        $('playlistmenu-list').replaceChildren(...playlists.map(pl => {
          const b = document.createElement('button');
          b.className = 'btn-ghost';
          const inList = pl.archiveIDs.includes(archiveID);
          b.textContent = `${inList ? '✓ ' : ''}${pl.name} (${pl.archiveIDs.length})`;
          b.onclick = async () => {
            await DB.togglePlaylistItem(pl.id, archiveID).catch(() => {});
            renderList();
          };
          return b;
        }));
      };
      $('playlistmenu-new').onclick = async () => {
        const name = prompt('Playlist name');
        if (!name || !name.trim()) return;
        await DB.savePlaylist({
          id: `pl-${Date.now().toString(36)}`,
          name: name.trim(), archiveIDs: [archiveID],
          createdAt: Date.now(),
        }).catch(() => {});
        renderList();
      };
      $('playlistmenu-cancel').onclick = () => dlg.close();
      await renderList();
      dlg.showModal();
    },

    fail(msg) {
      const e = $('item-error');
      e.textContent = msg;
      e.hidden = false;
    },

    async share(row) {
      const url = `${PAGES_ROOT}item/${encodeURIComponent(row[0])}`;
      const data = { title: row[1], url };
      try {
        if (navigator.share) { await navigator.share(data); return; }
      } catch { /* fall through to clipboard */ }
      try {
        await navigator.clipboard.writeText(url);
        $('item-share').textContent = 'Link copied ✓';
        setTimeout(() => { $('item-share').textContent = 'Share'; }, 1600);
      } catch { /* no clipboard either; the archive link remains */ }
    },
  };

  /* ---------------------------------------------------------------- *
   * TV series — spine fetched from Pages (series/{slug}.json), the    *
   * same canonical season→episode data the apps render (PARITY §3).   *
   * ---------------------------------------------------------------- */
  const SeriesView = {
    current: null,

    async render(slug) {
      if (!slug) { location.hash = '#/'; return; }
      this.current = slug;
      await Data.episodesReady;
      if (this.current !== slug) return;
      const card = Data.byID.get(`series:${slug}`);
      // A spine on Pages is not a series the catalog serves: only a series
      // card, or episodes the episodes index still lists, open this page.
      const known = !!card || Data.episodes.some(e => e[1] === slug);
      $('series-share').hidden = !known;
      $('series-play').hidden = true;
      if (!known) {
        $('series-title').textContent = 'Not in Archive Watch';
        $('series-meta').textContent = '';
        $('series-overview').textContent = '';
        $('series-poster').removeAttribute('src');
        $('series-season').hidden = true;
        $('series-loading').hidden = true;
        $('series-episodes').replaceChildren();
        $('series-error').hidden = true;
        return;
      }
      $('series-title').textContent = card ? card[1] : slug;
      $('series-meta').textContent = '';
      $('series-overview').textContent = '';
      // Only real art — services/img on a series: id returns the Archive's
      // generic placeholder; an empty 2:3 well is quieter until the spine's
      // posterURL (if any) arrives below.
      if (card && card[4]) wireArt($('series-poster'), [card[4]]);
      else $('series-poster').removeAttribute('src');
      $('series-season').hidden = true;
      $('series-error').hidden = true;
      $('series-loading').hidden = false;
      $('series-episodes').replaceChildren();
      $('series-share').onclick = async () => {
        const url = `${PAGES_ROOT}series/${encodeURIComponent(slug)}`;
        // A television hands the link to a phone as a code (Item.shareMenu).
        if (window.AWTV?.shareQR && document.documentElement.classList.contains('tv')) {
          window.AWTV.shareQR(url, $('series-title').textContent, 'series');
          return;
        }
        try {
          if (navigator.share) { await navigator.share({ title: $('series-title').textContent, url }); return; }
        } catch { /* fall through */ }
        try {
          await navigator.clipboard.writeText(url);
          $('series-share').textContent = 'Link copied ✓';
          setTimeout(() => { $('series-share').textContent = 'Share'; }, 1600);
        } catch { /* no clipboard */ }
      };

      let series;
      try {
        const r = await fetch(new URL(`series/${encodeURIComponent(slug)}.json`, PAGES_ROOT));
        if (!r.ok) throw new Error(`HTTP ${r.status}`);
        series = await r.json();
      } catch (err) {
        if (this.current !== slug) return;
        $('series-loading').hidden = true;
        console.warn('[series]', err);
        showFailure($('series-error'), "Couldn't load this series.", () => this.render(slug));
        return;
      }
      if (this.current !== slug) return;   // navigated away mid-fetch
      $('series-loading').hidden = true;

      $('series-title').textContent = series.title || slug;
      const yr = series.yearStart
        ? (series.yearEnd ? `${series.yearStart}–${series.yearEnd}` : String(series.yearStart))
        : null;
      const eps = (series.seasons || []).flatMap(s => s.episodes || [])
        .filter(e => e.downloadURL);
      $('series-meta').textContent = [yr, `${eps.length} playable episode${eps.length === 1 ? '' : 's'}`,
        ratingLine(series.imdbRating, series.tvmazeRating)]
        .filter(Boolean).join(' · ');
      // Cut at the last sentence that fits, never mid-word ("a sashaying m").
      const ov = stripHTML(series.overview || '');
      const cut = ov.length <= 600 ? ov
        : (ov.slice(0, 600).match(/^[\s\S]*[.!?](?=\s)/)?.[0] || ov.slice(0, 600).replace(/\s+\S*$/, '') + '…');
      $('series-overview').textContent = cut;
      if (series.posterURL) wireArt($('series-poster'), [series.posterURL]);

      // Specials (season 0) and unnumbered episodes stand after the numbered seasons.
      const late = s => (s.seasonNumber > 0 ? 0 : 1);
      const seasons = (series.seasons || []).filter(s => (s.episodes || []).some(e => e.downloadURL))
        .sort((a, b) => late(a) - late(b));
      if (!seasons.length) {
        const e = $('series-error');
        e.textContent = 'This series is in the catalog, but no playable episodes have been matched yet.';
        e.hidden = false;
        return;
      }
      // Season CHIPS, not a <select>. A native dropdown is a desktop control:
      // on a TV it opens a platform picker over the page, and the ten-foot apps
      // all use chips instead (Google TV rebuilt exactly this in Sep 2026;
      // Roku has its own). Buttons are reachable by a remote AND by keyboard,
      // so the one control serves both. Chips select on FOCUS on a TV — the
      // remote is already pointing at the season you want to see — and on
      // click elsewhere, where focus follows the pointer and selecting on
      // hover would fight the user.
      const sel = $('series-season');
      if (seasons.length > 1) {
        sel.hidden = false;
        const pick = (i, chips) => {
          chips.forEach((c, j) => {
            c.setAttribute('aria-selected', String(i === j));
            c.classList.toggle('on', i === j);
          });
          this.episodes(series, seasons[i]);
        };
        const chips = seasons.map((s, i) => {
          const b = document.createElement('button');
          b.className = 'season-chip';
          b.type = 'button';
          b.setAttribute('role', 'tab');
          b.textContent = s.seasonNumber > 0 ? `Season ${s.seasonNumber}` : s.seasonNumber === 0 ? 'Specials' : 'More';
          b.onclick = () => pick(i, chips);
          // tv.js stamps `tv` on <html>; read it live rather than caching, since
          // the TV layer boots after this script is parsed.
          b.addEventListener('focus', () => {
            if (document.documentElement.classList.contains('tv')) pick(i, chips);
          });
          return b;
        });
        sel.replaceChildren(...chips);
        pick(0, chips);
        this.playButton(slug, seasons, i => pick(i, chips));
      } else {
        sel.hidden = true;
        this.episodes(series, seasons[0]);
        this.playButton(slug, seasons, () => {});
      }
    },

    /** Play leads (tvOS-DESIGN §3.4b): the episode left part way, else the one after
     *  the last finished, else the first. Its season is the one shown. */
    async playButton(slug, seasons, show) {
      const eps = seasons.flatMap((s, i) => (s.episodes || []).filter(e => e.downloadURL).map(e => ({ e, i })));
      if (!eps.length) return;
      const progress = await DB.progress().catch(() => []);
      if (this.current !== slug) return;
      const at = new Map(progress.map(p => [p.id, p]));
      const part = p => p && p.duration > 0 && p.position > 10 && p.position / p.duration < 0.95;
      const done = p => p && p.duration > 0 && p.position / p.duration >= 0.95;
      const latest = test => eps.map((x, n) => ({ n, p: at.get(x.e.archiveID) })).filter(x => test(x.p))
        .sort((a, b) => (b.p.at || 0) - (a.p.at || 0))[0];
      const left = latest(part), seen = latest(done);
      const n = left ? left.n : seen ? Math.min(seen.n + 1, eps.length - 1) : 0;
      const { e, i } = eps[n];
      if (i > 0) show(i);
      const b = $('series-play');
      b.textContent = `▶ ${left ? 'Resume' : 'Play'} ${epLabel(e)}`.trim();
      b.hidden = false;
      // Straight from the spine's own file: the episode's page waits on a lookup first.
      b.onclick = async () => {
        const q = await Item.seasonQueue(e.archiveID, slug).catch(() => null);
        if (this.current !== slug) return;
        Player.start({ id: e.archiveID, title: e.title || $('series-title').textContent,
                       url: Versions.preferred(e.archiveID, e.downloadURL), ...(q || {}) });
      };
    },

    /** Rows render synchronously (the list must never wait on storage);
        resume badges hydrate once IndexedDB answers. */
    episodes(series, season) {
      const host = $('series-episodes');
      const playable = (season.episodes || []).filter(e => e.downloadURL);
      const rows = playable.map((ep) => {
        const b = document.createElement('button');
        b.className = 'episode';
        b.dataset.ep = ep.archiveID;
        const img = document.createElement('img');
        img.loading = 'lazy'; img.alt = '';
        wireArt(img, [ep.stillURL, API.thumbnailURL(ep.archiveID)]);
        const txt = document.createElement('span');
        const n = document.createElement('span'); n.className = 'ep-n';
        n.textContent = epLabel(ep);
        const t = document.createElement('span'); t.className = 'ep-t';
        t.textContent = ep.title || ep.archiveID;
        txt.append(n, t);
        if (ep.overview) {
          const o = document.createElement('span'); o.className = 'ep-o';
          o.textContent = stripHTML(ep.overview);
          txt.append(o);
        }
        b.append(img, txt);
        // Open the episode's OWN Detail (favorite / playlist / share / play, Decision 045) —
        // like any film. The Detail's play resolves the downloadURL (baked or via metadata).
        b.onclick = () => { location.hash = `#/item/${encodeURIComponent(ep.archiveID)}`; };
        return b;
      });
      host.replaceChildren(...rows);

      DB.progress().then(progress => {
        const byEp = new Map(progress.map(p => [p.id, p]));
        for (const b of host.children) {
          const p = byEp.get(b.dataset.ep);
          if (p && p.duration > 0 && p.position > 10 && p.position / p.duration < 0.95) {
            const r = document.createElement('span'); r.className = 'ep-resume';
            r.textContent = `Resume · ${Math.round(p.position / 60)} min in`;
            b.lastChild.append(r);
          }
        }
      }).catch(() => { /* storage unavailable → rows still play */ });
    },
  };

  // --- episode queue ---
  /** The playable episodes of the season holding `id`, as a player queue
   *  starting at `id`, or null. `preferred(id, url)` is the viewer's copy. */
  function episodeQueue(series, id, preferred) {
    for (const season of (series && series.seasons) || []) {
      const eps = (season.episodes || []).filter(e => e.downloadURL);
      const at = eps.findIndex(e => e.archiveID === id);
      if (at < 0) continue;
      if (eps.length < 2) return null;
      const queue = eps.map(e => ({
        id: e.archiveID, title: e.title || e.archiveID,
        url: preferred ? preferred(e.archiveID, e.downloadURL) : e.downloadURL,
      }));
      return { queue, queueIndex: at };
    }
    return null;
  }
  // --- end episode queue ---

  function epLabel(ep) {
    if (ep.seasonNumber != null && ep.episodeNumber != null) {
      return `S${ep.seasonNumber} · E${ep.episodeNumber}`;
    }
    return ep.episodeNumber != null ? `Ep. ${ep.episodeNumber}` : '';
  }

  /** <video> with a reconnect wrapper: archive.org idle-resets drop the
      connection mid-film; on error/stall we reload the src and re-seek to
      where we were (the browser's ranged GETs make this seamless) — the web
      analog of the tvOS ResilientStreamLoader (Decision 021). */

  /** Attach one subtitle track, fetching it into a same-origin blob first.
   *
   *  ⚠️ A cross-origin <track> silently fails: the element needs `crossorigin`
   *  on the MEDIA element, and we cannot set that — archive.org 302s video to a
   *  storage node that sends NO CORS header (verified; Decision 029), so
   *  `crossorigin` on <video> would break PLAYBACK, which is far worse than
   *  missing subtitles.
   *
   *  This matters most for the PACKAGED TV apps (webOS .ipk / Tizen .wgt),
   *  where the page is served from a local app origin, so the remote VTT is
   *  ALWAYS cross-origin and subtitles would never appear. On archivewatch.org
   *  itself the VTT happens to be same-origin, which is exactly why this hid.
   *
   *  The VTT host does send CORS, so fetch() works and a blob: URL is
   *  same-origin by construction. Also converts SRT, for the handful of
   *  captions the pipeline has not pre-converted. */
  async function addSubtitleTrack(video, id, lang, label, url) {
    const tr = document.createElement('track');
    // Keep the ORIGINAL https URL alongside the blob. The blob is what makes
    // the local <track> work (a cross-origin track fails silently), but a blob
    // is scoped to THIS document — a Cast receiver handed one cannot fetch it.
    // cast-sender.js sends this instead, and the receiver, served from the same
    // origin as the VTT, loads it directly.
    tr.dataset.awSrc = url;
    tr.kind = 'subtitles';
    tr.srclang = lang || 'en';
    tr.label = label || (lang || 'en').toUpperCase();
    if (lang === 'en') tr.default = true;
    video.appendChild(tr);
    try {
      const res = await fetch(url, { credentials: 'omit' });
      if (!res.ok) return;
      let text = await res.text();
      if (!/^\uFEFF?WEBVTT/.test(text)) text = srtToVtt(text);
      // Player may have moved on while this was in flight.
      if (!video.isConnected || video.dataset.awItem !== id) return;
      tr.src = URL.createObjectURL(new Blob([text], { type: 'text/vtt' }));
    } catch { /* no subtitles is a degradation, never an error */ }
  }

  /** Minimal SRT -> WebVTT: header, and comma decimal separators to dots. */
  function srtToVtt(srt) {
    return 'WEBVTT\n\n' + srt
      .replace(/\r+/g, '')
      .replace(/(\d{2}:\d{2}:\d{2}),(\d{3})/g, '$1.$2');
  }

  /** A Watch Together room on the web — SHAREPLAY §11.
   *
   *  §11.6's premise is that a room link opens for somebody with NO APP AT
   *  ALL, the same promise playlist sharing makes. This is what makes that
   *  true. A browser cannot BROADCAST — it cannot speak RTMP — and it can
   *  certainly watch, which is the only half a joiner needs.
   *
   *  Nobody is asked to do anything here (§11.2a): the film is played and
   *  then kept in step silently. There are no controls, deliberately —
   *  §11.6 gives the host sole control of the film, so offering a scrub bar
   *  that does nothing would be worse than offering none.
   */
  const TogetherView = {
    session: null,
    seg: '',
    serial: 0,

    async render(seg) {
      this.stop();
      this.seg = seg;
      const serial = ++this.serial;
      const note = $('together-note');
      const err = $('together-error');
      const form = $('together-join');
      const field = $('together-code');
      err.hidden = true;
      $('together-refusal').hidden = true;
      $('together-rejoin').hidden = true;
      this.joining(false);
      this.bindJoin();
      const raw = decodeURIComponent(seg || '');
      // A bare code is enough: the room names its own film (state.filmID).
      // SHAREPLAY §11.10 — the web joins by typed code as well as by link.
      const bare = raw && !raw.includes('-') ? Together.normalizeCode(raw) : null;
      const parsed = bare ? { code: bare } : Together.parseRoute(raw);
      form.hidden = false;
      note.textContent = '';
      if (!parsed) {
        field.value = '';
        if (raw) this.refuse('That room link is incomplete. Ask the host to send it again.');
        field.focus();
        return;
      }
      field.value = parsed.code;
      this.joining(true);

      const client = new Together.Client();   // the Worker's own origin
      client.code = parsed.code;
      let state;
      try {
        state = await client.poll();
      } catch (e) {
        if (serial !== this.serial) return;
        this.joining(false);
        // The Worker answers 404 or 410 for a code it does not hold; anything
        // else is the connection, not the code.
        this.refuse(String(e.message).includes('ended')
          ? 'No room with that code. It may have ended, or a character may have been misheard.'
          : "Couldn't reach the room. Check your connection.");
        field.focus();
        field.select();
        return;
      }
      if (serial !== this.serial) return;
      this.joining(false);
      form.hidden = true;     // only once the room has answered

      const id = state.filmID;
      await Data.episodesReady;
      const row = Data.byID.get(id);
      if (!row) {
        note.textContent = '';
        err.hidden = false;
        err.textContent = 'That room is watching a film this site cannot find.';
        return;
      }
      note.textContent = 'Watching ' + row[1] + ' with the room. The host controls the film.';

      // Play it the ordinary way, then follow. `persist:false` keeps a room
      // out of Continue Watching: somebody else chose this film and chose
      // when it started, so it is not this viewer's place in it.
      // The same two sources Detail's Play uses. This called a `summary`
      // that js/api.js has never had, so from v1.42.469 every browser guest got
      // "Watching … with the room" and no player at all (found 2026-09-23 by
      // opening a room in Chrome).
      // THE HOST'S COPY, exactly — never this viewer's own choice (§4.4b).
      // A host that predates `copy` gets the title's default below.
      let url = Together.copyURL(state.copy);
      if (!url) {
        const det = await Details.get(id).catch(() => null);
        if (det?.downloadURL) {
          url = det.downloadURL;
        } else if (!id.includes('@')) {
          try {
            const s = API.summarize(await Meta.get(id, { timeoutMs: 12000 }));
            if (s?.videoFile) {
              url = 'https://archive.org/download/' + encodeURIComponent(id) + '/' +
                encodeURIComponent(s.videoFile.name).replace(/%2F/g, '/');
            }
          } catch { /* said below */ }
        }
      }
      if (serial !== this.serial) return;      // left while the film was looked up
      if (!url) {
        err.hidden = false;
        err.textContent = 'That film has no playable copy on this site.';
        return;
      }
      // Live before the player opens: its close offers Rejoin, and it can be
      // closed while play() is still waiting on the file.
      this.live = true;
      await Player.start({ id, title: row[1], url, persist: false, room: true,
                           startAt: Together.expectedPosition(state, client.serverNow()) });
      // Left (or left and rejoined) while it started: nothing to follow.
      if (serial !== this.serial || !$('player').open) return;
      const video = $('video');
      if (video) this.session = Together.follow(video, client, () => {
        this.live = false;
        err.hidden = false;
        err.textContent = 'The host ended the room.';
      }, () => Player.flashNote('The host controls the film.'));
      // A browser that blocks autoplay with sound leaves a guest looking at a
      // paused film with no idea the room is running without them.
      if (video?.paused) {
        Player.flashNote('Press play to join the room.', 0);
        video.addEventListener('playing', () => { $('player-note').hidden = true; }, { once: true });
      }
    },

    joining(on) {
      const b = $('together-submit');
      b.disabled = on;
      b.textContent = on ? 'Joining…' : 'Join';
    },
    refuse(sentence) {
      const e = $('together-refusal');
      e.textContent = sentence;
      e.hidden = false;
    },
    /** The viewer closed a room that is still playing: a way back in. */
    offerRejoin() {
      if (!this.live || !location.hash.startsWith('#/together/')) return;
      $('together-note').textContent = 'You left the room.';
      const b = $('together-rejoin');
      b.hidden = false;
      b.onclick = () => this.render(this.seg);
    },

    bindJoin() {
      const form = $('together-join');
      if (form.dataset.bound) return;
      form.dataset.bound = '1';
      form.addEventListener('submit', (e) => {
        e.preventDefault();
        const code = Together.normalizeCode($('together-code').value);
        if (!code) {
          this.refuse('A room code is four letters or numbers.');
          return;
        }
        // The same code again is a second try, which the address would not say.
        if (location.hash === '#/together/' + code) this.render(code);
        else location.hash = '#/together/' + code;
      });
    },

    stop() {
      this.serial++;      // a join still on its way is abandoned too
      if (this.session) { this.session.stop(); this.session = null; }
    },
  };

  function savedRate() {
    try { return Number(localStorage.getItem('aw_rate')) || 1; } catch { return 1; }
  }
  function saveRate(r) {
    try { localStorage.setItem('aw_rate', String(r)); } catch { /* storage refused */ }
  }

  const Player = {
    saveTimer: null,
    stallTimer: null,
    ctx: null,

    async play(ctx) {
      const { id, row, summary } = ctx;
      if (!summary?.videoFile) return;
      const url = `https://archive.org/download/${encodeURIComponent(id)}/` +
        encodeURIComponent(summary.videoFile.name).replace(/%2F/g, '/');
      await this.start({ id, title: row[1], url });
    },

    /** Safari counts a play() as the viewer's only while their press is being
        handled, and finding a list's first file takes longer than that. Calling
        play() on the element now, inside the press, is what permits the one
        that follows; it has no source yet and the new one replaces it. */
    bless() {
      if (document.documentElement.classList.contains('tv')) return;
      const p = $('video').play();
      if (p) p.catch(() => {});
    },

    /** The file a queue entry with no baked URL plays: its URL, null when it
        has none, undefined when nobody could say. */
    async urlFor(id) {
      const det = await Details.get(id).catch(() => null);
      if (det?.downloadURL) return Versions.preferred(id, det.downloadURL);
      if (id.includes('@')) return null;      // its item's file is another episode
      const meta = await Meta.get(id, { timeoutMs: 12000 })
        .catch(e => (e.absent ? null : undefined));
      if (!meta) return meta;
      const file = API.summarize(meta).videoFile;
      return file ? Versions.url(id, file.name) : null;
    },

    /** Play the queue entry at `i`, going on in direction `d` past any entry
        that cannot be reached. One with no file leaves the queue, so "3 of 12"
        stays true; one nobody could answer for stays, and is asked again when
        it is next reached. False when nothing that way can play. A later press,
        a new film or a close during a lookup wins, and counts as handled. */
    moving: null,
    async goTo(plan, i, d) {
      const run = this.moving = {};
      const { queue, list } = plan;
      if (list) {
        list.heading = d;
        list.unreached = false;
      }
      while (i >= 0 && i < queue.length) {
        const entry = queue[i];
        const url = entry.url || await this.urlFor(entry.id);
        if (this.moving !== run) return true;
        if (url === undefined) {
          list.unreached = true;
          i += d;
          continue;
        }
        if (url) {
          this.start({ ...entry, url, queue, queueIndex: i, persist: plan.persist,
                       muted: plan.muted, lineup: plan.lineup, channel: plan.channel,
                       list });
          return true;
        }
        queue.splice(i, 1);
        if (i < plan.queueIndex) plan.queueIndex -= 1;
        if (d < 0) i -= 1;
      }
      this.moving = null;
      this.paintList();
      return false;
    },

    /** A list's title whose file failed before a frame arrived. If the server
        answered, the title is dead: it leaves the list and playing goes on the
        way it was going, turning forward when nothing lies behind it. If the
        server could not be reached, this is the network, and the ordinary
        recovery keeps the viewer on this title. */
    async fileFailed(c, url) {
      const answered = await API.fileAnswers(url);
      if (this.ctx !== c || !$('player').open) return;
      if (!answered) { this.recover('error'); return; }
      const { queue, queueIndex: at, list } = c;
      queue.splice(at, 1);
      const back = list.heading < 0;
      if (await this.goTo(c, back ? at - 1 : at, list.heading)) return;
      if (back && await this.goTo(c, at, 1)) return;
      this.finishList(c);
    },

    /** The end of a list is the end: the chooser's autoplay would carry on into
        a film nobody put on it. The page says so if the list could not go on. */
    finishList(c) {
      Watched.refresh();
      this.close();
      if (c.list.unreached || !c.list.played) c.list.stuck();
    },

    /** Previous, Next and "3 of 12": a playlist's, and only with somewhere to go. */
    paintList() {
      const P = window.AWPlayer;
      const at = P.position();
      $('player-list').hidden = !at;
      if (!at) return;
      $('player-position').textContent = at;
      const prev = $('player-prev');
      const next = $('player-next');
      prev.disabled = !P.canStep(-1);
      next.disabled = !P.canStep(1);
      prev.onclick = () => P.step(-1);
      next.onclick = () => P.step(1);
    },

    /** Direct-URL entry (episodes carry downloadURL in the series spine).
        `queue`/`queueIndex` enable binge: on ended, the next queued entry
        plays. `startAt` joins a channel program in progress; `persist:false`
        keeps channel playback out of Continue Watching (the apps' rule).
        `list` is a playlist's own record of this play-through: Previous and
        Next on screen, and it stops at its last title. */
    noteTimer: null,
    /** `ms` 0 keeps the note up until something hides it. */
    flashNote(text, ms = 3000) {
      const n = $('player-note');
      if (!n) return;
      n.textContent = text;
      n.hidden = false;
      clearTimeout(this.noteTimer);
      if (ms > 0) this.noteTimer = setTimeout(() => { n.hidden = true; }, ms);
    },

    /** Seek to `t` once the source has its metadata: Safari and Chrome can
        drop a currentTime set on a source that has not loaded (join-in-progress
        landed at 0:00), and Tizen 9.0 dropped it every time. One seek waits at
        a time, and it belongs to the source it was asked for: a file that
        never loads must not leave its seek for the next film's metadata to
        set off, which opened that film at this one's saved minute. */
    seekAt: 0,
    seekWaiting: null,
    seekWhenLoaded(t) {
      const video = $('video');
      if (this.seekWaiting) video.removeEventListener('loadedmetadata', this.seekWaiting);
      this.seekWaiting = null;
      this.seekAt = t > 0 ? t : 0;
      if (!this.seekAt) return;
      if (video.readyState >= 1) { video.currentTime = t; this.seekAt = 0; return; }
      this.seekWaiting = () => { this.seekWaiting = null; this.seekAt = 0; video.currentTime = t; };
      video.addEventListener('loadedmetadata', this.seekWaiting, { once: true });
    },

    async start({ id, title, url, queue = null, queueIndex = 0,
                  startAt = 0, persist = true, muted = false, room = false,
                  lineup = null, channel = null, list = null }) {
      this.moving = null;
      this.seekWhenLoaded(0);                 // the last film's, if it never loaded
      this.ctx = { id, title, queue, queueIndex, persist, muted, room, lineup, channel, list,
                   remembered: false };
      /* WHICH FILM was played, as one aggregate count. Fired HERE rather than
         on a `play` event because the queue advances by calling start() again:
         a listener on the element would count a six-film lineup as one film,
         and pausing and resuming as two. One start() is one film started.
         `muted` lineups are counted too — Party Play is still somebody
         watching — but they are marked, because a background visual and a
         chosen film are not the same signal. */
      awCount(`/item/${id}`, muted ? 'ambient' : 'play');
      $('player-endcard').hidden = true;      // never survives into the next film
      const video = $('video');
      // Before the source is set: a file that fails fails while this function
      // is still waiting on play(), and the first film has no handler yet.
      // AN ERROR AT THE END IS THE END. Tizen's pipeline (Samsung S90C, Tizen
      // 9.0, 2026-10-03) reports MEDIA_ERR_NETWORK "PIPELINE_ERROR_NETWORK" as
      // a progressive download runs out, with `ended` already true and no
      // `ended` event — so a finished film was "recovered" instead of offering
      // what to watch next. Anything else still gets the full reset.
      video.onerror = () => {
        // A real duration and a playhead at it — `ended` alone can be stale
        // from the previous film on this same element (seen on the S90C: the
        // card came up over a film that had just started).
        const left = isFinite(video.duration) && video.duration > 0
          ? video.duration - video.currentTime : Infinity;
        if (left < 2) { video.onended?.(); return; }
        const c = this.ctx;
        if (c?.list && video.readyState === 0 && video.error?.code >= 3) {
          this.fileFailed(c, video.src);
          return;
        }
        // A film that would not start is answered with another copy of it; one that
        // stopped in the middle gets its own copy back first (recover).
        if (c && !c.room && !c.channel && video.readyState === 0 && video.error?.code >= 3) {
          this.copyFailed(c, video.src);
          return;
        }
        this.recover('error');
      };
      // Party Play is background visuals, so it starts silent. Set on every
      // start(), not once: the queue advances by calling start() again, and a
      // lineup that regained its audio at the first change of film would be
      // exactly the wrong surprise at a gathering.
      video.muted = muted;

      $('player-title').textContent = title;
      this.paintList();
      $('player-error').hidden = true;
      video.querySelectorAll('track').forEach(t => t.remove());   // clear last title's subs
      video.dataset.awItem = id;
      video.src = url;
      /* Sound over a black picture: a copy whose video this browser cannot
         decode (MPEG-4 Part 2 in Chrome and Firefox — ~4% of "MPEG4" uploads,
         measured 2026-09-26) still loads and plays its audio, with a picture
         0 pixels wide. Move to another H.264 copy of the same film; in a room
         the host's copy is the rule (Decision 143), so only say so there. */
      video.addEventListener('loadedmetadata', () => {
        if (this.ctx?.id === id && video.videoWidth === 0) this.noPicture(id, title, url, room);
        // A copy that took over from one that would not play, and has a picture.
        else if (this.rescued && this.rescued.id === id && this.rescued.url === url) Versions.remember(id, url);
      }, { once: true });

      // Title + description overlay (fades with the controls — see syncOverlay).
      $('player-overlay-title').textContent = title;
      $('player-overlay-desc').textContent = '';
      $('player-overlay-source').textContent = '';
      Details.get(id).then(det => {
        if (this.ctx?.id !== id) return;
        if (det?.synopsis) {
          $('player-overlay-desc').textContent = det.synopsis;
          $('player-overlay-source').textContent = synopsisSourceName(det.synopsisSource);
        }
        // Native subtitles (Decision 039): same-origin VTT on Pages → a <track>
        // the browser lists in its own CC menu. English defaults on.
        for (const [lang, label, vttURL] of (det?.captions || [])) {
          if (!vttURL) continue;
          addSubtitleTrack(video, id, lang, label, vttURL);
        }
      }).catch(() => {});
      this.syncOverlay();

      // Seek AFTER metadata arrives (seekWhenLoaded).
      let seekTo = 0;
      if (startAt > 0) {
        seekTo = startAt;
      } else if (persist) {
        // Storage can refuse (a blocked site, a private window): the film
        // still plays, from the start.
        const c = this.ctx;
        const saved = await DB.progressFor(id).catch(() => null);
        // Another film started while storage answered: this place is not its.
        if (this.ctx === c && saved && saved.position > 10 && (!saved.duration ||
            saved.position / saved.duration < 0.95)) {
          seekTo = saved.position;
        }
      }
      if (seekTo > 0) this.seekWhenLoaded(seekTo);

      // A queue arrives here with the player already open, and the 2022 Samsung
      // floor (Chromium 85, Decision 162) throws on showing an open dialog.
      if (!$('player').open) {
        $('player').showModal();
        // One entry for the player, so Back closes it and stays on the page.
        // A queue that moves on adds none.
        if (!history.state?.player) history.pushState({ ...history.state, player: true }, '');
      }
      // A room plays at the host's rate; a TV whose player cannot change rate
      // (Tizen: AWTV.fixedRate) never has a saved speed applied.
      video.playbackRate = (room || window.AWTV?.fixedRate) ? 1 : savedRate();
      if (!$('player-rate').hidden) $('player-rate').value = String(video.playbackRate);
      // Armed BEFORE play(): on a file that never loads, play() never settles, and
      // the first film of a visit then had nothing to reset it.
      clearInterval(this.saveTimer);
      this.saveTimer = setInterval(() => this.persist(), 10000);
      // A WEDGED ELEMENT FIRES NOTHING. Recovery used to run only on `waiting`,
      // and a Samsung S90C (Tizen 9.0) left a film at readyState 0 for minutes
      // after a seek with no event of any kind — so nothing ever retried. A
      // film that should be playing and has not moved in 12 s is reset.
      clearInterval(this.watchdog);
      this.lastMovedAt = Date.now();
      this.lastSeen = -1;
      // Each reset of a film waits twice as long as the last (12, 24, 48 s), so
      // a slow storage node gets to answer instead of being restarted for ever.
      let patience = 12000;
      this.watchdog = setInterval(() => {
        if (!this.ctx || video.paused || video.ended || !$('player').open) return;
        if (video.currentTime !== this.lastSeen) {
          this.lastSeen = video.currentTime;
          this.lastMovedAt = Date.now();
          return;
        }
        if (Date.now() - this.lastMovedAt > patience && video.readyState < 3) {
          this.lastMovedAt = Date.now();
          patience = Math.min(patience * 2, 48000);
          this.recover('stall');
        }
      }, 3000);

      this._lastBufferedEnd = 0;
      video.onwaiting = () => this.armStall();
      video.onseeking = () => { this.lastSeekAt = Date.now(); };
      video.onplaying = () => {
        clearTimeout(this.stallTimer);
        // A film that is playing has not ended: the end card never sits over
        // a picture (Watch again, a reload, a late error all lead here).
        const card = $('player-endcard');
        if (card && !card.hidden) { card.hidden = true; clearInterval(this.countdown); }
        if (this.ctx) this.ctx.finished = false;
        if (this.ctx?.list) this.ctx.list.played = true;
      };
      video.onended = async () => {
        const c = this.ctx;
        if (c?.finished) return;               // the error path may also call this
        if (c) c.finished = true;
        this.persist();
        syncNudge();                           // a film's end is worth telling the cloud
        if (c?.queue && await this.goTo(c, c.queueIndex + 1, 1)) return;
        if (c?.list) { this.finishList(c); return; }
        // A standalone film used to end by closing the dialog, which drops the
        // viewer back where they started with nothing offered. The apps have an
        // autoplay setting; doing that here would make the viewer passive, so
        // the player asks instead of deciding (CLAUDE.md's four-question test).
        if (!this.showEndCard()) this.close();
      };
      try { await video.play(); } catch { /* user gesture rules; controls remain */ }

      // Lock-screen / media-key controls (the MediaSession parity row).
      if ('mediaSession' in navigator) {
        navigator.mediaSession.metadata = new MediaMetadata({
          title, artist: 'Archive Watch',
        });
        navigator.mediaSession.setActionHandler('play', () => video.play());
        navigator.mediaSession.setActionHandler('pause', () => video.pause());
        navigator.mediaSession.setActionHandler('seekbackward',
          () => { video.currentTime = Math.max(0, video.currentTime - 10); });
        navigator.mediaSession.setActionHandler('seekforward',
          () => { video.currentTime += 10; });
        // The hardware next/previous keys take the SAME verbs as the TV's
        // remote: a lineup stays muted and stays a lineup, a channel changes
        // channel rather than skipping its own schedule.
        const stepper = d => (channel ? () => ChannelsView.surf(d)
          : (window.AWPlayer.canStep(d) ? () => window.AWPlayer.step(d) : null));
        navigator.mediaSession.setActionHandler('nexttrack', stepper(1));
        navigator.mediaSession.setActionHandler('previoustrack', stepper(-1));
      }

    },


    /** Offer what to watch next instead of just closing. Returns false when
        there is nothing worth offering, in which case the caller closes as
        before — an empty chooser is worse than a clean exit. */
    countdown: null,

    showEndCard() {
      Watched.refresh();          // a film just finished; Home should know
      const host = $('player-endcard');
      const row = Data.byID.get(this.ctx?.id);      // episodes aren't index rows
      if (!host || !row) return false;
      // The pipeline's ranking when the Detail this film was opened from has
      // it (Decision 139) — Detail and the end card must not disagree.
      const ranked = Item.current?.id === row[0] ? Item.current?.detail?.related : null;
      const rows = relatedRows(row, 4, ranked);
      if (rows.length < 4) return false;

      const h = document.createElement('h3');
      h.textContent = 'Watch next';
      const grid = document.createElement('div');
      grid.className = 'player-endcard-grid';
      grid.append(...rows.map(card));
      // A card is a link to its Detail page, so the player must get out of the
      // way when one is chosen.
      grid.addEventListener('click', e => {
        const a = e.target.closest('a');
        if (!a) return;
        e.preventDefault();
        this.close().then(() => { location.hash = a.getAttribute('href'); });
      });

      const again = document.createElement('button');
      again.type = 'button';
      again.className = 'btn-primary';
      again.textContent = 'Watch again';
      again.onclick = () => {
        host.hidden = true;
        if (this.ctx) this.ctx.finished = false;   // so the next ending is seen
        const v = $('video');
        v.currentTime = 0;
        v.play().catch(() => {});
      };
      const done = document.createElement('button');
      done.type = 'button';
      done.className = 'btn-ghost';
      done.textContent = 'Close';
      done.onclick = () => this.close();

      const actions = document.createElement('div');
      actions.className = 'player-endcard-actions';
      actions.append(again, done);
      host.replaceChildren(h, grid, actions);
      host.hidden = false;

      // Opt-in autoplay. The chooser stays on screen with a countdown rather
      // than the film simply starting: the viewer can see what is coming and
      // stop it, which is the difference between a suggestion and a decision
      // made for them.
      clearInterval(this.countdown);
      if (Prefs.autoplay) {
        let left = 10;
        const next = rows[0];
        const stop = () => { clearInterval(this.countdown); this.countdown = null; };
        const cancel = document.createElement('button');
        cancel.type = 'button';
        cancel.className = 'btn-ghost';
        const paint = () => { cancel.textContent = `Stop autoplay (${left})`; };
        paint();
        cancel.onclick = () => { stop(); cancel.remove(); };
        actions.append(cancel);
        this.countdown = setInterval(async () => {
          if (host.hidden) { stop(); return; }        // the viewer moved on
          if (--left > 0) { paint(); return; }
          stop();
          const det = await Details.get(next[0]).catch(() => null);
          if (det?.downloadURL) {
            host.hidden = true;
            this.start({ id: next[0], title: next[1], url: det.downloadURL });
          } else {
            cancel.remove();                           // nothing to play; say nothing
          }
        }, 1000);
      }
      return true;
    },

    /** Two-stage, buffer-preserving stall recovery. A full `recover()` throws
        away the entire buffer and pays a fresh 302 + node handshake, so a flaky
        connection thrashes if we do it on every 12s stall. Instead:
        (1) if bytes are STILL arriving (networkState LOADING + buffered end
            advancing), just wait — the download is healthy, don't touch it;
        (2) otherwise try a lightweight nudge (currentTime += 0.1 + play), which
            often un-sticks a transient underrun WITHOUT dropping the buffer;
        (3) only if still stalled after a short window fall through to the full
            src-reset recover('stall'). */
    /** A `waiting` is not yet a stall. It used to run onStall() at once, and
        onStall's first step is a seek (the nudge) — so a long seek, which on a
        television legitimately waits seconds for a new byte range, was nudged,
        then reset, then the reset's own `waiting` nudged again: measured on a
        Samsung S90C (Tizen 9.0), 2026-10-03, a seek to the last five seconds
        of a film looped emptied/loadstart/stalled and never played them. Give
        it a grace period first — longer around a seek — and ignore the events
        a reset causes. */
    armStall() {
      if (Date.now() < (this.recoveringUntil || 0)) return;
      clearTimeout(this.stallTimer);
      const video = $('video');
      const nearSeek = video.seeking || Date.now() - (this.lastSeekAt || 0) < 10000;
      this.stallTimer = setTimeout(() => this.onStall(), nearSeek ? 10000 : 4000);
    },

    onStall() {
      clearTimeout(this.stallTimer);
      const video = $('video');
      if (!this.ctx || !video.src) return;
      if (!video.paused && video.readyState >= 3) return;   // it recovered on its own
      const bufferedEnd = video.buffered.length
        ? video.buffered.end(video.buffered.length - 1) : 0;
      // Stage 1 — bytes still flowing and the buffer is growing: extend, wait.
      if (video.networkState === HTMLMediaElement.NETWORK_LOADING &&
          bufferedEnd > (this._lastBufferedEnd || 0) + 0.01) {
        this._lastBufferedEnd = bufferedEnd;
        this.stallTimer = setTimeout(() => this.onStall(), 2000);
        return;
      }
      this._lastBufferedEnd = bufferedEnd;
      // Stage 2 — cheap nudge (no buffer drop, no fresh 302).
      try { video.currentTime = video.currentTime + 0.1; } catch { /* seeking not ready */ }
      video.play().catch(() => { /* user-gesture rules; controls remain */ });
      // Stage 3 — still stuck after a short window → full buffer-dropping reset.
      this.stallTimer = setTimeout(() => this.recover('stall'), 4000);
    },

    tried: new Map(),
    /** The next copy of this film to try, or null: at most CopyPlan.most, never in
     *  a room (the host's copy is the rule, Decision 143). */
    async nextCopy(id, url, only) {
      const tried = this.tried.get(id) || new Set();
      const at = Versions.parse(url);
      if (at) tried.add(CopyPlan.key(at));
      this.tried.set(id, tried);
      if (tried.size > CopyPlan.most) return null;
      const all = await Versions.list(id);
      const det = await Details.get(id).catch(() => null);
      const plan = CopyPlan.order(all, at ? CopyPlan.key(at) : '', det?.runtimeSeconds || null, tried);
      return plan.find(v => !only || only(v)) || null;
    },
    switchCopy(c, alt, startAt) {
      const { id, title, queue, queueIndex, persist, muted, list, lineup } = c;
      const url = Versions.url(alt.item, alt.name);
      this.rescued = { id, url };
      return this.start({ id, title, url, queue, queueIndex, persist, muted, list, lineup, startAt });
    },
    /** The file would not start. The network being down is not the copy's fault. */
    async copyFailed(c, url) {
      const answered = await API.fileAnswers(url);
      if (this.ctx !== c || !$('player').open) return;
      if (!answered) { this.recover('error'); return; }
      const alt = await this.nextCopy(c.id, url);
      if (this.ctx !== c) return;
      if (alt) { this.switchCopy(c, alt, 0); return; }
      const e = $('player-error');
      e.textContent = 'No version of this film on archive.org would play. Try again later.';
      e.hidden = false;
    },
    async noPicture(id, title, url, room) {
      const c = this.ctx;
      if (!room) {
        const alt = await this.nextCopy(id, url, v => /H\.264/.test(v.format));
        if (alt && this.ctx === c && c?.id === id) return this.switchCopy(c, alt, $('video').currentTime || 0);
      }
      if (this.ctx?.id !== id) return;
      const e = $('player-error');
      e.textContent = "This version's picture doesn't play in this browser. " +
        'Safari or the Archive Watch app may play it.';
      e.hidden = false;
    },
    recover(kind) {
      const video = $('video');
      if (!this.ctx || !video.src) return;
      // Re-entrancy: clearing src fires an `error` and `emptied` of its own,
      // and onerror is recover('error') — a reset must not trigger a reset.
      if (Date.now() < (this.recoveringUntil || 0)) return;
      this.recoveringUntil = Date.now() + 10000;   // its own emptied/waiting are not stalls
      // A seek still waiting for metadata is the film's place: onStall's nudge
      // leaves currentTime at 0.1 on an element that has loaded nothing.
      const t = this.seekAt || video.currentTime || 0;
      this.persist();
      const src = video.src;
      // A FULL reload, and the seek waits for metadata (seekWhenLoaded).
      video.removeAttribute('src');
      video.load();
      video.src = src;
      video.load();
      this.seekWhenLoaded(t);
      video.play().catch((err) => {
        if (err.name === 'AbortError') return;      // another load replaced this one
        const e = $('player-error');
        e.textContent = `Playback ${kind === 'stall' ? 'stalled' : 'failed'} — ` +
          'tap play to retry, or try again in a moment.';
        e.hidden = false;
      });
    },

    persist() {
      const video = $('video');
      // AN EPHEMERAL LINEUP ENTERS THE HISTORY after a title has run 60 s,
      // with no resume position, so Continue Watching never sees it
      // (TV-DESIGN §5.6, the tvOS rule since 2026-08-15). A commercial is
      // not a film anyone watched.
      if (this.ctx?.lineup && !this.ctx.remembered && video.currentTime >= 60
          && !/Commercial break/.test(this.ctx.title || '')) this.remember();
      if (!this.ctx || this.ctx.persist === false) return;
      if (!video.duration || !isFinite(video.duration)) return;
      DB.saveProgress(this.ctx.id, video.currentTime, video.duration, this.ctx.title)
        .catch(() => {});
    },

    /** Write the history record now, keeping any resume position it had. */
    async remember() {
      if (!this.ctx) return;
      const { id, title } = this.ctx;
      this.ctx.remembered = true;
      const prior = await DB.progressFor(id).catch(() => null);
      await DB.saveProgress(id, prior?.position || 0, prior?.duration || 0,
                            (title || '').replace(/ · .*$/, '')).catch(() => {});
    },

    /** Show the title/description overlay and mirror the native controls'
        activity timer: visible on pointer/touch activity and while paused,
        auto-hiding ~3.2s after the last interaction during playback. HTML5
        `<video controls>` exposes no controls-visibility event, so we mirror
        the same user-activity signal the browser uses (web-platform idiom). */
    overlayHideTimer: null,
    syncOverlay() {
      const ov = $('player-overlay');
      const video = $('video');
      if (!ov) return;
      const show = () => {
        ov.classList.remove('hidden');
        clearTimeout(this.overlayHideTimer);
        if (!video.paused) {
          this.overlayHideTimer = setTimeout(() => ov.classList.add('hidden'), 3200);
        }
      };
      if (!this._overlayBound) {
        this._overlayBound = true;
        const stage = ov.parentElement;
        ['pointermove', 'pointerdown', 'touchstart'].forEach(ev =>
          stage.addEventListener(ev, show, { passive: true }));
        video.addEventListener('pause', show);   // controls stay up while paused
        video.addEventListener('play', show);     // then auto-hide via the timer
      }
      show();
    },

    /** Closes, and takes its history entry with it. Resolves once the entry
     *  is gone, for a caller that goes somewhere next. */
    close() {
      const video = $('video');
      const wasRoom = $('player').open && this.ctx?.room;
      this.moving = null;
      this.persist();
      if (this.ctx) syncNudge();
      clearInterval(this.saveTimer);
      clearInterval(this.watchdog);
      clearTimeout(this.stallTimer);
      clearTimeout(this.overlayHideTimer);
      clearInterval(this.countdown);   // an autoplay timer must not outlive the player
      this.countdown = null;
      $('player-endcard').hidden = true;
      $('player-note').hidden = true;
      TogetherView.stop();   // closing the player leaves the room (A16)
      this.seekWhenLoaded(0);
      video.pause();
      video.removeAttribute('src');
      video.load();
      $('player').close();
      if (wasRoom) TogetherView.offerRejoin();
      if (!history.state?.player) return Promise.resolve();
      return new Promise(resolve => {
        addEventListener('popstate', () => resolve(), { once: true });
        history.back();
      });
    },
  };

  /** THE NARROW INTERFACE THE SMART-TV LAYER DRIVES (TV-DESIGN §7.7). tv.js
   *  feature-detects it; nothing on the web reads it. It exists because this
   *  file is one closure and the TV's Player Options need the player's own
   *  verbs — the next episode, the channel above, the film's other copies —
   *  rather than a second copy of them in tv.js. */
  window.AWPlayer = {
    ctx: () => Player.ctx,
    canStep(d) {
      const c = Player.ctx;
      if (!c?.queue || c.channel) return false;
      const i = c.queueIndex + d;
      return i >= 0 && i < c.queue.length;
    },
    step(d) {
      if (!this.canStep(d)) return false;
      const c = Player.ctx;
      Player.persist();
      Player.goTo(c, c.queueIndex + d, d).then(moved => {
        if (!moved && c.list) Player.flashNote(LIST_STUCK);
      });
      return true;
    },
    /** "3 of 12" in a playlist of two or more; otherwise empty. */
    position() {
      const c = Player.ctx;
      return c?.list && c.queue.length > 1 ? `${c.queueIndex + 1} of ${c.queue.length}` : '';
    },
    surf: d => ChannelsView.surf(d),
    remember: () => Player.remember(),
    /** Leave the player the way the close button does: progress saved, the
     *  stream stopped, timers and the room left behind. */
    close: () => Player.close(),
    openTitle() {
      const id = Player.ctx?.id;
      if (!id) return;
      Player.close().then(() => { location.hash = `#/item/${encodeURIComponent(id)}`; });
    },
    versions: id => Versions.list(id),
    copyLabel: v => Versions.label(v),
    chosenCopy: id => Versions.chosen(id),
    /** Switch copy mid-film, at the same second. */
    async chooseCopy(v) {
      const c = Player.ctx;
      if (!c) return;
      Versions.choose(c.id, v);
      const det = await Details.get(c.id).catch(() => null);
      const url = Versions.preferred(c.id, det?.downloadURL);
      if (!url) return;
      Player.start({ id: c.id, title: c.title, url,
                     startAt: Player.seekAt || $('video').currentTime || 0,
                     persist: c.persist, queue: c.queue, queueIndex: c.queueIndex, list: c.list });
    },
    get autoplay() { return Prefs.autoplay; },
    set autoplay(v) { Prefs.autoplay = v; },
  };

  /* ---------------------------------------------------------------- *
   * Boot                                                              *
   * ---------------------------------------------------------------- */
  async function boot() {
    $('player-close').onclick = () => Player.close();
    $('player').addEventListener('cancel', e => { e.preventDefault(); Player.close(); });
    // Back with the player open closes it (its entry is the one just left).
    addEventListener('popstate', () => {
      if ($('player').open && !history.state?.player) Player.close();
    });
    // A reload left the player's mark on this entry and no player.
    if (history.state?.player) history.replaceState({ ...history.state, player: false }, '');
    Place.watch();
    $('party-start').onclick = () => { Player.bless(); Party.press(); };
    $('channels-create').onclick = () => ChannelsView.createDialog();
    $('channels-arrange').onclick = () => ChannelsView.arrangeDialog();
    // iOS Safari shows a pressed state only where something listens for touch.
    document.addEventListener('touchstart', () => {}, { passive: true });

    // Playback speed (persisted) + Picture-in-Picture (Chrome and Safari APIs).
    $('player-rate').onchange = () => {
      const rate = Number($('player-rate').value) || 1;
      $('video').playbackRate = rate;
      saveRate(rate);
    };
    const video = $('video');

    /* Owner: "I don't want controls that are native on specific platforms to
       show twice (once in the web chrome and once in the native video
       player)... it can get confusing with doubled up controls".

       We ship <video controls> by WEB-DESIGN 5.1, so the browser draws its own
       control set and our bar must never repeat what is already in it. What is
       in it differs per engine, and this was MEASURED rather than assumed:

         Chrome (macOS, on the glass): the overflow menu carries Captions and
           Playback speed. There is NO picture-in-picture button in the bar --
           Chrome puts PiP in the right-click context menu only.
         Safari (macOS / iPadOS, owner's report, which is what started this):
           the bar carries a PiP button AND a settings menu with speed.
         Firefox: speed lives in the right-click menu and PiP is its own hover
           overlay, so neither is a visible control in the bar -- ours stay.

       Hence PiP splits on the WebKit presentation-mode API, and speed is the
       browser's job wherever a Chromium overflow menu or a WebKit settings
       menu exists. */
    const native = nativeControlSet(video, document);

    // Speed persists across films whether the viewer sets it in our control or
    // in the browser's. Without this, hiding our select would still force the
    // stored rate on every open and silently undo a native speed change.
    video.addEventListener('ratechange', () => {
      // A room nudges the rate to 0.97/1.03 to stay in step; saving that
      // made the viewer's NEXT films play 3% off speed.
      // A room's own 1x (set before the session exists) is not a choice either.
      if (TogetherView.session || Player.ctx?.room) return;
      const r = video.playbackRate;
      if (r > 0) saveRate(r);
    });
    $('player-rate').hidden = native.speed;

    // Shown only where the browser's own bar has no PiP button.
    if (native.canPiP && !native.pip) {
      $('player-pip').hidden = false;
      $('player-pip').onclick = () => {
        if (document.pictureInPictureElement) {
          document.exitPictureInPicture().catch(() => {});
        } else {
          video.requestPictureInPicture().catch(() => {});
        }
      };
    }

    // Preferences (Library; a television's Settings). Toggling re-renders Home rather than
    // waiting for a reload, so the effect of the switch is immediately visible
    // -- a setting whose result you cannot see is a setting you cannot trust.
    const autoBox = $('pref-autoplay');
    if (autoBox) {
      autoBox.checked = Prefs.autoplay;
      autoBox.onchange = () => { Prefs.autoplay = autoBox.checked; };
    }

    const adsBox = $('pref-commercials');
    if (adsBox) {
      adsBox.checked = Prefs.commercials;
      adsBox.onchange = () => { Prefs.commercials = adsBox.checked; };
    }

    const hideWatched = $('pref-hide-watched');
    if (hideWatched) {
      hideWatched.checked = Watched.on;
      hideWatched.onchange = async () => {
        Watched.on = hideWatched.checked;
        await Watched.refresh();
        Home.rendered = false;
        Home.render();
      };
    }
    Watched.refresh();

    Categories.load();

    // CONNECTIVITY NOTICE, informational only: it never gates playback or
    // hides content (Decision 099). Restored 2026-10-03 — the wiring was lost
    // in 5147341cd and the banner had not shown since; Samsung's checklist
    // (CO-CN-02) requires a message when the network is lost.
    const netBanner = $('net-banner');
    if (netBanner) {
      const paint = () => { netBanner.hidden = navigator.onLine !== false; };
      addEventListener('online', paint);
      addEventListener('offline', paint);
      paint();
    }

    showAppBanner();     // once at boot, never per navigation

    try {
      await Data.load();
    } catch (err) {
      $('boot').hidden = true;
      console.warn('[catalog]', err);
      showFailure($('apperror'), "The catalog couldn't load.", () => location.reload());
      document.documentElement.dataset.catalog = 'failed';
      return;
    }
    $('boot').hidden = true;
    window.addEventListener('hashchange', route);
    route();
    // tv.js waits on this: a cold index can take longer than any fixed wait.
    Data.episodesReady.then(() => { document.documentElement.dataset.catalog = 'ready'; });

    // Cold-resume refresh: a tab or installed PWA left open for days otherwise
    // renders forever from the rows parsed at first boot. Never re-render while
    // the player is open — that would interrupt playback; the data still
    // updates and the next route() picks it up.
    let resuming = false;
    let swRegistration = null;
    const resumeRefresh = async () => {
      if (resuming || document.visibilityState !== 'visible') return;
      resuming = true;
      try {
        swRegistration?.update().catch(() => {});   // pick up a new build
        if (await Data.reloadIfStale()) {
          // Every surface drawn once from the old rows draws again from the
          // new ones on its next visit.
          Home.rendered = false;
          Cartoons.rendered = false;
          ChannelsView.built = false;
          ChannelsView.data = null;
          ChannelsView.schedule = null;
          $('channels-error').hidden = true;
          if (!$('player').open) route();
        }
      } finally {
        resuming = false;
      }
    };
    document.addEventListener('visibilitychange', resumeRefresh);
    window.addEventListener('pageshow', resumeRefresh);
    window.addEventListener('online', resumeRefresh);

    // Packaged TV apps (file://) ship their shell inside the package and have
    // no sw.js — registering would only produce a rejected promise.
    if ('serviceWorker' in navigator && /^https?:$/.test(location.protocol)) {
      navigator.serviceWorker.register('sw.js').then(reg => {
        // Long-open tabs never re-check for a new worker on their own. Ask on
        // every resume (cheap — the browser 304s), alongside the catalog reload.
        swRegistration = reg;
        // When a new worker takes over, the page is still running the OLD code.
        // Reload once so they match — but NEVER mid-film: the player dialog
        // holds the video, and reloading would kill playback. A user who is
        // watching gets the new build on their next visit instead.
        // Only a REPLACED worker means old code: on a first visit
        // clients.claim() fires controllerchange too, and reloading then
        // wiped whatever the visitor had started typing (a room code).
        const hadController = !!navigator.serviceWorker.controller;
        let reloading = false;
        navigator.serviceWorker.addEventListener('controllerchange', () => {
          if (!hadController || reloading || $('player').open) return;
          reloading = true;
          location.reload();
        });
      }).catch(() => { /* http or old browser */ });
    }
  }

  boot();
})();

/* ── page-view counter ───────────────────────────────────────────────────
   First-party and aggregate-only: the endpoint is ours, and the only thing it
   can store is `day | path-shape | count`. No cookie, no session, no id, no
   IP, no referrer, no user agent — nothing joinable to a person or to a second
   visit, including by us. See privacy.html and worker/src/index.js.

   ONE BEACON PER VISIT, not one per route (owner, 2026-11-23: "We should not
   be anywhere close to the limits on any plan if we are using them
   correctly"). Counts gather in memory and go once, with sendBeacon, when the
   page is hidden or left: { visit, routes: { "/item": 3 }, titles: [...] }.
   Routes are keyed by SURFACE, so a film id is only ever in `titles`, which
   carries what the per-route beacon always recorded. Every failure is
   swallowed: a counter is never worth a broken page. */
// Set by tools/set_counter_origin.py after `wrangler deploy` prints the URL.
// Empty means the counter is not deployed, and then nothing is sent at all.
const AW_BEACON_ORIGIN = "https://archivewatch-pulse.benwilkoff.workers.dev";
// /beacon/v2, not /beacon: a Worker that predates batching answers this path
// from its root handler and writes nothing, rather than counting the body as "/".
const AW_BEACON = AW_BEACON_ORIGIN ? `${AW_BEACON_ORIGIN}/beacon/v2` : "";
const AW_TITLE_CAP = 20;
let awVisit = 1, awRoutes = {}, awTitles = new Map();
/* THE PACKAGED APPS MUST NEVER BEACON. privacy.html says, in these words,
   "The apps collect nothing at all. The website keeps one aggregate counter" —
   so the counter is a property of the WEBSITE, and the same watch.js shipped
   inside the Tizen .wgt (and the webOS .ipk) would otherwise quietly make that
   sentence false. It is not enough that CORS rejects the response: a simple
   POST is still SENT, and the row is still written.
   Guarded on the protocol, the same way service-worker registration is — a
   packaged app runs from file://, the website does not. */
function awOnWebsite() {
  return /^https?:$/.test(location.protocol);
}
function awCount(p, kind) {
  if (!AW_BEACON || !awOnWebsite()) return;
  const surface = "/" + (p.split("?")[0].split("/")[1] || "");
  awRoutes[surface] = (awRoutes[surface] || 0) + 1;
  if (!/^\/(item|series)\/[^/]+\/?$/.test(p)) return;
  const key = `${p}|${kind || ""}`;
  if (!awTitles.has(key) && awTitles.size >= AW_TITLE_CAP) awFlush();
  const t = awTitles.get(key) || (kind ? { p, k: kind, n: 0 } : { p, n: 0 });
  t.n++;
  awTitles.set(key, t);
}
function awFlush() {
  if (!AW_BEACON || !awOnWebsite()) return;
  if (!awVisit && !Object.keys(awRoutes).length && !awTitles.size) return;
  const body = JSON.stringify({ visit: awVisit, routes: awRoutes, titles: [...awTitles.values()] });
  awVisit = 0; awRoutes = {}; awTitles = new Map();
  try {
    if (navigator.sendBeacon && navigator.sendBeacon(AW_BEACON, body)) return;
    fetch(AW_BEACON, { method: "POST", mode: "cors", keepalive: true, cache: "no-store",
                       headers: { "Content-Type": "text/plain" }, body })
      .catch(() => {});
  } catch (_) {}
}
/* This is a HASH router, so `location.pathname` is "/" on every surface — it
   was sending that, which made every route change look like a view of the home
   page and made the per-surface breakdown impossible. Send the hash route
   instead and let the worker shape it. */
function awRoute() {
  const h = (location.hash || "").replace(/^#/, "");
  const r = h.startsWith("/") ? h : (location.pathname || "/");
  // A SHARED PLAYLIST IS CARRIED IN ITS OWN URL, so the raw route contains the
  // viewer's entire list. Sending that would hand our counter the very thing
  // privacy.html promises we never receive — and would give it one distinct
  // path per playlist, which is not a measurement of anything. The blob is
  // dropped HERE, in the browser, rather than trusting the worker to discard
  // what it should never have been given.
  if (r.startsWith("/list/")) return "/list";
  // Neither is a surface: a query is what someone typed (#/search?q=…), and
  // a room code is a key to somebody's show.
  const path = r.split("?")[0];
  return path.startsWith("/together/") ? "/together" : path;
}
/* A VISIT and a ROUTE VIEW are different things and must never be added
   together: one page load that walks six surfaces is one visit and seven
   route views. `visit: 1` rides only the first beacon of a page load so the
   dashboard can say both, rather than reporting navigation as audience. */
awCount(awRoute());
addEventListener("hashchange", () => awCount(awRoute()));
addEventListener("pagehide", awFlush);
document.addEventListener("visibilitychange", () => {
  if (document.visibilityState === "hidden") awFlush();
});
