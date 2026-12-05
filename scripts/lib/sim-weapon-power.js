// Forever gives caster weapons spell power "from weapon damage" (Whiteout
// Staff: 74). Neither the client tables nor Wowhead's tooltips show it, so
// weapons ranked without it: WoWSims' Forever database (MIT) has it in its
// stats (4 healing, 5 spell damage, 10 Nature damage). Fills it in on weapons
// that carry no spell power of their own. Returns how many it filled.
//
// The other half of that trade: those weapons hit 25-33% softer in the game
// than the item tables say (Hammer of the Grand Crusader 116-175 in the table,
// 86-130 = 40.1 DPS in the game; Hand of the Zealous 51.4 → 38.2, both checked
// in the game on Dec 5). WoWSims' database carries the game's damage, so a
// weapon whose damage there is lower takes it (dmgMin, dmgMax, dps) and keeps
// the table's numbers in tableDamage.
module.exports = function fill(items, simDb) {
  if (!simDb) return 0;
  const by = new Map(simDb.items.map(i => [i.id, i]));
  let n = 0, hit = 0;
  Object.values(items).forEach(it => {
    if (it.dps == null || it.speed == null) return;
    const so = ((by.get(it.id) || {}).scalingOptions || {})['0'] || {};
    if (so.weaponDamageMin && so.weaponDamageMax && so.unroundedDps && so.weaponDamageMax < it.dmgMax && so.unroundedDps < it.dps - 0.05) {
      if (!it.tableDamage) it.tableDamage = { dmgMin: it.dmgMin, dmgMax: it.dmgMax, dps: it.dps };
      it.dmgMin = so.weaponDamageMin;
      it.dmgMax = so.weaponDamageMax;
      it.dps = Math.round(so.unroundedDps * 100) / 100;
      it.damageFrom = 'wowsims';
      hit++;
    }
    const b = it.bonus || {};
    if (b.spellPower || b.spellDamage || b.healing || b.natureDamage) return;
    const s = so.stats || {};
    const heal = s[4] || 0, dmg = s[5] || 0, nature = s[10] || 0;
    if (!heal && !dmg && !nature) return;
    const add = {};
    if (dmg && heal === dmg) add.spellPower = dmg;
    else { if (dmg) add.spellDamage = dmg; if (heal) add.healing = heal; }
    if (nature) add.natureDamage = nature;
    it.bonus = Object.assign({}, b, add);
    it.weaponPowerFrom = 'wowsims';
    n++;
  });
  fill.lastDamage = hit;
  return n;
};
