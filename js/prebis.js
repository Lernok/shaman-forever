// Equipo › Pre-raid: a whole set you can get at 60 before the raids
// (dungeons, quests, crafts of your professions, vendors and reputations,
// the Tier 0.5; world drops, PvP and other professions' BoE crafts when
// asked), ranked by WoWSims' weights for a raid fight (GearPlan.WEIGHTS_RAID:
// level 63 boss, raid buffs, three minutes). Raid drops are left out.
// The set is chosen as a whole: hit pays its full weight only up to the cap
// (GearPlan.RAID_HIT, with the recommended build's Tidal Focus and the
// Dwarf's racial), so two pieces with hit can be worth less together than
// one of them and a piece with Strength. Each alternative of a slot shows
// what the set loses with it instead (the rest of the set re-chosen around
// it). Totems and trinkets that only carry an effect are ranked by item
// level and effect, so the page says to check them.
(function () {
  const t = (key, vars) => window.I18N.t(key, vars);
  const UI = window.UI;
  const Site = window.Site;
  const GP = () => window.GearPlan;
  const RAID = /^(Naxxramas|Molten Core|Blackwing Lair|Zul'Gurub|Onyxia's Lair|Ruins of Ahn'Qiraj|Ahn'Qiraj|Temple of Ahn'Qiraj)$/;
  const BG = /^(Alterac Valley|Warsong Gulch|Arathi Basin)$/;
  const RACE_BIT = { Orc: 2, Dwarf: 4, Tauren: 32, Troll: 128 };
  const SHOW = { Finger: 5, Trinket: 5 };
  const PAIR = { Finger: true, Trinket: true };
  // Candidates per slot the set looks at (by their own value), and items
  // paired for two rings, two trinkets, a one-hander with an off hand.
  const TOP = 40;
  const TOP_PAIR = 16;
  const HIT_KEYS = ['hitRating', 'hit', 'spellHit'];
  const TIE = 0.5;
  const isWeapon = i => i.dps != null && i.speed != null;
  const slotOf = i => (isWeapon(i) ? 'Weapon' : ['Shield', 'Held In Off-hand'].includes(i.slot) ? 'Off Hand' : i.slot);
  const gear = () => ((window.GEAR_DATA && window.GEAR_DATA.gear) || []).concat((window.WEAPON_DATA && window.WEAPON_DATA.weapons) || []);
  const state = { boe: UI.store.get('pbBoe', true), pvp: UI.store.get('pbPvp', true), craft: UI.store.get('pbCraft', false) };
  const myProfs = () => UI.store.get('profs', []) || [];

  // A source you can use at 60 for your faction: no raid, no other faction;
  // world drops and PvP only when asked; crafts of your professions, and
  // other professions' only when they are BoE (bought) and asked for.
  function usable(item, s) {
    if (s.faction && s.faction !== 'both' && s.faction !== Site.faction) return false;
    if (s.raid || RAID.test(s.zone || '') || RAID.test(s.dungeonZone || '')) return false;
    if (s.type === 'unknown' || s.type === 'unrecorded') return false;
    if ((s.pvp || BG.test(s.zone || '')) && !state.pvp) return false;
    if ((s.type === 'drop' || s.type === 'trash') && !state.boe) return false;
    if (s.type === 'crafted' && !myProfs().includes(s.profession) && !(state.craft && item.bind === 'equip')) return false;
    return ['quest', 'boss', 'crafted', 'vendor', 'drop', 'trash'].includes(s.type);
  }
  const sources = item => (item.pre || item.sources || []).filter(s => usable(item, s));
  const tag = s => (s.pvp || BG.test(s.zone || '') ? 'pvp' : s.type === 'drop' || s.type === 'trash' ? 'boe' : /Five Thunders/.test(s.note || '') || /Tier 0\.5/.test(s.note || '') ? 't05'
    : s.type === 'crafted' ? (myProfs().includes(s.profession) ? 'craft' : 'buy') : null);

  // Hit of a piece in rating (10 = 1%), only the kinds the spec's weights use.
  function hitOf(item, W) {
    let h = 0;
    [item.stats || {}, item.bonus || {}].forEach(o => HIT_KEYS.forEach(k => { if (o[k] && W[k]) h += o[k] * GP().COST[k]; }));
    return h;
  }

  // The hit model of the spec for your race: cap left for gear, and the
  // weight a point loses past it.
  function hitModel(spec, W) {
    const H = (GP().RAID_HIT || {})[spec];
    if (!H) return { cap: 0, drop: 0, from: 0 };
    const racial = (H.racial || {})[Site.race] || 0;
    return { cap: Math.max(0, H.cap - H.talent - racial), drop: Math.max(0, (W.hitRating || 0) - H.over), from: H.talent + racial };
  }

  function candidates() {
    const spec = Site.spec;
    const W = GP().WEIGHTS_RAID[spec];
    const bit = RACE_BIT[Site.race];
    const hm = hitModel(spec, W);
    const bySlot = {};
    // Data from before the phases were synced: no phase filter.
    const phased = gear().some(i => i.phase);
    gear().forEach(item => {
      if ((item.req || 0) > 60) return;
      // Out now: WoWSims' Forever database has it in phase 1 (phase 2 comes
      // with the raids; crafts not in the game yet aren't in it at all).
      if (phased && item.phase !== 1) return;
      if (bit && item.raceMask > 0 && !(item.raceMask & bit)) return;
      const slot = slotOf(item);
      if (!GP().SLOTS.includes(slot)) return;
      if (spec === 'Enhancement' && slot === 'Off Hand') return;
      const v = GP().value(item, spec, W);
      if (!(v > 0)) return;
      const src = sources(item);
      if (!src.length) return;
      const hit = hitOf(item, W);
      // On a tie the set takes what you get for sure, not a BoE to hunt or buy.
      const dear = src.every(s => ['boe', 'buy'].includes(tag(s))) ? TIE : 0;
      // Its value with every point of hit at the past-the-cap weight: the
      // set adds back what its hit under the cap is worth.
      (bySlot[slot] = bySlot[slot] || []).push({ item, v, hit, base: v - hm.drop * hit - dear, src,
        effect: !isWeapon(item) && !Object.keys(item.stats || {}).length && !Object.keys(item.bonus || {}).length });
    });
    Object.values(bySlot).forEach(l => l.sort((a, b) => b.v - a.v));
    return { bySlot, hm, spec };
  }

  // Groups of the set: each a list of options (one or two items), one
  // option per group. Weapon: Enhancement's two-hander; a caster's staff, or
  // a one-hander with an off hand.
  function groups(bySlot, spec) {
    const opt = list => ({ entries: list, base: list.reduce((s, x) => s + x.base, 0), hit: list.reduce((s, x) => s + x.hit, 0) });
    const pairs = l => {
      const top = l.slice(0, TOP_PAIR);
      const out = [];
      for (let i = 0; i < top.length; i++) for (let j = i + 1; j < top.length; j++) if (top[i].item.id !== top[j].item.id) out.push(opt([top[i], top[j]]));
      return out.length ? out : top.map(x => opt([x]));
    };
    const gs = [];
    GP().SLOTS.forEach(slot => {
      if (slot === 'Off Hand') return;
      const l = bySlot[slot] || [];
      if (slot === 'Weapon' && spec !== 'Enhancement') {
        const oh = (bySlot['Off Hand'] || []).slice(0, TOP_PAIR);
        const staves = l.filter(x => x.item.kind === 'Staff').slice(0, TOP);
        const one = l.filter(x => x.item.kind !== 'Staff').slice(0, TOP_PAIR);
        const os = staves.map(x => opt([x]));
        one.forEach(w => (oh.length ? oh.forEach(o => os.push(opt([w, o]))) : os.push(opt([w]))));
        if (!oh.length) (bySlot['Off Hand'] || []).forEach(o => os.push(opt([o])));
        if (os.length) gs.push({ slots: ['Weapon', 'Off Hand'], options: os });
        return;
      }
      if (!l.length) return;
      gs.push({ slots: [slot], options: PAIR[slot] ? pairs(l) : l.slice(0, TOP).map(x => opt([x])) });
    });
    return gs;
  }

  // The best set: a knapsack over the hit under the cap (past it a point is
  // worth the same everywhere, so the hit dimension stops at the cap).
  // F[g][h] = best value of groups before g with h hit (capped); B the same
  // from the end. An option's best set = F before + it + B after.
  function solve(gs, hm) {
    const C = hm.cap;
    const NEG = -Infinity;
    const empty = () => { const a = new Array(C + 1).fill(NEG); a[0] = 0; return a; };
    const step = (prev, g) => {
      const next = new Array(C + 1).fill(NEG);
      for (let h = 0; h <= C; h++) {
        if (prev[h] === NEG) continue;
        g.options.forEach(o => { const k = Math.min(C, h + o.hit); const v = prev[h] + o.base; if (v > next[k]) next[k] = v; });
      }
      return next;
    };
    const F = [empty()];
    gs.forEach(g => F.push(step(F[F.length - 1], g)));
    const B = new Array(gs.length + 1);
    B[gs.length] = empty();
    for (let i = gs.length - 1; i >= 0; i--) B[i] = step(B[i + 1], gs[i]);
    const score = (arr, extra) => { let best = NEG; for (let h = 0; h <= C; h++) if (arr[h] !== NEG) best = Math.max(best, arr[h] + hm.drop * Math.min(C, h + (extra || 0))); return best; };
    const total = score(F[gs.length]);
    // Per group: the best value of all the other groups for each hit, then
    // each option's best set with it.
    gs.forEach((g, i) => {
      const G = new Array(C + 1).fill(NEG);
      for (let a = 0; a <= C; a++) {
        if (F[i][a] === NEG) continue;
        for (let b = 0; b <= C; b++) { if (B[i + 1][b] === NEG) continue; const k = Math.min(C, a + b); const v = F[i][a] + B[i + 1][b]; if (v > G[k]) G[k] = v; }
      }
      g.options.forEach(o => { o.score = score(G, o.hit) + o.base; });
      g.options.sort((x, y) => y.score - x.score);
      g.pick = g.options[0];
    });
    const hit = gs.reduce((s, g) => s + (g.pick ? g.pick.hit : 0), 0);
    return { total, hit };
  }

  function list() {
    const { bySlot, hm, spec } = candidates();
    const gs = groups(bySlot, spec);
    const res = solve(gs, hm);
    // Each item of a slot: the best set that has it, and what it loses
    // against the chosen one.
    const out = {};
    gs.forEach(g => g.slots.forEach(slot => {
      const best = new Map();
      g.options.forEach(o => o.entries.forEach(x => {
        if (slotOf(x.item) !== slot && !(slot === 'Weapon' && isWeapon(x.item))) return;
        if (slot === 'Off Hand' && isWeapon(x.item)) return;
        if (!best.has(x.item.id) || best.get(x.item.id).score < o.score) best.set(x.item.id, Object.assign({}, x, { score: o.score }));
      }));
      const picks = new Set(g.pick.entries.map(x => x.item.id));
      const l = Array.from(best.values()).map(x => Object.assign(x, { pick: picks.has(x.item.id), loss: res.total > 0 ? (res.total - x.score) / res.total : 0 }));
      l.sort((a, b) => (b.pick - a.pick) || (b.score - a.score));
      if (l.length) out[slot] = l;
    }));
    return { bySlot: out, hit: res.hit, hm, total: res.total };
  }

  function srcText(s) {
    const txt = window.WeaponSource ? window.WeaponSource(Object.assign({ faction: 'both' }, s)) : s.type;
    return txt + (s.obtainLevel && s.obtainLevel > 1 ? ' · ' + t('pb.from', { level: s.obtainLevel }) : '');
  }
  const pct = x => (Math.round(x * 1000) / 10).toLocaleString(window.I18N.lang === 'en' ? 'en' : 'es');

  function render(container, tabs, ui) {
    const res = list();
    const bySlot = res.bySlot;
    const color = ((ui && ui.specColors) || {})[Site.spec] || 'inherit';
    const profs = myProfs().filter(p => ['Blacksmithing', 'Leatherworking', 'Tailoring', 'Engineering', 'Enchanting', 'Alchemy'].includes(p));
    let html = '<div class="spec-summary" style="--spec-color:' + color + '">' +
      '<div class="role">' + t('pb.role') + ' · ' + t('wp.faction.' + Site.faction) + ' · ' + Site.spec + '</div><h2>' + t('pb.title') + '</h2><p>' + t('pb.intro') + '</p></div>';
    html += tabs;
    html += '<div class="wp-controls">' +
      '<label class="chk chip-toggle" title="' + t('pb.boeTitle') + '"><input type="checkbox" id="pbBoe"' + (state.boe ? ' checked' : '') + '> ' + t('pb.boe') + '</label>' +
      '<label class="chk chip-toggle" title="' + t('pb.craftTitle') + '"><input type="checkbox" id="pbCraft"' + (state.craft ? ' checked' : '') + '> ' + t('pb.craft') + '</label>' +
      '<label class="chk chip-toggle"><input type="checkbox" id="pbPvp"' + (state.pvp ? ' checked' : '') + '> ' + t('pb.pvp') + '</label></div>';
    html += '<p class="note-text dim">' + t('pb.how.' + Site.spec) + '</p>';
    html += '<p class="note-text">' + (profs.length ? t('pb.profs', { profs: profs.map(p => (window.I18N.term ? window.I18N.term(p) : p)).join(', ') }) : t('pb.noProfs')) + '</p>';
    if (res.hm.cap) {
      html += '<p class="note-text">' + t('pb.hit', { hit: Math.round(res.hit), cap: res.hm.cap, from: res.hm.from / 10 }) +
        (res.hit > res.hm.cap ? ' ' + t('pb.hitOver') : res.hit < res.hm.cap ? ' ' + t('pb.hitUnder') : '') + '</p>';
    }
    html += '<div class="pb-list">';
    GP().SLOTS.forEach(slot => {
      const l = bySlot[slot];
      if (!l || !l.length) return;
      html += '<section class="pb-slot"><h3 class="block-title">' + t('pb.slot.' + slot) + (l.some(x => x.effect) ? ' <span class="dim pb-effect" title="' + t('pb.effectTitle') + '">' + t('pb.effect') + '</span>' : '') + '</h3><ol class="pb-items">' +
        l.slice(0, SHOW[slot] || 3).map(x => {
          const tags = Array.from(new Set(x.src.map(tag).filter(Boolean)));
          return '<li class="pb-item' + (x.pick ? ' best' : '') + '"><span class="pb-name">' + UI.itemLink(x.item) +
            tags.map(k => ' <span class="pb-tag pb-' + k + '">' + t('pb.tag.' + k) + '</span>').join('') + '</span>' +
            '<span class="pb-val">' + (x.pick ? t('pb.best') : x.loss < 0.0005 ? t('pb.same') : '−' + pct(x.loss) + '%') + '</span>' +
            '<span class="pb-src">' + x.src.slice(0, 2).map(srcText).join(' / ') + '</span></li>';
        }).join('') + '</ol></section>';
    });
    html += '</div>';
    html += UI.renderSources([
      'https://github.com/wowsims/forever — ' + t('pb.srcSims'),
      'https://forg.gg/en/forever/tips/dungeon-set-2-upgrade — ' + t('pb.srcT05'),
      'https://www.wowhead.com/forever — ' + t('wp.srcWowhead')
    ], t('pb.caveat'));
    container.innerHTML = html;
    [['pbBoe', 'boe'], ['pbPvp', 'pvp'], ['pbCraft', 'craft']].forEach(([id, key]) => container.querySelector('#' + id).addEventListener('change', e => {
      state[key] = e.target.checked; UI.store.set(id, state[key]); render(container, tabs, ui);
    }));
    const byId = new Map(gear().map(i => [String(i.id), i]));
    UI.tip.bind(container, '[data-item]', a => {
      const item = byId.get(a.dataset.item);
      return item ? UI.itemCard(item, sources(item).map(srcText)) : null;
    });
  }

  window.PreBis = { render, list };
})();
