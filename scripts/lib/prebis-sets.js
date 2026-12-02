// The pre-raid set (js/prebis.js, the same engine as Equipo › Pre-raid) of
// every spec, race kind and crafting professions (none, one or two), for the
// addon: each piece with what the set loses without it, and where you get
// it. Choices: no world drops or Darkmoon decks (random), PvP in, other
// professions' BoEs out, Tidal Focus of the raid build. Also the steps that
// aren't a piece (data/prebis-plan.json) with the quest ids that end them.
const fs = require('fs');
const path = require('path');

const root = path.join(__dirname, '..', '..');
const load = rel => { const w = {}; new Function('window', fs.readFileSync(path.join(root, rel), 'utf8'))(w); return w; };
const CRAFTING = ['Alchemy', 'Blacksmithing', 'Enchanting', 'Engineering', 'Leatherworking', 'Tailoring'];

// Quest ids by name in the newest QuestieDB package (every variant: faction,
// class, spec).
function questIds() {
  const fresh = require('./questiedb-fresh').load();
  const by = {};
  if (fresh) fresh.questIds().forEach(id => { const q = fresh.quest(id); if (q && q[0]) (by[q[0]] = by[q[0]] || []).push(Number(id)); });
  return name => by[name] || [];
}

module.exports = function prebisSets() {
  const questIdsByName = questIds();
  const store = { pbBoe: false, pbPvp: true, pbCraft: false, profs: [], pbMine: {} };
  const site = { spec: 'Enhancement', faction: 'horde', race: 'Orc' };
  const saved = global.window;
  global.window = Object.assign({}, saved, {
    I18N: { t: k => k, lang: 'es' },
    UI: { store: { get: (k, d) => (k in store ? store[k] : d), set: (k, v) => { store[k] = v; } } },
    Site: site,
    GEAR_DATA: load('data/gear.js').GEAR_DATA,
    WEAPON_DATA: load('data/weapons.js').WEAPON_DATA
  });
  delete require.cache[require.resolve('../../js/prebis.js')];
  require('../../js/prebis.js');
  const P = window.PreBis;
  const combos = [[]];
  CRAFTING.forEach((a, i) => { combos.push([a]); CRAFTING.slice(i + 1).forEach(b => combos.push([a, b])); });
  const sets = {};
  // Where each piece comes from, per race kind (the Alliance's quest or vendor
  // where it differs): src for the Horde, srcA the Alliance's differences.
  const srcBy = { o: {}, d: {} };
  ['Enhancement', 'Elemental', 'Restoration'].forEach(spec => {
    // Race: only the Dwarf's 1% hit changes the set (Restoration has no cap).
    (spec === 'Restoration' ? [['o', 'Orc', 'horde']] : [['o', 'Orc', 'horde'], ['d', 'Dwarf', 'alliance']]).forEach(([rk, race, faction]) => {
      combos.forEach(profs => {
        Object.assign(site, { spec, race, faction });
        store.profs = profs;
        const res = P.list();
        const key = spec + '|' + rk + '|' + profs.join(',');
        // Each piece: id, slot, what the set loses without it (per mille).
        sets[key] = res.all.map(c => {
          const it = c.x.item;
          const s = c.x.src[0] || {};
          const src = srcBy[rk];
          if (!src[it.id]) {
            const tag = s.pvp ? 'pvp' : /Tier 0\.5|Five Thunders/.test(s.note || '') ? 't05' : undefined;
            const slot = it.dps != null && it.speed != null ? 'Weapon' : ['Shield', 'Held In Off-hand'].includes(it.slot) ? 'Off Hand' : it.slot;
            src[it.id] = { s: slot, t: s.type, n: s.npc || s.quest || s.profession || (s.zones || []).join(', ') || undefined, z: s.zone || s.dungeonZone || undefined, k: tag };
          }
          return [it.id, Math.round(c.gain * 1000)];
        });
        // The same set as a key before it: that key's name (the addon follows it).
        const same = Object.keys(sets).find(k => k !== key && typeof sets[k] !== 'string' && JSON.stringify(sets[k]) === JSON.stringify(sets[key]));
        if (same) sets[key] = same;
      });
    });
  });
  global.window = saved;
  const src = srcBy.o;
  const srcA = {};
  Object.entries(srcBy.d).forEach(([id, s]) => { if (JSON.stringify(s) !== JSON.stringify(src[id])) srcA[id] = s; });
  Object.entries(srcBy.d).forEach(([id, s]) => { if (!src[id]) src[id] = s; });
  const plan = JSON.parse(fs.readFileSync(path.join(root, 'data/prebis-plan.json'), 'utf8')).steps.map(s => ({
    id: s.id, l: s.level, q: (s.done || []).flatMap(n => questIdsByName(n)), es: s.es, en: s.en
  }));
  return { sets, src, srcA, plan };
};
