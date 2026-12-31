// Runs before the page's own scripts when its pictures are taken (tools/shots.json). The lane empties
// localStorage itself; this empties the library too, so a list made for one picture is not in the next.
try { indexedDB.deleteDatabase('archivewatch'); } catch (e) {}

// The channel schedule is committed for the days around its own date. A picture's clock is fixed
// (tools/shots.json), so the same schedule is moved onto that day; without this the guide is empty.
(() => {
  const real = window.fetch;
  window.fetch = async (resource, ...rest) => {
    const answer = await real.call(window, resource, ...rest);
    if (!String(resource.url || resource).includes('channel-schedule.json')) return answer;
    const schedule = await answer.json();
    const day = 86400000;
    for (const channel of schedule.channels) {
      const keys = Object.keys(channel.days).sort();
      const shift = (Math.floor(Date.now() / day) - 1) * day - Date.parse(`${keys[0]}T00:00:00Z`);
      channel.days = Object.fromEntries(keys.map(k => [
        new Date(Date.parse(`${k}T00:00:00Z`) + shift).toISOString().slice(0, 10),
        { ...channel.days[k], start: channel.days[k].start + shift / 1000 },
      ]));
    }
    return new Response(JSON.stringify(schedule), { headers: { 'content-type': 'application/json' } });
  };
})();
