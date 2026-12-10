/* Samsung's Caption and TTS (Voice Guide) support in tv.js, run against the
   REAL source. Seller Office requires both before an app may go to FCC model
   groups. The block from `var cueEl` to the end-card helper is lifted out of
   tv.js and run with a stand-in for webapis.tvinfo, so the TV's caption menu
   can be switched the way a Samsung tester switches it.

   Run: node tools/test_tv_accessibility.mjs */
import fs from 'fs';

const src = fs.readFileSync(new URL('../tv.js', import.meta.url), 'utf8');
const start = src.indexOf('  var cueEl = null, cueTrack = null;');
const end = src.indexOf('  /** The end-of-film card owns the keys');
if (start < 0 || end < 0) { console.log('FAIL  could not find the subtitle block in tv.js'); process.exit(1); }
const block = src.slice(start, end);
const FOCUSABLE = (src.match(/const FOCUSABLE = \[([\s\S]*?)\]\.join/) || [])[1];
if (!FOCUSABLE) { console.log('FAIL  could not find FOCUSABLE in tv.js'); process.exit(1); }

let pass = 0, fail = 0;
function check(label, got, want) {
  const ok = JSON.stringify(got) === JSON.stringify(want);
  console.log(`${ok ? 'PASS' : 'FAIL'}  ${label}  (got ${JSON.stringify(got)}, want ${JSON.stringify(want)})`);
  ok ? pass++ : fail++;
}

// ---- a small DOM ----
function makeEl(tag, opts = {}) {
  const attrs = { ...(opts.attrs || {}) };
  const props = {};
  return {
    tagName: tag.toUpperCase(), textContent: opts.text || '', labels: opts.labels || null,
    className: '', hidden: false, children: [], dataset: {},
    style: { setProperty(k, v) { props[k] = v; }, removeProperty(k) { delete props[k]; }, props },
    getAttribute: k => (k in attrs ? attrs[k] : null),
    setAttribute: (k, v) => { attrs[k] = String(v); },
    removeAttribute: k => { delete attrs[k]; },
    hasAttribute: k => k in attrs,
    matches: sel => (sel === '.hero-cta' ? (attrs.class || '') === 'hero-cta' : false),
    closest: sel => (sel === '.hero-copy' ? opts.copy || null : null),
    querySelector: () => null,
    replaceChildren(...k) { this.children = k; },
    appendChild(c) { this.children.push(c); return c; },
    contains(c) { return this.children.includes(c); },
    attrs,
  };
}

function run(capMenu, nodes = []) {
  const listeners = {}, registered = [];
  const keys = {};
  Object.keys(capMenu || {}).forEach(k => { keys[k] = k; });
  const window = capMenu === null ? {} : {
    webapis: { tvinfo: {
      TvInfoMenuKey: keys,
      getMenuValue: k => capMenu[k],
      addCaptionChangeListener: (k, f) => { listeners[k] = f; return 1; },
      registerInAppCaptionControl: b => registered.push(b),
    } },
  };
  const docListeners = {};
  const document = {
    hidden: false,
    createElement: tag => makeEl(tag),
    querySelectorAll: () => nodes,
    addEventListener: (t, f) => { docListeners[t] = f; },
  };
  let video = null;
  const api = new Function('window', 'document', 'FOCUSABLE', 'activeVideo',
    block + '\nreturn { applySubtitles, spokenName, labelForVoiceGuide, installCaptionSettings, getCueEl: () => cueEl };')(
    window, document, FOCUSABLE, () => video);
  return { api, listeners, registered, docListeners, setVideo: v => { video = v; } };
}

function makeVideo(item, tracks) {
  const stage = makeEl('div');
  return {
    dataset: { awItem: item },
    parentElement: stage,
    textTracks: tracks.map(t => ({ kind: 'subtitles', mode: 'disabled', activeCues: [], addEventListener() {}, removeEventListener() {}, ...t })),
  };
}

const CAP = {
  CAPTION_ONOFF_KEY: 1, CAPTION_FONT_SIZE_KEY: 4, CAPTION_FONT_STYLE_KEY: 0,
  CAPTION_FG_COLOR_KEY: 6, CAPTION_FG_OPACITY_KEY: 0, CAPTION_BG_COLOR_KEY: 5,
  CAPTION_BG_OPACITY_KEY: 2, CAPTION_EDGE_TYPE_KEY: 4, CAPTION_EDGE_COLOR_KEY: 0,
};

// ---- CAPTION: the TV switch on turns subtitles on, English first ----
{
  const t = run({ ...CAP });
  const v = makeVideo('film-a', [{ language: 'fr', label: 'French' }, { language: 'en', label: 'English' }]);
  t.setVideo(v);
  t.api.installCaptionSettings();
  t.api.applySubtitles(v);
  check('TV caption ON picks the English track', v.dataset.awSub, '1');
  check('...and runs it hidden so tv.js draws it', v.textTracks.map(x => x.mode), ['disabled', 'hidden']);
  check('the app tells the set it controls captions', t.registered, [true]);
  const s = t.api.getCueEl().style.props;
  check('Caption Settings: extra large is 1.5x', s['--cue-scale'], '1.5');
  check('Caption Settings: yellow text, solid', s['--cue-fg'], 'rgba(255,255,0,1)');
  check('Caption Settings: blue box, translucent', s['--cue-bg'], 'rgba(0,0,255,0.5)');
  check('Caption Settings: drop shadow edge', s['--cue-edge'], '3px 3px 4px rgba(0,0,0,1)');

  // The tester turns the TV's Caption switch off while the film plays.
  const off = run({ ...CAP, CAPTION_ONOFF_KEY: 0 });
  off.setVideo(v);
  off.api.applySubtitles(v);
  check('TV caption OFF turns them off', v.dataset.awSub, '-1');
  check('...every track disabled', v.textTracks.map(x => x.mode), ['disabled', 'disabled']);
}

// ---- CAPTION: the change listener re-applies while a film plays ----
{
  const menu = { ...CAP, CAPTION_ONOFF_KEY: 0 };
  const t = run(menu);
  const v = makeVideo('film-b', [{ language: 'en', label: 'English' }]);
  t.setVideo(v);
  t.api.installCaptionSettings();
  t.api.applySubtitles(v);
  check('starts off with the TV switch off', v.dataset.awSub, '-1');
  menu.CAPTION_ONOFF_KEY = 1;
  t.listeners.CAPTION_ONOFF_KEY('CAPTION_ONOFF_KEY');
  check('switching the TV caption on mid-film shows them', v.dataset.awSub, '0');
  menu.CAPTION_FONT_SIZE_KEY = 1;
  t.listeners.CAPTION_FONT_SIZE_KEY('CAPTION_FONT_SIZE_KEY');
  check('changing the size mid-film restyles', t.api.getCueEl().style.props['--cue-scale'], '0.75');
}

// ---- CAPTION: a viewer's own pick in Player Options holds for that film ----
{
  const t = run({ ...CAP, CAPTION_ONOFF_KEY: 0 });
  const v = makeVideo('film-c', [{ language: 'en', label: 'English' }]);
  t.setVideo(v);
  t.api.applySubtitles(v);            // first sight of the film's tracks
  v.dataset.awSub = '0';               // then the viewer picks English in Player Options
  v.dataset.awSubPicked = 'film-c';
  t.api.applySubtitles(v);
  check("the viewer's pick beats the TV switch for this film", v.dataset.awSub, '0');
}

// ---- CONTROL: no webapis (webOS, the browser) leaves the old behaviour ----
{
  const t = run(null);
  const v = makeVideo('film-d', [{ language: 'en', label: 'English', mode: 'showing' }]);
  t.setVideo(v);
  t.api.installCaptionSettings();
  t.api.applySubtitles(v);
  check('without webapis the page default stands (English showing)', v.dataset.awSub, '0');
}

// ---- VOICE GUIDE: names that read badly get a clean label ----
{
  const copy = { querySelector: s => (s === '.hero-title' ? { textContent: 'The Last of the Mohicans' } : s === '.hero-meta' ? { textContent: '1920' } : null) };
  const play = makeEl('button', { text: '▶ Play' });
  const fav = makeEl('button', { text: '♥ Favorited' });
  const copyBtn = makeEl('button', { text: '✓ Default copy' });
  const hero = makeEl('a', { text: 'Details', attrs: { class: 'hero-cta', href: '#/item/x' }, copy });
  const search = makeEl('input', { attrs: { placeholder: 'Title, cast or director' } });
  const card = makeEl('a', { text: 'Undercover Agent 1939' });
  const own = makeEl('button', { text: '▶', attrs: { 'aria-label': 'Play film' } });
  const t = run({ ...CAP }, [play, fav, copyBtn, hero, search, card, own]);
  t.api.labelForVoiceGuide();
  check('"▶ Play" is read as Play', play.getAttribute('aria-label'), 'Play');
  check('"♥ Favorited" is read with its state', fav.getAttribute('aria-label'), 'Favorited, selected');
  check('"✓ Default copy" is read with its state', copyBtn.getAttribute('aria-label'), 'Default copy, selected');
  check('the marquee says which film', hero.getAttribute('aria-label'), 'The Last of the Mohicans, 1920, Details');
  check('the search box has a name', search.getAttribute('aria-label'), 'Title, cast or director');
  check('a card that reads well is left alone', card.getAttribute('aria-label'), null);
  check("the page's own label is never overwritten", own.getAttribute('aria-label'), 'Play film');
  // The button's text changes back: the label follows.
  fav.textContent = '♡ Favorite';
  t.api.labelForVoiceGuide();
  check('a relabelled button follows its new text', fav.getAttribute('aria-label'), 'Favorite');
  play.textContent = 'Resume';
  t.api.labelForVoiceGuide();
  check('a label no longer needed is removed', play.getAttribute('aria-label'), null);
}

console.log(`\n${pass} passed, ${fail} failed`);
process.exit(fail ? 1 : 0);
