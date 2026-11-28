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
  const state = { boe: UI.store.get('pbBoe', true), pvp: UI.store.get('pbPvp', true), craft: UI.store.get('pbCraft', false), showSkipped: false };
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
      const v = GP().value(item, spec, W);
      if (!(v > 0)) return;
      let src = sources(item);
      if (!src.length && own.has(item.id)) src = (item.pre || item.sources || []).slice(0, 2);
      if (!src.length) return;
      const hit = hitOf(item, W);
      const dear = !own.has(item.id) && src.every(s => ['boe', 'buy'].includes(tag(s))) ? TIE : 0;
      // Its value with every point of hit at the past-the-cap weight: the
      // set adds back what its hit under the cap is worth.
      (bySlot[slot] = bySlot[slot] || []).push({ item, v, hit, base: v - hm.drop * hit - dear, src, own: own.has(item.id),
        effect: !isWeapon(item) && !Object.keys(item.stats || {}).length && !Object.keys(item.bonus || {}).length });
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

  function compute(my, tf) {
    const { bySlot, hm, spec } = candidates(my, tf);
    const gs = groups(bySlot, spec);
    return Object.assign({ gs, hm }, solve(gs, hm));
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
    return { bySlot: out, hit: res.hit, hm, total: res.total, chase: chase.filter(c => c.gain >= MIN_GAIN).slice(0, CHASE), tfTip, my };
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

  function render(container, tabs, ui) {
    const res = list();
    const bySlot = res.bySlot;
    const color = ((ui && ui.specColors) || {})[Site.spec] || 'inherit';
    const profs = myProfs().filter(p => CRAFTING.includes(p));
    const own = new Set(res.my.own);
    let html = '<div class="spec-summary" style="--spec-color:' + color + '">' +
      '<div class="role">' + t('pb.role') + ' · ' + t('wp.faction.' + Site.faction) + ' · ' + Site.spec + '</div><h2>' + t('pb.title') + '</h2><p>' + t('pb.intro') + '</p></div>';
    html += tabs;
    html += '<div class="wp-controls">' +
      '<label class="chk chip-toggle" title="' + t('pb.boeTitle') + '"><input type="checkbox" id="pbBoe"' + (state.boe ? ' checked' : '') + '> ' + t('pb.boe') + '</label>' +
      '<label class="chk chip-toggle" title="' + t('pb.craftTitle') + '"><input type="checkbox" id="pbCraft"' + (state.craft ? ' checked' : '') + '> ' + t('pb.craft') + '</label>' +
      '<label class="chk chip-toggle"><input type="checkbox" id="pbPvp"' + (state.pvp ? ' checked' : '') + '> ' + t('pb.pvp') + '</label></div>';
    html += '<p class="note-text dim">' + t('pb.how.' + Site.spec) + '</p>';
    html += '<p class="note-text">' + (profs.length ? t('pb.profs', { profs: profs.map(p => (window.I18N.term ? window.I18N.term(p) : p)).join(', ') }) : t('pb.noProfs')) + '</p>';
    html += mineCard(res);
    html += '<div class="pb-list">';
    GP().SLOTS.forEach(slot => {
      const l = bySlot[slot];
      if (!l || !l.length) return;
      html += '<section class="pb-slot"><h3 class="block-title">' + t('pb.slot.' + slot) + (l.some(x => x.effect) ? ' <span class="dim pb-effect" title="' + t('pb.effectTitle') + '">' + t('pb.effect') + '</span>' : '') + '</h3><ol class="pb-items">' +
        l.slice(0, (SHOW[slot] || 3) + l.filter(x => x.own).length).map(x => {
          const tags = Array.from(new Set(x.src.map(tag).filter(Boolean)));
          const mineNow = own.has(x.item.id);
          return '<li class="pb-item' + (x.pick ? ' best' : '') + (mineNow ? ' own' : '') + '"><span class="pb-name">' + UI.itemLink(x.item) +
            tags.map(k => ' <span class="pb-tag pb-' + k + '">' + t('pb.tag.' + k) + '</span>').join('') + '</span>' +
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
    [['pbBoe', 'boe'], ['pbPvp', 'pvp'], ['pbCraft', 'craft']].forEach(([id, key]) => container.querySelector('#' + id).addEventListener('change', e => {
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
