// A link made on an Apple TV opens in somebody else's browser: the shipped watch.js must
// decode the committed link. tools/test_share_crossplatform.sh (on a Mac) holds the shipped
// Swift to that link's form.   node tools/test_share_blob.mjs
import { readFileSync } from "node:fs";
import assert from "node:assert/strict";

const src = readFileSync(new URL("../watch.js", import.meta.url), "utf8");
const body = src.slice(src.indexOf("const ShareList = {"));
const ShareList = eval("(" + body.slice(0, body.indexOf("\n  };") + 4).replace(/^const ShareList = /, "") + ")");
const blob = readFileSync(new URL("fixtures/share_blob.txt", import.meta.url), "utf8").trim();
const want = ["the-grapes-of-wrath-1940", "hog-wild_1930", "TheGeneral720p1926",
              "los-tallos-amargos-1956", "1912GeorgesMeliesALaConqueteDuPole"];
const pl = await ShareList.decode(blob);
assert.equal(pl.name, "Fordy Things");
assert.deepEqual(pl.ids, want);
console.log("PASS: watch.js decodes the committed Apple link");
