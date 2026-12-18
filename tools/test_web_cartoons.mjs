#!/usr/bin/env node
// Cartoon Mode's children's rule and rows, read out of the SHIPPED watch.js (every
// app's: KidsContent.swift, CartoonMode.kt, Roku's cartoonGroups).
import { readFileSync } from 'node:fs';
const src = readFileSync(new URL('../watch.js', import.meta.url), 'utf8');
const m = src.match(/\/\/ --- cartoon rules ---\n([\s\S]*?)\n\s*\/\/ --- end cartoon rules ---/);
if (!m) { console.error('FAIL: the cartoon rules block was not found'); process.exit(1); }
const R = new Function(`${m[1]}; return CartoonRules;`)();
const row = (id, title, year, o = {}) => { const r = [id, title, year, o.type || 'animation', 'p', 1, o.text || '', null, 1, 0, null, null, null, o.genres || 'Animation', o.color || 'c']; return r; };
const rows = [row('p1', 'Popeye the Sailor', 1936), row('p2', 'Patriotic Popeye', 1957), row('p3', 'Popeye Meets Sindbad', 1936),
  row('health', "Linda's Film on Menstruation", 1974), row('sexed', 'About Conception and Contraception', 1973),
  row('oscar', 'Oscar Goes Home', 1950), row('war', 'Tulips Shall Grow', 1942, { genres: 'Animation|War' }),
  row('film', 'Popeye the Feature', 1936, { type: 'feature-film' }), row('warner', 'A Warner Cartoon', 1940)];
const pool = R.pool(rows, r => r[5] === 1, () => true);
const ids = pool.map(x => x.r[0]).join(',');
let bad = 0; const check = (ok, n) => { if (!ok) bad++; console.log(ok ? 'PASS' : 'FAIL', n); };
check(!/health|sexed/.test(ids), 'a health or sex-education film is never on the page (' + ids + ')');
check(!ids.includes('war,') && ids.includes('warner'), 'a war film is left out; "Warner" is not a war');
check(!ids.includes('film'), 'only animation');
const shelves = R.shelves(pool);
check(shelves.some(([n, r]) => n === 'Popeye' && r.length === 3), 'three films make a character row');
check(!R.holds({ t: R.text(row('o', 'Oscar Goes Home', 1950)), r: [] }, { words: ['car'] }), '"car" is not found inside "Oscar"');
check(R.holds({ t: R.text(row('c', 'Two Cars Race', 1950)), r: [] }, { words: ['car'] }), 'a plural is the word');
check(R.pool(rows, () => true, r => r[0] !== 'p1').every(x => x.r[0] !== 'p1'), 'control: a title that may not be recommended is out');
process.exit(bad ? 1 : 0);
