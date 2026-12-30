// Runs before the page's own scripts when its pictures are taken (tools/shots.json). The lane empties
// localStorage itself; this empties the library too, so a list made for one picture is not in the next.
try { indexedDB.deleteDatabase('archivewatch'); } catch (e) {}
