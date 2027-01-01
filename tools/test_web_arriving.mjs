// The Public Domain Day pages' script and the viewer's search over them (WEB-DESIGN 3.2b).
// Failing here means a page that says January 1 on January 2, or a film a visitor
// searches for by name that they cannot find.
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import assert from 'node:assert/strict';

const root = new URL('..', import.meta.url);
const Page = createRequire(import.meta.url)(new URL('arriving.js', root).pathname);

// January 1 has come when it has come across the continental US (08:00 UTC), on
// every device: the day the catalog and every app turn the class.
const before = new Date('2027-01-01T07:59:59Z'), after = new Date('2027-01-01T08:00:00Z');
assert.equal(Page.isOpen('2027-01-01', before), false, 'still December 31 on the Pacific coast');
assert.equal(Page.isOpen('2027-01-01', after), true, 'January 1 on the Pacific coast is the day');

const film = { hay: 'marius marcel pagnol a nous la liberte rene clair', kind: 'feature', ready: false };
assert.ok(Page.matches(film, 'À Nous', ''), 'accents do not matter');
assert.ok(Page.matches(film, 'clair liberté', ''), 'words in any order');
assert.ok(!Page.matches(film, 'clair karloff', ''), 'every word has to be there');
assert.ok(!Page.matches(film, '', 'ready'), 'a film without a copy is not under Playing January 1');
assert.ok(!Page.matches(film, '', 'cartoon'), 'a feature is not a cartoon');
const two = [{ title: 'b', date: '1931-01-02' }, { title: 'a', date: '1931-11-21' }];
assert.deepEqual(Page.order(two, 'title').map(f => f.title), ['a', 'b']);
assert.deepEqual(Page.order(two, 'date').map(f => f.title), ['b', 'a']);
assert.deepEqual(Page.order(two, '').map(f => f.title), ['b', 'a'], 'Best Known is the order it was built in');

const js = readFileSync(new URL('watch.js', root), 'utf8');
const cut = (a, b) => { const i = js.indexOf(a); assert.ok(i >= 0, a); return js.slice(i, js.indexOf(b, i)); };
const fold = cut('  function foldText(', '\n  }\n') + '\n  }\n';
const block = cut('  // --- arriving ---', '  // --- end arriving ---');
const V = new Function('PAGES_ROOT', 'card', `${fold}${block}; return { Arriving, foldText };`)('', () => ({}));
const list = { class: 1931, opens: '2027-01-01', films: [
  ['graft', 'Graft', null, 'graft boris karloff'],
  ['frankenstein', 'Frankenstein', null, 'frankenstein james whale boris karloff'],
  ['dr-jekyll-and-mr-hyde', 'Dr. Jekyll and Mr. Hyde', null, 'dr jekyll and mr hyde rouben mamoulian'],
  ['the-champ', 'The Champ', null, 'the champ king vidor'],
] };
const find = (q, now) => V.Arriving.find(list, V.foldText(q).split(/\s+/).filter(Boolean), now);
const eve = new Date('2026-12-31T12:00:00Z'), day = new Date('2027-01-01T12:00:00Z');
assert.equal(find('karloff', eve).films.length, 2);
assert.equal(find('karloff', eve).named, false, 'a player\'s films stay under the ones that play');
assert.equal(find('champ', eve).named, true, 'a film asked for by name stands first, article or not');
assert.equal(find('Dr. Jekyll', eve).films[0]?.[0], 'dr-jekyll-and-mr-hyde', 'punctuation does not hide a film');
assert.equal(find('karloff', eve).heading, 'Arriving January 1');
assert.ok(!/January/.test(find('karloff', day).heading), 'on the day it is no longer arriving');
assert.equal(find('...', eve).films.length, 0, 'punctuation alone matches nothing');
assert.match(readFileSync(new URL('sw.js', root), 'utf8'), /endsWith\('\/arriving\.json'\)/, 'the list is read fresh');
console.log('arriving pages and search: ok');

assert.equal(V.Arriving.open(list, before), false, 'the viewer agrees before the day');
assert.equal(V.Arriving.open(list, after), true, 'and on it');
const pd = new Function(`${cut('  const PublicDomainDay = {', '  // --- end public domain day ---')}; return PublicDomainDay;`)();
for (const [when, year] of [['2026-06-01T00:00:00Z', 1930], ['2027-01-01T00:00:00Z', 1930], ['2027-01-01T07:59:59Z', 1930],
  ['2027-01-01T08:00:00Z', 1931], ['2028-01-01T08:00:00Z', 1932]]) {
  assert.equal(pd.currentClass(new Date(when)), year, `the web's class at ${when}`);
}
console.log('PASS: the age line turns with the US new year');
