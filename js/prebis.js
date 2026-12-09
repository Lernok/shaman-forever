// Equipo › Pre-raid: a whole set you can get at 60 before the raids
// (dungeons, quests, crafts of your professions, vendors and reputations,
// the Tier 0.5; world drops, PvP and other professions' BoE crafts when
// asked), ranked by WoWSims' weights for a raid fight (GearPlan.WEIGHTS_RAID:
// level 63 boss, raid buffs, three minutes). Raid drops are left out.
// The set is chosen as a whole: hit pays its full weight only up to the cap
// (GearPlan.RAID_HIT, with the raid build's Tidal Focus and the Dwarf's
// racial), so two pieces with hit can be worth less together than one of
// them and a piece with Strength. Each alternative of a slot shows what the
// set loses with it instead (the rest of the set re-chosen around it).
// Set bonuses count (GEAR_DATA.sets, from the tooltips): the knapsack also
// counts the pieces of up to two sets at once, and takes a set when its
// bonus pays for what its pieces lose.
// Your own set: pin the pieces you have or will wear ("La uso") and drop the
// ones you won't get ("No la consigo"); the other slots are re-chosen around
// them, and the page says what to chase first and whether Tidal Focus should
// change for the hit you end up with. Pins, drops and Tidal Focus are kept
// per spec. Totems and trinkets that only carry an effect are ranked by item
// level and effect, so the page says to check them.
(function () {
  const t = (key, vars) => window.I18N.t(key, vars);
  const UI = window.UI;
  const Site = window.Site;
  const GP = () => window.GearPlan;
  const esc = s => String(s).replace(/&/g, '&amp;').replace(/"/g, '&quot;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
  const RAID = /^(Naxxramas|Molten Core|Blackwing Lair|Zul'Gurub|Onyxia's Lair|Ruins of Ahn'Qiraj|Ahn'Qiraj|Temple of Ahn'Qiraj)$/;
  const BG = /^(Alterac Valley|Warsong Gulch|Arathi Basin)$/;
  const RACE_BIT = { Orc: 2, Dwarf: 4, Tauren: 32, Troll: 128 };
  const CRAFTING = ['Blacksmithing', 'Leatherworking', 'Tailoring', 'Engineering', 'Enchanting', 'Alchemy'];
  const SHOW = { Finger: 5, Trinket: 5 };
  const PAIR = { Finger: true, Trinket: true };
  // Candidates per slot the set looks at (by their own value), and items
  // paired for two rings, two trinkets, a one-hander with an off hand.
  const TOP = 40;
  const TOP_PAIR = 16;
  const HIT_KEYS = ['hitRating', 'hit', 'spellHit'];
  // On a tie the set takes what you get for sure, not a BoE to hunt or buy.
  const TIE = 0.5;
  // Tidal Focus: 1% hit a point, five points.
  const TF_MAX = 5;
  // Pieces worth chasing first, and the least a change must add to be said.
  const CHASE = 5;
  const MIN_GAIN = 0.002;
  const isWeapon = i => i.dps != null && i.speed != null;
  const slotOf = i => (isWeapon(i) ? 'Weapon' : ['Shield', 'Held In Off-hand'].includes(i.slot) ? 'Off Hand' : i.slot);
  const gear = () => ((window.GEAR_DATA && window.GEAR_DATA.gear) || []).concat((window.WEAPON_DATA && window.WEAPON_DATA.weapons) || []);
  const state = { boe: UI.store.get('pbBoe', true), pvp: UI.store.get('pbPvp', true), craft: UI.store.get('pbCraft', false), t05: UI.store.get('pbT05', true), showSkipped: false };
  const myProfs = () => UI.store.get('profs', []) || [];
  // Your set, per spec: pinned ids in the order you pinned them, dropped
  // ids, Tidal Focus points (null = the raid build's).
  const mine = () => {
    const m = UI.store.get('pbMine', {}) || {};
    const s = m[Site.spec] || {};
    return { own: (s.own || []).map(Number), skip: (s.skip || []).map(Number), tf: s.tf == null ? null : Number(s.tf) };
  };
  const saveMine = s => {
    const m = UI.store.get('pbMine', {}) || {};
    m[Site.spec] = s;
    UI.store.set('pbMine', m);
  };

  // A source you can use at 60 for your faction: no raid, no other faction;
  // world drops and PvP only when asked; crafts of your professions, and
  // other professions' only when they are BoE (bought) and asked for.
  // A Darkmoon deck: its cards are world drops (bought, dear), like a BoE.
  const deck = s => s.type === 'quest' && /^Darkmoon .* Deck$/.test(s.quest || '');
  function usable(item, s) {
    if (s.faction && s.faction !== 'both' && s.faction !== Site.faction) return false;
    if (s.raid || RAID.test(s.zone || '') || RAID.test(s.dungeonZone || '')) return false;
    if (s.type === 'unknown' || s.type === 'unrecorded') return false;
    if ((s.pvp || BG.test(s.zone || '')) && !state.pvp) return false;
    if ((s.type === 'drop' || s.type === 'trash' || deck(s)) && !state.boe) return false;
    // The Tier 0.5 chain costs some 650 gold of materials and fees: it can be left out.
    if (!state.t05 && (/Five Thunders/.test(s.note || '') || /Tier 0\.5/.test(s.note || ''))) return false;
    if (s.type === 'crafted' && !myProfs().includes(s.profession) && !(state.craft && item.bind === 'equip')) return false;
    return ['quest', 'boss', 'crafted', 'vendor', 'drop', 'trash'].includes(s.type);
  }
  // The place a source sends you to: its dungeon or zone, its vendor, the
  // Tier 0.5 chain, its profession, its battleground.
  function placeOf(s) {
    const tg = tag(s);
    if (tg === 't05') return { key: 't05', kind: 't05', name: 'Tier 0.5' };
    if (tg === 'pvp') return { key: 'pvp:' + (s.zone || ''), kind: 'pvp', name: s.zone || 'PvP' };
    if (s.type === 'crafted') return { key: 'craft:' + s.profession, kind: 'craft', name: s.profession };
    if (s.type === 'vendor') return { key: 'vendor:' + s.npc, kind: 'vendor', name: s.npc, zone: s.zone };
    if (s.type === 'trash') return { key: 'zone:' + (s.zones || []).join('/'), kind: 'zone', name: (s.zones || []).join(', ') };
    const zone = s.dungeonZone || s.zone || '?';
    return { key: 'zone:' + zone, kind: 'zone', name: zone };
  }
  const sources = item => (item.pre || item.sources || []).filter(s => usable(item, s));
  const tag = s => (s.pvp || BG.test(s.zone || '') ? 'pvp' : s.type === 'drop' || s.type === 'trash' || deck(s) ? 'boe' : /Five Thunders/.test(s.note || '') || /Tier 0\.5/.test(s.note || '') ? 't05'
    : s.type === 'crafted' ? (myProfs().includes(s.profession) ? 'craft' : 'buy') : null);

  // Hit of a piece in rating (10 = 1%), only the kinds the spec's weights use.
  function hitOf(item, W) {
    let h = 0;
    [item.stats || {}, item.bonus || {}].forEach(o => HIT_KEYS.forEach(k => { if (o[k] && W[k]) h += o[k] * GP().COST[k]; }));
    return h;
  }

  // The hit model of the spec for your race and Tidal Focus: cap left for
  // gear, and the weight a point loses past it.
  function hitModel(spec, W, tf) {
    const H = (GP().RAID_HIT || {})[spec];
    if (!H) return { cap: 0, drop: 0, from: 0, tf: null, tfBuild: null };
    const racial = (H.racial || {})[Site.race] || 0;
    const talent = tf == null ? H.talent : tf * 10;
    return { cap: Math.max(0, H.cap - talent - racial), drop: Math.max(0, (W.hitRating || 0) - H.over), from: talent + racial, tf: talent / 10, tfBuild: H.talent / 10 };
  }

  // Every piece you could wear, by slot: what you pinned always (whatever
  // the source filters say), what you dropped never.
  function candidates(my, tf) {
    const spec = Site.spec;
    const W = GP().WEIGHTS_RAID[spec];
    const bit = RACE_BIT[Site.race];
    const hm = hitModel(spec, W, tf);
    const own = new Set(my.own);
    const skip = new Set(my.skip);
    const bySlot = {};
    // Data from before the phases were synced: no phase filter.
    const phased = gear().some(i => i.phase);
    gear().forEach(item => {
      if ((item.req || 0) > 60 || skip.has(item.id)) return;
      // Out now: WoWSims' Forever database has it in phase 1 (phase 2 comes
      // with the raids; crafts not in the game yet aren't in it at all).
      if (phased && item.phase !== 1 && !own.has(item.id)) return;
      if (bit && item.raceMask > 0 && !(item.raceMask & bit)) return;
      const slot = slotOf(item);
      if (!GP().SLOTS.includes(slot)) return;
      if (spec === 'Enhancement' && slot === 'Off Hand') return;
      // A trinket measured in the sim counts what the sim says.
      const sim = ((GP().TRINKET_RAID || {})[spec] || {})[item.id];
      const v = sim != null ? sim : GP().value(item, spec, W);
      if (!(v > 0)) return;
      let src = sources(item);
      if (!src.length && own.has(item.id)) src = (item.pre || item.sources || []).slice(0, 2);
      if (!src.length) return;
      const hit = hitOf(item, W);
      const dear = !own.has(item.id) && src.every(s => ['boe', 'buy'].includes(tag(s))) ? TIE : 0;
      // Its value with every point of hit at the past-the-cap weight: the
      // set adds back what its hit under the cap is worth.
      (bySlot[slot] = bySlot[slot] || []).push({ item, v, hit, base: v - hm.drop * hit - dear, src, own: own.has(item.id),
        effect: sim == null && !isWeapon(item) && !Object.keys(item.stats || {}).length && !Object.keys(item.bonus || {}).length });
    });
    // Pinned pieces first, so the top cuts below always keep them.
    Object.values(bySlot).forEach(l => l.sort((a, b) => (b.own - a.own) || (b.v - a.v)));
    return { bySlot, hm, spec };
  }

  // Groups of the set: each a list of options (one or two items), one
  // option per group. Weapon: Enhancement's two-hander; a caster's staff, or
  // a one-hander with an off hand. Options without your pinned pieces go.
  function groups(bySlot, spec) {
    const opt = list => ({ entries: list, base: list.reduce((s, x) => s + x.base, 0), hit: list.reduce((s, x) => s + x.hit, 0) });
    const pinned = (options, l) => {
      const own = l.filter(x => x.own).map(x => x.item.id);
      if (!own.length) return options;
      const kept = options.filter(o => own.every(id => o.entries.some(x => x.item.id === id)) || (own.length > o.entries.length && o.entries.every(x => x.own)));
      return kept.length ? kept : options;
    };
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
        const ohAll = bySlot['Off Hand'] || [];
        const oh = ohAll.slice(0, TOP_PAIR);
        const staves = l.filter(x => x.item.kind === 'Staff').slice(0, TOP);
        const one = l.filter(x => x.item.kind !== 'Staff').slice(0, TOP_PAIR);
        const os = staves.map(x => opt([x]));
        one.forEach(w => (oh.length ? oh.forEach(o => os.push(opt([w, o]))) : os.push(opt([w]))));
        if (!one.length) oh.forEach(o => os.push(opt([o])));
        if (os.length) gs.push({ slots: ['Weapon', 'Off Hand'], options: pinned(os, l.concat(ohAll)) });
        return;
      }
      if (!l.length) return;
      gs.push({ slots: [slot], options: pinned(PAIR[slot] ? pairs(l) : l.slice(0, TOP).map(x => opt([x])), l) });
    });
    return gs;
  }

  // Set bonuses. Procs at their average: The Furious Storm (450626, the Tier
  // 0.5's 4 pieces, The Elements' 5): 65 spell power for 10 s at one proc a
  // minute (WoWSims' rate), up 1 - e^(-1/6) = 15% of the time, ~10. Other
  // procs, and bonuses against one kind of enemy, count nothing.
  const SET_PROCS = { 450626: { spellPower: 10 } };
  // Sets the knapsack counts pieces of at once (the others still add their
  // bonus to the set's worth when it ends up wearing them).
  const MAX_ACTIVE = 2;

  // What each set gives with n of its pieces on: every bonus up to n, its hit
  // apart (it goes against the cap like the pieces'). cap = the fewest pieces
  // for all it's worth to you; sets worth nothing to the spec are left out.
  function setModels(spec, W, hm) {
    const sets = (window.GEAR_DATA && window.GEAR_DATA.sets) || {};
    const out = {};
    Object.entries(sets).forEach(([id, s]) => {
      const val = [{ base: 0, hit: 0, worth: 0, got: [] }];
      for (let n = 1; n <= s.size; n++) {
        const sum = {};
        const got = s.bonuses.filter(b => b.n <= n);
        got.forEach(b => Object.entries(Object.assign({}, b.bonus, SET_PROCS[b.spell] || {})).forEach(([k, v]) => { sum[k] = (sum[k] || 0) + v; }));
        const item = { stats: {}, bonus: sum };
        const hit = hitOf(item, W);
        const worth = GP().points(item, spec, W).useful;
        // The bonuses that add something to the spec, for the page.
        const counts = got.filter(b => GP().points({ stats: {}, bonus: Object.assign({}, b.bonus, SET_PROCS[b.spell] || {}) }, spec, W).useful > 0.05);
        val.push({ base: worth - hm.drop * hit, hit, worth, got: counts });
      }
      const best = Math.max(...val.map(v => v.worth));
      if (!(best > 0.05)) return;
      out[id] = { id: Number(id), name: s.name, size: s.size, cap: val.findIndex(v => v.worth >= best - 1e-9), val };
    });
    return out;
  }
  const countOf = (entries, id) => entries.reduce((n, x) => n + (x.item.set === id ? 1 : 0), 0);

  // The best set: a knapsack over the hit under the cap (past it a point is
  // worth the same everywhere, so the hit dimension stops at the cap) and,
  // for the active sets, how many of their pieces it wears (up to the most
  // that still adds). A state = hit + (C + 1) * (pieces of each active set).
  // F[g][state] = best value of groups before g; B the same from the end.
  // An option's best set = F before + it + B after + the active sets' bonuses.
  function knapsack(gs, hm, active, full) {
    const C = hm.cap;
    const NEG = -Infinity;
    const dims = active.map(s => s.cap + 1);
    const S = (C + 1) * dims.reduce((p, d) => p * d, 1);
    const decode = st => { let r = Math.floor(st / (C + 1)); const cs = dims.map(d => { const c = r % d; r = Math.floor(r / d); return c; }); return { h: st % (C + 1), cs }; };
    const encode = (h, cs) => { let r = 0; for (let j = cs.length - 1; j >= 0; j--) r = r * dims[j] + cs[j]; return h + (C + 1) * r; };
    const info = Array.from({ length: S }, (_, st) => decode(st));
    // Each option's move: its hit and its pieces of each active set.
    gs.forEach(g => g.options.forEach(o => { o.cnt = active.map(s => countOf(o.entries, s.id)); }));
    const add = (st, o) => { const { h, cs } = info[st]; return encode(Math.min(C, h + o.hit), cs.map((c, j) => Math.min(active[j].cap, c + o.cnt[j]))); };
    const join = (a, b) => { const x = info[a]; const y = info[b]; return encode(Math.min(C, x.h + y.h), x.cs.map((c, j) => Math.min(active[j].cap, c + y.cs[j]))); };
    const fin = st => { const { h, cs } = info[st]; let v = 0; let sh = 0; cs.forEach((c, j) => { v += active[j].val[c].base; sh += active[j].val[c].hit; }); return v + hm.drop * Math.min(C, h + sh); };
    const empty = () => { const a = new Float64Array(S).fill(NEG); a[0] = 0; return a; };
    const back = [];
    const step = (prev, g, keep) => {
      const next = new Float64Array(S).fill(NEG);
      const arg = keep ? new Int32Array(S).fill(-1) : null;
      const from = keep ? new Int32Array(S).fill(-1) : null;
      for (let st = 0; st < S; st++) {
        if (prev[st] === NEG) continue;
        g.options.forEach((o, oi) => { const k = add(st, o); const v = prev[st] + o.base; if (v > next[k]) { next[k] = v; if (keep) { arg[k] = oi; from[k] = st; } } });
      }
      if (keep) back.push({ arg, from });
      return next;
    };
    const F = [empty()];
    gs.forEach(g => F.push(step(F[F.length - 1], g, !full)));
    let total = NEG;
    let end = 0;
    F[gs.length].forEach((v, st) => { if (v === NEG) return; const s = v + fin(st); if (s > total) { total = s; end = st; } });
    if (!full) {
      // The picks, walked back from the best end.
      const picks = new Array(gs.length);
      for (let i = gs.length - 1, st = end; i >= 0; i--) { picks[i] = gs[i].options[back[i].arg[st]]; st = back[i].from[st]; }
      return { total, picks };
    }
    const B = new Array(gs.length + 1);
    B[gs.length] = empty();
    for (let i = gs.length - 1; i >= 0; i--) B[i] = step(B[i + 1], gs[i], false);
    // Per group: the best value of all the other groups for each state, then
    // each option's best set with it.
    gs.forEach((g, i) => {
      const G = new Float64Array(S).fill(NEG);
      for (let a = 0; a < S; a++) {
        if (F[i][a] === NEG) continue;
        for (let b = 0; b < S; b++) { if (B[i + 1][b] === NEG) continue; const k = join(a, b); const v = F[i][a] + B[i + 1][b]; if (v > G[k]) G[k] = v; }
      }
      const best = new Float64Array(g.options.length).fill(NEG);
      for (let st = 0; st < S; st++) {
        if (G[st] === NEG) continue;
        g.options.forEach((o, oi) => { const v = G[st] + o.base + fin(add(st, o)); if (v > best[oi]) best[oi] = v; });
      }
      g.options.forEach((o, oi) => { o.score = best[oi]; });
      g.options.sort((x, y) => y.score - x.score);
      g.pick = g.options[0];
    });
    return { total };
  }

  // The set's real worth, every set's bonus counted (the knapsack counts the
  // active sets only).
  function worth(picks, hm, models) {
    const entries = picks.flatMap(o => o.entries);
    let v = entries.reduce((s, x) => s + x.base, 0);
    let hit = entries.reduce((s, x) => s + x.hit, 0);
    const sets = [];
    Object.values(models).forEach(m => {
      const n = countOf(entries, m.id);
      if (!n) return;
      const k = Math.min(n, m.size);
      v += m.val[k].base;
      hit += m.val[k].hit;
      sets.push({ id: m.id, name: m.name, size: m.size, n, got: m.val[k].got, worth: m.val[k].worth });
    });
    return { total: v + hm.drop * Math.min(hm.cap, hit), hit, sets };
  }

  // Which sets to count: none, each set with pieces enough among the options
  // for a bonus worth something, each pair of them; the knapsack whose set
  // is worth the most, every bonus counted, gives the set.
  // A set is tried only if its bonus can pay for what its pieces lose: for
  // k pieces, the least they can lose against each slot's best (the best by
  // its value with hit at the low weight, the set's piece with all its hit
  // at the full one) must stay under the bonus of k.
  function promising(m, gs, hm) {
    const NEG = -Infinity;
    let least = [0];
    gs.forEach(g => {
      const top = Math.max(...g.options.map(o => o.base));
      const by = {};
      g.options.forEach(o => { const c = countOf(o.entries, m.id); if (c) by[c] = Math.max(by[c] == null ? NEG : by[c], o.base + hm.drop * o.hit); });
      const next = least.slice();
      Object.entries(by).forEach(([c, v]) => least.forEach((d, k) => {
        const n = Math.min(m.size, k + Number(c));
        const cost = d + Math.max(0, top - v);
        if (!(next[n] <= cost)) next[n] = cost;
      }));
      least = next;
    });
    return least.some((d, k) => k > 0 && d != null && m.val[k].worth - d > 0.05);
  }

  function solve(gs, hm, models) {
    const avail = Object.values(models).filter(m => promising(m, gs, hm));
    const tries = [[]];
    avail.forEach((m, i) => { tries.push([m]); if (MAX_ACTIVE > 1) avail.slice(i + 1).forEach(o => tries.push([m, o])); });
    let best = null;
    tries.forEach(active => {
      const r = knapsack(gs, hm, active, false);
      if (!r.picks.every(Boolean)) return;
      const w = worth(r.picks, hm, models);
      if (!best || w.total > best.w.total + 1e-9) best = { active, w };
    });
    // The final pass counts the sets the best set wears (what each option
    // loses, with their bonuses in).
    const worn = best ? best.w.sets.filter(s => s.worth > 0.05).sort((a, b) => b.worth - a.worth).slice(0, MAX_ACTIVE).map(s => models[s.id]) : [];
    const active = worn.length ? worn : best ? best.active : [];
    const r = knapsack(gs, hm, active, true);
    const w = worth(gs.map(g => g.pick), hm, models);
    return { total: r.total, real: w.total, hit: w.hit, sets: w.sets, active: active.map(m => m.id) };
  }

  function compute(my, tf) {
    const { bySlot, hm, spec } = candidates(my, tf);
    const gs = groups(bySlot, spec);
    const models = setModels(spec, GP().WEIGHTS_RAID[spec], hm);
    return Object.assign({ gs, hm, models }, solve(gs, hm, models));
  }

  // The set for your pins and drops, each slot's pieces with what they
  // lose, what to chase first, and Tidal Focus advice.
  function list() {
    const my = mine();
    const res = compute(my, my.tf);
    const own = new Set(my.own);
    const out = {};
    res.gs.forEach(g => g.slots.forEach(slot => {
      const best = new Map();
      g.options.forEach(o => o.entries.forEach(x => {
        if (slotOf(x.item) !== slot) return;
        if (!best.has(x.item.id) || best.get(x.item.id).score < o.score) best.set(x.item.id, Object.assign({}, x, { score: o.score }));
      }));
      const picks = new Set(g.pick.entries.map(x => x.item.id));
      const l = Array.from(best.values()).map(x => Object.assign(x, { pick: picks.has(x.item.id), loss: res.total > 0 ? (res.total - x.score) / res.total : 0 }));
      l.sort((a, b) => (b.pick - a.pick) || (b.score - a.score));
      if (l.length) out[slot] = l;
    }));
    // What to chase: each piece of the set you don't have yet, by what the
    // set loses without it (its slot re-chosen, the rest around it).
    const chase = [];
    res.gs.forEach(g => g.pick.entries.forEach(x => {
      if (own.has(x.item.id)) return;
      const alt = g.options.find(o => !o.entries.some(e => e.item.id === x.item.id));
      const gain = alt && res.total > 0 ? (res.total - alt.score) / res.total : 0;
      chase.push({ x, gain, alt: alt ? alt.entries.find(e => slotOf(e.item) === slotOf(x.item) && !g.pick.entries.some(p => p.item.id === e.item.id)) : null });
    }));
    chase.sort((a, b) => b.gain - a.gain);
    // Where to go first: the pieces you're missing by the place you get them
    // (a dungeon, a vendor, the Tier 0.5 chain, a profession, a battleground),
    // places by what their pieces add together.
    const places = new Map();
    chase.forEach(c => {
      const pl = placeOf(c.x.src[0] || {});
      const e = places.get(pl.key) || Object.assign(pl, { gain: 0, items: [] });
      e.gain += c.gain;
      e.items.push(c);
      places.set(pl.key, e);
    });
    const byPlace = Array.from(places.values()).filter(p => p.gain >= MIN_GAIN).sort((a, b) => b.gain - a.gain);
    // Tidal Focus: under the cap, the points that fill it; past it, the
    // points you can take out. What the points would do elsewhere is not
    // simulated per set, so the page gives the hit, not a verdict.
    let tfTip = null;
    const hm = res.hm;
    if (hm.tf != null) {
      const gap = hm.cap - res.hit;
      if (gap >= 10 && hm.tf < TF_MAX) {
        tfTip = { kind: 'up', from: hm.tf, to: Math.min(TF_MAX, hm.tf + Math.round(gap / 10)), gap };
      } else if (-gap >= 10 && hm.tf > 0) {
        const to = Math.max(0, hm.tf - Math.floor(-gap / 10));
        tfTip = { kind: 'down', from: hm.tf, to, over: -gap };
      }
    }
    return { bySlot: out, hit: res.hit, hm, total: res.total, sets: res.sets, models: res.models, chase: chase.filter(c => c.gain >= MIN_GAIN).slice(0, CHASE), all: chase, byPlace, tfTip, my };
  }

  // Pin a piece: it replaces what you had pinned in its slot (two for rings
  // and trinkets; a staff and an off hand don't go together).
  function pin(id) {
    const my = mine();
    const byId = new Map(gear().map(i => [i.id, i]));
    const item = byId.get(id);
    if (!item) return;
    if (my.own.includes(id)) { my.own = my.own.filter(x => x !== id); saveMine(my); return; }
    const slot = slotOf(item);
    const staff = i => isWeapon(i) && i.kind === 'Staff';
    const clash = o => {
      const other = byId.get(o);
      if (!other) return true;
      const os = slotOf(other);
      if (Site.spec !== 'Enhancement' && ((staff(item) && os === 'Off Hand') || (staff(other) && slot === 'Off Hand'))) return true;
      return os === slot && !PAIR[slot];
    };
    let own = my.own.filter(o => !clash(o));
    if (PAIR[slot]) {
      const same = own.filter(o => byId.get(o) && slotOf(byId.get(o)) === slot);
      if (same.length >= 2) own = own.filter(o => o !== same[0]);
    }
    own.push(id);
    my.own = own;
    my.skip = my.skip.filter(x => x !== id);
    saveMine(my);
  }
  function skip(id) {
    const my = mine();
    my.own = my.own.filter(x => x !== id);
    if (!my.skip.includes(id)) my.skip.push(id);
    saveMine(my);
  }

  function srcText(s) {
    const txt = window.WeaponSource ? window.WeaponSource(Object.assign({ faction: 'both' }, s)) : s.type;
    return txt + (s.obtainLevel && s.obtainLevel > 1 ? ' · ' + t('pb.from', { level: s.obtainLevel }) : '');
  }
  const pct = x => (Math.round(x * 1000) / 10).toLocaleString(window.I18N.lang === 'en' ? 'en' : 'es');

  function mineCard(res) {
    const hm = res.hm;
    const my = res.my;
    let html = '<section class="pb-mine"><h3 class="block-title">' + t('pb.mine.title') + '</h3><p class="note-text">' + t('pb.mine.how') + '</p>';
    if (hm.cap) {
      html += '<p class="pb-hit"><b>' + t('pb.hit', { hit: Math.round(res.hit), cap: hm.cap, from: hm.from / 10 }) + '</b> ' +
        (res.hit > hm.cap ? t('pb.hitOver') : res.hit < hm.cap ? t('pb.hitUnder') : t('pb.hitExact')) + '</p>';
      html += '<div class="pb-tf"><span>' + t('pb.tf') + '</span>' + Array.from({ length: TF_MAX + 1 }, (_, n) =>
        '<button type="button" class="pb-tf-n' + (n === hm.tf ? ' on' : '') + '" data-tf="' + n + '"' + (n === hm.tfBuild ? ' title="' + t('pb.tfBuild') + '"' : '') + '>' + n + (n === hm.tfBuild ? '*' : '') + '</button>').join('') +
        '<span class="dim">' + t('pb.tfNote', { n: hm.tfBuild }) + '</span></div>';
    }
    // The set bonuses it wears, with the ones that count.
    const sets = (res.sets || []).filter(x => x.worth > 0.05);
    if (sets.length) {
      html += '<p class="pb-sets"><b>' + t('pb.sets') + '</b> ' + sets.map(x => t('pb.setLine', { name: x.name, n: Math.min(x.n, x.size), size: x.size }) +
        ' <span class="dim">— ' + x.got.map(b => '(' + b.n + ') ' + esc(b.text)).join(' · ') + '</span>').join('; ') + '</p>';
    }
    if (res.tfTip && res.tfTip.kind === 'up') html += '<p class="pb-tip">' + t('pb.tip.up.' + (Site.spec === 'Enhancement' ? 'enh' : 'caster'), { gap: Math.round(res.tfTip.gap), from: res.tfTip.from, to: res.tfTip.to }) + '</p>';
    if (res.tfTip && res.tfTip.kind === 'down') html += '<p class="pb-tip">' + t('pb.tip.down', { over: Math.round(res.tfTip.over), from: res.tfTip.from, to: res.tfTip.to }) + '</p>';
    if (res.chase.length) {
      html += '<p class="pb-chase-h">' + t('pb.chase') + '</p><ol class="pb-chase">' + res.chase.map(c =>
        '<li>' + UI.itemLink(c.x.item) + ' <span class="pb-val">+' + pct(c.gain) + '%</span> <span class="dim">' + srcText(c.x.src[0]) + '</span></li>').join('') + '</ol>';
    } else if (my.own.length) {
      html += '<p class="pb-tip">' + t('pb.chaseNone') + '</p>';
    }
    if (my.own.length || my.skip.length || my.tf != null) {
      html += '<p class="note-text dim">' + t('pb.mine.count', { own: my.own.length, skip: my.skip.length }) +
        (my.skip.length ? ' <button type="button" class="link-btn" data-act="showSkipped">' + t(state.showSkipped ? 'pb.hideSkipped' : 'pb.showSkipped') + '</button>' : '') +
        ' <button type="button" class="link-btn" data-act="reset">' + t('pb.reset') + '</button></p>';
      if (state.showSkipped && my.skip.length) {
        const byId = new Map(gear().map(i => [i.id, i]));
        html += '<ul class="pb-skipped">' + my.skip.map(id => byId.get(id)).filter(Boolean).map(i =>
          '<li>' + UI.itemLink(i) + ' <button type="button" class="link-btn" data-unskip="' + i.id + '">' + t('pb.unskip') + '</button></li>').join('') + '</ul>';
      }
    }
    return html + '</section>';
  }

  // Your plan: where to go first (the pieces you're missing, by place), and
  // the steps that aren't a piece (Reals, the Tier 0.5 chain) to tick.
  const stepsDone = () => new Set(UI.store.get('pbSteps', []) || []);
  function placeName(p) {
    if (p.kind === 'vendor') return t('pb.place.vendor', { npc: p.name, zone: p.zone || '?' });
    if (p.kind === 'craft') return window.I18N.term ? window.I18N.term(p.name) : p.name;
    return p.name;
  }
  function planCard(res) {
    const steps = (window.GEAR_DATA && window.GEAR_DATA.plan) || [];
    if (!res.byPlace.length && !steps.length) return '';
    const lang = window.I18N.lang === 'en' ? 'en' : 'es';
    let html = '<section class="pb-plan"><h3 class="block-title">' + t('pb.plan.title') + '</h3>';
    if (res.byPlace.length) {
      html += '<p class="pb-chase-h">' + t('pb.plan.places') + '</p><ol class="pb-places">' + res.byPlace.map(p =>
        '<li><b>' + esc(placeName(p)) + '</b> <span class="pb-val">+' + pct(p.gain) + '%</span> <span class="dim">' +
        p.items.map(c => esc(c.x.item.name)).join(', ') + '</span></li>').join('') + '</ol>';
    }
    if (steps.length) {
      const done = stepsDone();
      html += '<p class="pb-chase-h">' + t('pb.plan.steps') + '</p><ul class="pb-steps">' + steps.map(s =>
        '<li><label><input type="checkbox" data-step="' + esc(s.id) + '"' + (done.has(s.id) ? ' checked' : '') + '> <span class="dim">' +
        t('pb.plan.level', { n: s.level }) + '</span> ' + esc(s[lang] || s.es) + '</label></li>').join('') + '</ul>' +
        '<p class="note-text dim">' + t('pb.plan.addon') + '</p>';
    }
    return html + '</section>';
  }

  function render(container, tabs, ui) {
    const res = list();
    const bySlot = res.bySlot;
    const color = ((ui && ui.specColors) || {})[Site.spec] || 'inherit';
    const profs = myProfs().filter(p => CRAFTING.includes(p));
    const own = new Set(res.my.own);
    // Sets with a bonus worth something to the spec: their pieces get a tag.
    const sets = res.models || {};
    let html = '<div class="spec-summary" style="--spec-color:' + color + '">' +
      '<div class="role">' + t('pb.role') + ' · ' + t('wp.faction.' + Site.faction) + ' · ' + Site.spec + '</div><h2>' + t('pb.title') + '</h2><p>' + t('pb.intro') + '</p></div>';
    html += tabs;
    html += '<div class="wp-controls">' +
      '<label class="chk chip-toggle" title="' + t('pb.boeTitle') + '"><input type="checkbox" id="pbBoe"' + (state.boe ? ' checked' : '') + '> ' + t('pb.boe') + '</label>' +
      '<label class="chk chip-toggle" title="' + t('pb.craftTitle') + '"><input type="checkbox" id="pbCraft"' + (state.craft ? ' checked' : '') + '> ' + t('pb.craft') + '</label>' +
      '<label class="chk chip-toggle"><input type="checkbox" id="pbPvp"' + (state.pvp ? ' checked' : '') + '> ' + t('pb.pvp') + '</label>' +
      '<label class="chk chip-toggle" title="' + t('pb.t05Title') + '"><input type="checkbox" id="pbT05"' + (state.t05 ? ' checked' : '') + '> ' + t('pb.t05') + '</label></div>';
    html += '<p class="note-text dim">' + t('pb.how.' + Site.spec) + '</p>';
    html += '<p class="note-text">' + (profs.length ? t('pb.profs', { profs: profs.map(p => (window.I18N.term ? window.I18N.term(p) : p)).join(', ') }) : t('pb.noProfs')) + '</p>';
    html += mineCard(res);
    html += planCard(res);
    html += '<div class="pb-list">';
    GP().SLOTS.forEach(slot => {
      const l = bySlot[slot];
      if (!l || !l.length) return;
      html += '<section class="pb-slot"><h3 class="block-title">' + t('pb.slot.' + slot) + (l.some(x => x.effect) ? ' <span class="dim pb-effect" title="' + t('pb.effectTitle') + '">' + t('pb.effect') + '</span>' : '') + '</h3><ol class="pb-items">' +
        l.slice(0, (SHOW[slot] || 3) + l.filter(x => x.own).length).map(x => {
          const tags = Array.from(new Set(x.src.map(tag).filter(Boolean)));
          const set = x.item.set && sets[x.item.set];
          const mineNow = own.has(x.item.id);
          return '<li class="pb-item' + (x.pick ? ' best' : '') + (mineNow ? ' own' : '') + '"><span class="pb-name">' + UI.itemLink(x.item) +
            tags.map(k => ' <span class="pb-tag pb-' + k + '">' + t('pb.tag.' + k) + '</span>').join('') +
            (set ? ' <span class="pb-tag pb-set" title="' + esc(set.name) + '">' + t('pb.tag.set') + '</span>' : '') + '</span>' +
            '<span class="pb-val">' + (mineNow ? t('pb.yours') : x.pick ? t('pb.best') : x.loss < 0.0005 ? t('pb.same') : '−' + pct(x.loss) + '%') + '</span>' +
            '<span class="pb-src">' + x.src.slice(0, 2).map(srcText).join(' / ') + '</span>' +
            '<span class="pb-acts"><button type="button" class="pb-act' + (mineNow ? ' on' : '') + '" data-pin="' + x.item.id + '" aria-pressed="' + mineNow + '">' + t(mineNow ? 'pb.unpin' : 'pb.pin') + '</button>' +
            '<button type="button" class="pb-act" data-skip="' + x.item.id + '">' + t('pb.skip') + '</button></span></li>';
        }).join('') + '</ol></section>';
    });
    html += '</div>';
    html += UI.renderSources([
      'https://github.com/wowsims/forever — ' + t('pb.srcSims'),
      'https://forg.gg/en/forever/tips/dungeon-set-2-upgrade — ' + t('pb.srcT05'),
      'https://www.wowhead.com/forever — ' + t('wp.srcWowhead')
    ], t('pb.caveat'));
    // Keep the scroll where it was: every click re-draws the page.
    const y = window.scrollY;
    container.innerHTML = html;
    if (container.dataset.pbDrawn) window.scrollTo(0, y);
    container.dataset.pbDrawn = '1';
    const again = () => render(container, tabs, ui);
    [['pbBoe', 'boe'], ['pbPvp', 'pvp'], ['pbCraft', 'craft'], ['pbT05', 't05']].forEach(([id, key]) => container.querySelector('#' + id).addEventListener('change', e => {
      state[key] = e.target.checked; UI.store.set(id, state[key]); again();
    }));
    container.querySelector('.pb-mine').addEventListener('click', e => {
      const b = e.target.closest('button');
      if (!b) return;
      const my = mine();
      if (b.dataset.tf != null) { const n = Number(b.dataset.tf); my.tf = n === res.hm.tfBuild ? null : n; saveMine(my); }
      else if (b.dataset.unskip) { my.skip = my.skip.filter(x => x !== Number(b.dataset.unskip)); saveMine(my); }
      else if (b.dataset.act === 'reset') saveMine({ own: [], skip: [], tf: null });
      else if (b.dataset.act === 'showSkipped') state.showSkipped = !state.showSkipped;
      else return;
      again();
    });
    const plan = container.querySelector('.pb-plan');
    if (plan) plan.addEventListener('change', e => {
      const id = e.target.dataset.step;
      if (!id) return;
      const done = stepsDone();
      if (e.target.checked) done.add(id); else done.delete(id);
      UI.store.set('pbSteps', Array.from(done));
    });
    container.querySelector('.pb-list').addEventListener('click', e => {
      const b = e.target.closest('button');
      if (!b) return;
      if (b.dataset.pin) pin(Number(b.dataset.pin));
      else if (b.dataset.skip) skip(Number(b.dataset.skip));
      else return;
      again();
    });
    const byId = new Map(gear().map(i => [String(i.id), i]));
    UI.tip.bind(container, '[data-item]', a => {
      const item = byId.get(a.dataset.item);
      return item ? UI.itemCard(item, sources(item).map(srcText)) : null;
    });
  }

  window.PreBis = { render, list };
})();
