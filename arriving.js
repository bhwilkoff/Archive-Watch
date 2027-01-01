/* The Public Domain Day pages (WEB-DESIGN 3.2b): the date's sentences change on
   January 1 without a deploy, and the list can be searched, narrowed, and sorted.
   It never adds a way to play anything; only a build on or after the day does. */
'use strict';

const Arriving = {
  /** January 1 across the continental US (08:00 UTC), the day every app turns the class. */
  isOpen(opens, now) {
    const [y, m, d] = opens.split('-').map(Number);
    return (now || new Date()) >= Date.UTC(y, m - 1, d, 8);
  },
  fold(s) {
    return s.toLowerCase().normalize('NFD').replace(/\p{M}/gu, '').replace(/['’]/g, '')
      .replace(/[^\p{L}\p{N}_]+/gu, ' ').trim();
  },
  /** Every typed word has to be there. `film` is {hay, kind, ready}. */
  matches(film, q, kind) {
    if (kind && (kind === 'ready' ? !film.ready : film.kind !== kind)) return false;
    return Arriving.fold(q).split(' ').every(w => film.hay.includes(w));
  },
  order(films, sort) {
    const by = { title: f => f.title, date: f => f.date + f.title }[sort];
    if (!by) return films.slice();
    return films.slice().sort((a, b) => (by(a) < by(b) ? -1 : by(a) > by(b) ? 1 : 0));
  },
};

if (typeof document !== 'undefined') {
  const root = document.documentElement;
  const turn = () => {
    if (!Arriving.isOpen(root.dataset.opens)) return;
    for (const el of document.querySelectorAll('[data-after]')) {
      el.textContent = el.dataset.after;
      el.removeAttribute('data-after');
    }
  };
  turn();
  document.addEventListener('visibilitychange', turn);

  const form = document.querySelector('.find');
  if (form) {
    const list = document.querySelector('.films');
    const count = document.querySelector('.count');
    const films = [...list.children].map(li => ({
      li, hay: li.dataset.hay, kind: li.dataset.kind, ready: 'ready' in li.dataset,
      title: li.dataset.title, date: li.dataset.date,
    }));
    const chips = [...form.querySelectorAll('button')];
    const input = form.elements.q;
    const sort = form.elements.sort;
    const at = new URLSearchParams(location.search);
    let kind = chips.some(b => b.dataset.kind === at.get('kind')) ? at.get('kind') : '';
    input.value = at.get('q') || '';
    sort.value = [...sort.options].some(o => o.value === at.get('sort')) ? at.get('sort') : '';

    const show = () => {
      const q = input.value.trim();
      let n = 0;
      for (const f of films) {
        f.li.hidden = !Arriving.matches(f, q, kind);
        if (!f.li.hidden) n += 1;
      }
      const row = [];
      let month = '';
      for (const f of Arriving.order(films, sort.value)) {
        if (sort.value === 'date' && !f.li.hidden && f.date.slice(0, 7) !== month) {
          month = f.date.slice(0, 7);
          const h = document.createElement('li');
          h.className = 'month';
          h.textContent = new Date(Number(month.slice(0, 4)), Number(month.slice(5)) - 1, 1)
            .toLocaleDateString('en-US', { month: 'long', year: 'numeric' });
          row.push(h);
        }
        row.push(f.li);
      }
      list.replaceChildren(...row);
      for (const b of chips) b.setAttribute('aria-pressed', String(b.dataset.kind === kind));
      count.textContent = n ? (n === films.length ? '' : `${n} ${n === 1 ? 'film' : 'films'}`)
        : q ? `Nothing here matches “${q}”.` : 'Nothing here yet.';
      const p = new URLSearchParams();
      for (const [k, v] of [['q', q], ['kind', kind], ['sort', sort.value]]) if (v) p.set(k, v);
      const s = p.toString();
      history.replaceState(null, '', location.pathname + (s ? `?${s}` : '') + location.hash);
    };
    for (const b of chips) b.addEventListener('click', () => { kind = b.dataset.kind; show(); });
    input.addEventListener('input', show);
    sort.addEventListener('change', show);
    form.addEventListener('submit', e => { e.preventDefault(); input.blur(); });
    form.hidden = false;
    show();
  }
}
if (typeof module !== 'undefined') module.exports = Arriving;
