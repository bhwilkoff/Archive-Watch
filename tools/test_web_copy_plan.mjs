#!/usr/bin/env node
// Which copy plays when one will not: the web's CopyPlan, on the cases of Swift's
// (tools/test_copy_plan.py) and Kotlin's CopyPlanTest. Read out of the SHIPPED watch.js.
import { readFileSync } from 'node:fs';
const src = readFileSync(new URL('../watch.js', import.meta.url), 'utf8');
const m = src.match(/\/\/ --- copy plan ---\n([\s\S]*?)\n\s*\/\/ --- end copy plan ---/);
if (!m) { console.error('FAIL: the copy plan block was not found in watch.js'); process.exit(1); }
const CopyPlan = new Function(`${m[1]}; return CopyPlan;`)();
const v = (name, mb, original, item = 'film', seconds = 5400) =>
  ({ name, size: mb * 1e6, derivative: (original || name) !== name, item, other: item !== 'film',
     original: original || name, seconds });
const master = v('a.mp4', 2000), h264 = v('a.ia.mp4', 800, 'a.mp4'), small = v('a_512kb.mp4', 300, 'a.mp4');
const twin = v('b.ia.mp4', 700, 'b.mp4', 'twin', 5420), trailer = v('t.ia.mp4', 900, 't.mp4', 'other', 180);
const unknown = v('u.mp4', 900, 'u.mp4', 'other2', null), reel2 = v('reel2.mp4', 1900);
const all = [master, reel2, trailer, unknown, h264, twin, small];
const order = (f, t = [], pool = all) =>
  CopyPlan.order(pool, 'film/' + f, null, new Set(['film/' + f, ...t])).map(CopyPlan.key);
let bad = 0;
const check = (n, a, b) => { const ok = JSON.stringify(a) === JSON.stringify(b); if (!ok) bad++; console.log(ok ? 'PASS' : 'FAIL', n, ok ? '' : JSON.stringify(a)); };
check('a lighter copy, then another upload, then the rest', order('a.mp4'), ['film/a.ia.mp4', 'twin/b.ia.mp4', 'film/a_512kb.mp4']);
check('a tried copy is not tried again', order('a.mp4', ['film/a.ia.mp4', 'twin/b.ia.mp4']), ['film/a_512kb.mp4']);
check('a reel is never answered with another reel', order('reel2.mp4'), ['twin/b.ia.mp4']);
const huge = v('4k.ia.mp4', 3600, '4k.mp4', 'uhd', 5400);
check('a far heavier upload comes last', order('a.mp4', [], all.concat([huge])),
      ['film/a.ia.mp4', 'twin/b.ia.mp4', 'film/a_512kb.mp4', 'uhd/4k.ia.mp4']);
check('with no length, another upload is not guessed',
      CopyPlan.order([twin], 'film/gone.mp4', null, new Set(['film/gone.mp4'])).map(CopyPlan.key), []);
check('a trailer of the same name is never the film', order('a.mp4').includes('other/t.ia.mp4'), false);
check('lengths', ['5534.12', '1:32:14', '', 'x'].map(CopyPlan.seconds), [5534.12, 5534, null, null]);
process.exit(bad ? 1 : 0);
