-- Shaman Forever Guide, the in-game side of https://lernok.github.io/shaman-forever/
-- It warns, it never leads, and only of what you can do now: when you walk
-- into a zone where it's done (an upgrade of the site's gear path, Data.lua; a
-- dungeon quest to carry, above all one whose reward is on that path; your
-- trainer; a totem quest), and when you enter a dungeon (what its bosses and
-- quests give that beats what you wear). "lead" levels ahead shows what comes
-- later too (0 by default). A tip shows by itself once; "Done" hides it for
-- good. On level up it says where the talent point goes. It keeps a log of levels, zones, dungeons and
-- quests for the planner's research.
local ADDON, SF = ...
local D = SF.DATA

-- Saved state: account (language) and character (spec, tips seen and done,
-- the log).
local db, cdb
local DEFAULTS = { spec = "Enhancement", lead = 0, quiet = false, talents = true }
local LOG_MAX = 6000
-- Path pieces this many levels behind you aren't worth going back for.
local STALE = 6
local QUEST_ICON = "Interface\\GossipFrame\\AvailableQuestIcon"

local function L() return SF.L[(db and db.lang) or ((GetLocale() or ""):sub(1, 2) == "es" and "es" or "en")] end
local function lang() return L() == SF.L.es and "es" or "en" end
-- Set once the log exists (further down): chat lines go to the log too.
local logChat
local function say(msg)
  DEFAULT_CHAT_FRAME:AddMessage("|cff0070ddShaman Forever Guide|r " .. msg)
  if logChat then pcall(logChat, msg) end
end
local function num(x)
  local s = string.format("%.1f", x)
  if lang() == "es" then s = s:gsub("%.", ",") end
  return s
end

-- Game API, old or new names. Forever has retail-style combat restrictions:
-- some values come back "secret" and can't be compared; those read as nil.
local Api = {}
local function readable(v)
  if v ~= nil and issecretvalue and issecretvalue(v) then return nil end
  return v
end
function Api.questDone(id)
  if not id then return false end
  if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then return C_QuestLog.IsQuestFlaggedCompleted(id) and true or false end
  return IsQuestFlaggedCompleted and IsQuestFlaggedCompleted(id) and true or false
end
function Api.onQuest(id)
  if not id then return false end
  if C_QuestLog and C_QuestLog.IsOnQuest then return C_QuestLog.IsOnQuest(id) and true or false end
  if C_QuestLog and C_QuestLog.GetLogIndexForQuestID then return C_QuestLog.GetLogIndexForQuestID(id) ~= nil end
  return GetQuestLogIndexByID and (GetQuestLogIndexByID(id) or 0) > 0 or false
end
function Api.questName(id)
  local f = C_QuestLog and C_QuestLog.GetTitleForQuestID
  local name = f and readable(f(id))
  return name or (D.qnames and D.qnames[id]) or ("#" .. tostring(id))
end
function Api.questXP(id)
  if Api.onQuest(id) and GetQuestLogRewardXP then
    local xp = readable(GetQuestLogRewardXP(id))
    if type(xp) == "number" and xp > 0 then return xp end
  end
  local e = D.qxp and D.qxp[id]
  if not e then return nil end
  local lvl = UnitLevel("player")
  if lvl >= 60 then return 0 end
  local mult = math.max(1, math.min(10, 2 * (e[1] - lvl) + 20))
  local xp = e[2] * mult / 10
  if xp <= 100 then xp = 5 * math.floor((xp + 2) / 5)
  elseif xp <= 500 then xp = 10 * math.floor((xp + 5) / 10)
  elseif xp <= 1000 then xp = 25 * math.floor((xp + 12) / 25)
  else xp = 50 * math.floor((xp + 25) / 50) end
  return xp
end
function Api.count(id)
  if C_Item and C_Item.GetItemCount then return C_Item.GetItemCount(id, true) or 0 end
  return GetItemCount and GetItemCount(id, true) or 0
end
function Api.itemName(id)
  local name = ((C_Item and C_Item.GetItemInfo) or GetItemInfo)(id)
  return name or D.names[id] or ("#" .. id)
end
function Api.icon(id)
  if C_Item and C_Item.GetItemIconByID then return C_Item.GetItemIconByID(id) end
  return GetItemIcon and GetItemIcon(id) or 134400
end
-- A spell's name in your game's language (nil if the game doesn't know it).
function Api.spellName(id)
  if not id or id == 0 then return nil end
  local ok, name = pcall(function()
    if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
    return GetSpellInfo and (GetSpellInfo(id)) or nil
  end)
  return ok and readable(name) or nil
end
function Api.stats(link)
  local f = (C_Item and C_Item.GetItemStats) or GetItemStats
  return f and f(link) or nil
end
function Api.areaName(id)
  return C_Map and C_Map.GetAreaInfo and C_Map.GetAreaInfo(id) or nil
end
function Api.version()
  local f = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
  return f and f(ADDON, "Version") or "?"
end
-- The open profession window's recipes: { id (item made), kind (optimal,
-- medium, easy, trivial), name, learned, source (how to learn it, when not
-- learned) }. Forever has the modern window (C_TradeSkillUI); old clients,
-- GetTradeSkillInfo.
local DIFFICULTY = { [0] = "optimal", [1] = "medium", [2] = "easy", [3] = "trivial" }
function Api.tradeList()
  local out = {}
  local T = C_TradeSkillUI
  if T and T.GetAllRecipeIDs and T.GetRecipeInfo then
    for _, rid in ipairs(T.GetAllRecipeIDs() or {}) do
      local info = T.GetRecipeInfo(rid)
      local item
      if T.GetRecipeOutputItemData then
        local ok, o = pcall(T.GetRecipeOutputItemData, rid)
        item = ok and o and (o.itemID or tonumber(tostring(o.hyperlink or ""):match("item:(%d+)")))
      end
      if not item and T.GetRecipeItemLink then item = tonumber(tostring(T.GetRecipeItemLink(rid) or ""):match("item:(%d+)")) end
      if info and item then
        local kind = info.difficulty or DIFFICULTY[info.relativeDifficulty]
        local e = { id = item, kind = kind, name = info.name, learned = info.learned ~= false, rid = rid, grey = info.maxTrivialLevel, info = info }
        if not e.learned and T.GetRecipeSourceText then
          local ok, src = pcall(T.GetRecipeSourceText, rid)
          e.source = ok and src or nil
        end
        out[#out + 1] = e
      end
    end
    return out
  end
  if not (GetNumTradeSkills and GetTradeSkillInfo and GetTradeSkillItemLink) then return out end
  for i = 1, (readable(GetNumTradeSkills()) or 0) do
    local name, kind = GetTradeSkillInfo(i)
    if kind and kind ~= "header" and kind ~= "subheader" then
      local id = tonumber(tostring(GetTradeSkillItemLink(i) or ""):match("item:(%d+)"))
      if id then out[#out + 1] = { id = id, kind = kind, name = name, learned = true } end
    end
  end
  return out
end
-- The open profession window's name and skill (nil where the client can't say).
function Api.tradeLine()
  local T = C_TradeSkillUI
  for _, fn in ipairs({ "GetChildProfessionInfo", "GetBaseProfessionInfo" }) do
    if T and T[fn] then
      local ok, p = pcall(T[fn])
      if ok and type(p) == "table" and p.professionName and p.skillLevel and p.skillLevel > 0 then return p.professionName, p.skillLevel end
    end
  end
  if T and T.GetTradeSkillLine then
    local ok, _, name, rank = pcall(T.GetTradeSkillLine)
    if ok and name and rank then return name, rank end
  end
  if GetTradeSkillLine then
    local ok, name, rank = pcall(GetTradeSkillLine)
    if ok and name and name ~= "UNKNOWN" then return name, readable(rank) end
  end
end

-- The spec's index in the data's value lists.
local function specIndex()
  for i, s in ipairs(D.specs) do if s == cdb.spec then return i end end
  return 1
end
local function specName() return L().specs[cdb.spec] or cdb.spec end

-- Race -> the site's race of the path (unknown races: Orc's, same continent).
local RACE = { Orc = "Orc", Troll = "Troll", Tauren = "Tauren", Dwarf = "Dwarf" }
local function myPath()
  local _, token = UnitRace("player")
  local race = RACE[token or ""]
  local low = (token or ""):lower()
  if not race and (low:find("sky") or low:find("wind")) then race = "Skyborne (Windshaper)" end
  if not race then
    if not SF.raceWarned then say(string.format(L().unknownRace, tostring(token))); SF.raceWarned = true end
    race = "Orc"
  end
  return (D.paths[race] or D.paths.Orc)[cdb.spec] or {}
end
local function myFaction() return (UnitFactionGroup("player") or ""):lower() end
-- Your race as the data's letter (Orc, Troll, taUren, Dwarf, Skyborne).
local function raceLetter()
  local _, token = UnitRace("player")
  local low = (token or ""):lower()
  if low:find("sky") or low:find("wind") then return "S" end
  return ({ orc = "O", troll = "T", tauren = "U", dwarf = "D" })[low] or "O"
end

-- Equipment slots of each slot of the path.
local INV = {
  Weapon = { 16 }, Head = { 1 }, Neck = { 2 }, Shoulder = { 3 }, Back = { 15 }, Chest = { 5 }, Wrist = { 9 },
  Hands = { 10 }, Waist = { 6 }, Legs = { 7 }, Feet = { 8 }, Finger = { 11, 12 }, Trinket = { 13, 14 },
  ["Off Hand"] = { 17 }, Relic = { 18 },
}
-- Stat keys of GetItemStats, for pieces the site doesn't know (random
-- "of the Bear" greens): the same weights as the site's gear path.
local STAT = {
  ITEM_MOD_STRENGTH_SHORT = "strength", ITEM_MOD_AGILITY_SHORT = "agility", ITEM_MOD_STAMINA_SHORT = "stamina",
  ITEM_MOD_INTELLECT_SHORT = "intellect", ITEM_MOD_SPIRIT_SHORT = "spirit", ITEM_MOD_ATTACK_POWER_SHORT = "attackPower",
  ITEM_MOD_SPELL_POWER_SHORT = "spellPower", ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = "spellDamage",
  ITEM_MOD_SPELL_HEALING_DONE_SHORT = "healing", ITEM_MOD_MANA_REGENERATION_SHORT = "mp5", ITEM_MOD_POWER_REGEN0_SHORT = "mp5",
  -- Forever's items carry ratings (14 crit rating = 1% at 60), one rating
  -- for melee and spells alike: priced as ratings, not as percentages.
  ITEM_MOD_CRIT_RATING_SHORT = "critRating", ITEM_MOD_CRIT_MELEE_RATING_SHORT = "critRating", ITEM_MOD_HIT_RATING_SHORT = "hitRating",
  ITEM_MOD_HIT_MELEE_RATING_SHORT = "hitRating", ITEM_MOD_CRIT_SPELL_RATING_SHORT = "critRating", ITEM_MOD_HIT_SPELL_RATING_SHORT = "hitRating",
  ITEM_MOD_HASTE_RATING_SHORT = "hasteRating", ITEM_MOD_EXPERTISE_RATING_SHORT = "expertiseRating",
}
local function estimate(link, slot)
  local st = link and Api.stats(link)
  if not st then return 0 end
  local spec = cdb.spec
  local w, v = D.weights[spec], 0
  if slot == "Weapon" and spec == "Enhancement" then v = (st.ITEM_MOD_DAMAGE_PER_SECOND_SHORT or 0) * D.dpsw end
  for k, n in pairs(st) do
    local s = STAT[k]
    if s and D.cost[s] then v = v + n * D.cost[s] * (w[s] or 0) end
  end
  return v
end

-- Worth of an item to your spec (0 = not for you), and of what you wear in
-- that slot (rings and trinkets: the weaker of the two).
local function value(id)
  local it = D.items[id]
  return it and it.v[specIndex()] or 0
end
-- The best piece per slot in your bags that you can wear now or within your
-- lead (only slots with one place: rings and trinkets go in pairs). Read again
-- when your bags change.
local bagBest
local function bagValue(slot)
  if not bagBest then
    bagBest = {}
    local num = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
    local item = (C_Container and C_Container.GetContainerItemID) or GetContainerItemID
    local lvl = UnitLevel("player")
    if num and item then
      for bag = 0, 4 do
        for i = 1, (readable(num(bag)) or 0) do
          local id = readable(item(bag, i))
          local it = id and D.items[id]
          if it and #(INV[it.s] or {}) == 1 and it.r <= lvl + cdb.lead and not (it.m and lvl < 40) then
            local v = value(id)
            if v > (bagBest[it.s] or 0) then bagBest[it.s] = v end
          end
        end
      end
    end
  end
  return bagBest[slot] or 0
end
local function wornValue(slot)
  local best
  for _, inv in ipairs(INV[slot] or {}) do
    local id = readable(GetInventoryItemID("player", inv))
    local v = 0
    if id then v = D.items[id] and value(id) or estimate(readable(GetInventoryItemLink("player", inv)), slot) end
    if best == nil or v < best then best = v end
  end
  return math.max(best or 0, bagValue(slot))
end
local function owned(id) return Api.count(id) > 0 end

-- How much better than what you wear; nil if not an upgrade.
local function gain(id)
  local it = D.items[id]
  if not it then return nil end
  local lvl = UnitLevel("player")
  if it.m and lvl < 40 then return nil end
  local v = value(id)
  if v <= 0 or owned(id) then return nil end
  local cur = wornValue(it.s)
  if cur > 0 and v < cur * D.upgrade then return nil end
  return { v = v, cur = cur, slot = it.s }
end

-- Zones: the data's English names and AreaTable ids, as the game names them
-- in your language.
local zoneNames, areaNames
local function zoneName(z)
  if not zoneNames then
    zoneNames = {}
    for name, id in pairs(D.zones) do zoneNames[name] = Api.areaName(id) or name end
  end
  return z and (zoneNames[z] or z) or "?"
end
local function areaName(id)
  if not id then return nil end
  if not areaNames then
    areaNames = {}
    for name, zid in pairs(D.zones) do areaNames[zid] = name end
  end
  return Api.areaName(id) or areaNames[id]
end
local function here() return readable(GetRealZoneText()) or "" end
-- A spot's zone name: our zone ids (z), else a map id (map, from Polestar).
local function spotZone(g)
  local n = areaName(g.z)
  if not n and g.map and C_Map and C_Map.GetMapInfo then
    local ok, info = pcall(C_Map.GetMapInfo, g.map)
    n = ok and type(info) == "table" and readable(info.name) or nil
  end
  return n or "?"
end
local CONTINENT_MAPS = { [1414] = 1, [1415] = 0 }
local function myContinent()
  local z = here()
  for name, id in pairs(D.zones) do
    if D.cont[id] and zoneName(name) == z then return D.cont[id] end
  end
  if C_Map and C_Map.GetBestMapForUnit and C_Map.GetMapInfo then
    local map = readable(C_Map.GetBestMapForUnit("player"))
    for _ = 1, 6 do
      if not map then break end
      if CONTINENT_MAPS[map] then return CONTINENT_MAPS[map] end
      local info = C_Map.GetMapInfo(map)
      map = info and info.parentMapID
    end
  end
end

-- A tip marked done ("Listo") or dismissed (the cross): not shown again.
local function off(key) return cdb.done[key] or cdb.gone[key] end

-- Who gives a quest, in one line; and a waypoint to them.
local function giverText(g)
  if not g then return nil end
  if g.item then return type(g.item) == "string" and string.format(L().startsWith, g.item) or L().startsWithAny end
  if g.inside then return string.format(L().givenInside, g.n) end
  if g.entrance and g.x then return string.format(L().entranceAt, spotZone(g), math.floor(g.x + 0.5), math.floor(g.y + 0.5)) end
  if g.x then return string.format(L().givenAt, g.n, spotZone(g), math.floor(g.x + 0.5), math.floor(g.y + 0.5)) end
  return string.format(L().givenBy, g.n)
end
local function waypoint(g, title)
  if not g or not g.x or not (g.z or g.map) then return end
  local map = g.map or D.uiMaps[g.z]
  if map and cdb.tomtom and TomTom and TomTom.AddWaypoint then
    TomTom:AddWaypoint(map, g.x / 100, g.y / 100, { title = title, from = "Shaman Forever Guide" })
    say(string.format(L().arrowSet, title))
    return
  end
  if map and C_Map and C_Map.SetUserWaypoint and UiMapPoint then
    local ok = pcall(function()
      -- Only the pin: super-tracking it is protected on Forever and can be
      -- blocked silently ("Interface action failed because of an AddOn").
      C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(map, g.x / 100, g.y / 100))
    end)
    if ok then
      say(string.format(L().pinSet, title))
      if not InCombatLockdown() then
        pcall(function()
          if OpenWorldMap then OpenWorldMap(map)
          elseif WorldMapFrame then ShowUIPanel(WorldMapFrame); WorldMapFrame:SetMapID(map) end
        end)
      end
      return
    end
  end
  -- No map for that zone: say it in chat.
  if g.x then say(string.format("%s: %s · %s (%d, %d)", title, g.n, spotZone(g), math.floor(g.x + 0.5), math.floor(g.y + 0.5)))
  else say(giverText(g)) end
end

-- Tips -------------------------------------------------------------------------
-- Each one: key (seen/done), item or icon, three lines, giver, order.
-- "+35%", or "much better (x12)" from double up: a white belt with 1 stat
-- against one with 12 is +1100%, true but meaningless.
local function pctText(v, cur, fmt)
  local pct = (v / cur - 1) * 100
  if pct >= 100 then return string.format(L().muchBetter, v / cur) end
  return string.format(fmt, math.floor(pct + 0.5))
end
local function slotName(slot) return (L().slots and L().slots[slot]) or slot or "?" end
-- Your power now, roughly, in the unit the spec's damage (or healing) grows
-- with: attack power for Enhancement, spell power for Elemental, healing for
-- Restoration. Your stats as the game shows them, each at its simulated
-- worth (D.power, js/gear-plan.js POWER), plus what your spells and weapon
-- do without any stats (a base per level). A change of gear is then a share
-- of it: "+3% damage", not "+60% over your ring".
local function stat(f, ...) if not f then return 0 end local ok, v = pcall(f, ...) return ok and readable(v) or 0 end
local function power()
  local P = D.power[cdb.spec] or D.power.Enhancement
  local p = P.base * UnitLevel("player")
  if cdb.spec == "Enhancement" then
    local ok, base, pos, neg = pcall(UnitAttackPower, "player")
    if ok then p = p + (readable(base) or 0) + (readable(pos) or 0) + (readable(neg) or 0) end
    local link = readable(GetInventoryItemLink("player", 16))
    local st = link and Api.stats(link)
    p = p + ((st and st.ITEM_MOD_DAMAGE_PER_SECOND_SHORT) or 0) * P.dps
    p = p + stat(GetCritChance) * P.crit + stat(GetSpellBonusDamage, 4) * P.sp
  else
    p = p + (cdb.spec == "Restoration" and stat(GetSpellBonusHealing) or stat(GetSpellBonusDamage, 4))
    local ok, _, int = pcall(UnitStat, "player", 4)
    p = p + (ok and readable(int) or 0) * P.int + stat(GetSpellCritChance, 4) * P.crit
  end
  return math.max(p, 1)
end
-- Points of the item weights as a share of your power, in %.
local function share(dv) return dv * (D.power[cdb.spec] or D.power.Enhancement).unit / power() * 100 end
local function pctOf(dv)
  local pct = share(dv)
  return string.format(pct < 1 and L().gainUnder1 or L().gainShare[cdb.spec] or L().gainShare.Enhancement, math.floor(pct + 0.5))
end
local function gainText(g)
  local s = slotName(g.slot) .. ": "
  if g.cur <= 0 then return s .. L().gainNew .. " · " .. pctOf(g.v) end
  return s .. pctOf(g.v - g.cur)
end
-- From which level: "for your level", or "from level 13 (1 to go)".
local function whenText(l)
  local lvl = UnitLevel("player")
  if l <= lvl then return L().whenNow end
  return l - lvl == 1 and string.format(L().whenIn1, l) or string.format(L().whenInN, l, l - lvl)
end

-- Your crafting professions: { English name = { name (yours), skill, max } }.
-- Skill line ids; the names of the old API in English and Spanish as backup.
local PROF_IDS = { [164] = "Blacksmithing", [165] = "Leatherworking", [197] = "Tailoring", [202] = "Engineering",
  [171] = "Alchemy", [333] = "Enchanting" }
local PROF_NAMES = { Blacksmithing = "Blacksmithing", Leatherworking = "Leatherworking", Tailoring = "Tailoring",
  Engineering = "Engineering", Alchemy = "Alchemy", Enchanting = "Enchanting", ["Herrería"] = "Blacksmithing",
  ["Peletería"] = "Leatherworking", ["Sastrería"] = "Tailoring", ["Ingeniería"] = "Engineering", Alquimia = "Alchemy",
  Encantamiento = "Enchanting" }
local function myProfessions()
  local out = {}
  if GetProfessions and GetProfessionInfo then
    local a, b = GetProfessions()
    for _, i in ipairs({ readable(a) or 0, readable(b) or 0 }) do
      if i and i > 0 then
        local name, _, skill, max, _, _, line = GetProfessionInfo(i)
        local en = PROF_IDS[readable(line) or 0] or PROF_NAMES[readable(name) or ""]
        if en then out[en] = { name = readable(name) or en, skill = readable(skill) or 0, max = readable(max) or 0 } end
      end
    end
  elseif GetNumSkillLines and GetSkillLineInfo then
    for i = 1, GetNumSkillLines() do
      local name, header, _, skill, _, _, max = GetSkillLineInfo(i)
      local en = not header and PROF_NAMES[name or ""]
      if en then out[en] = { name = name, skill = skill or 0, max = max or 0 } end
    end
  end
  return out
end

-- Every profession you have, gathering and secondary ones too: { English name = true }.
local ALL_PROF_IDS = { [164] = "Blacksmithing", [165] = "Leatherworking", [197] = "Tailoring", [202] = "Engineering",
  [171] = "Alchemy", [333] = "Enchanting", [182] = "Herbalism", [186] = "Mining", [393] = "Skinning", [356] = "Fishing",
  [185] = "Cooking", [129] = "First Aid" }
local ALL_PROF_NAMES = { ["Herbalism"] = "Herbalism", ["Mining"] = "Mining", ["Skinning"] = "Skinning", ["Fishing"] = "Fishing",
  ["Cooking"] = "Cooking", ["First Aid"] = "First Aid", ["Herboristería"] = "Herbalism", ["Minería"] = "Mining",
  ["Desuello"] = "Skinning", ["Pesca"] = "Fishing", ["Cocina"] = "Cooking", ["Primeros auxilios"] = "First Aid" }
local function allProfessions()
  local out = {}
  for en in pairs(myProfessions()) do out[en] = true end
  if GetProfessions and GetProfessionInfo then
    for _, i in ipairs({ GetProfessions() }) do
      i = readable(i)
      if i and i > 0 then
        local name, _, _, _, _, _, line = GetProfessionInfo(i)
        local en = ALL_PROF_IDS[readable(line) or 0] or ALL_PROF_NAMES[readable(name) or ""] or PROF_NAMES[readable(name) or ""]
        if en then out[en] = true end
      end
    end
  elseif GetNumSkillLines and GetSkillLineInfo then
    for i = 1, GetNumSkillLines() do
      local name, header = GetSkillLineInfo(i)
      local en = not header and (ALL_PROF_NAMES[name or ""] or PROF_NAMES[name or ""])
      if en then out[en] = true end
    end
  end
  return out
end

-- Forever's profession tutorial ("Camping 101: <profession>") of each of
-- your professions, at the camp of your start (another start's, if not).
local START = { U = "Mulgore", O = "Durotar", T = "Durotar", D = "Dun Morogh", S = "Zephras Isle" }
-- The campfire quest ("The Great Outdoors", one per starting camp): it
-- unlocks camping, and every "Camping 101" needs it done.
local function outdoorsDone()
  for _, e in ipairs(D.outdoors or {}) do if Api.questDone(e.q) then return true end end
  return not D.outdoors or #D.outdoors == 0
end
local function outdoorsTip()
  if outdoorsDone() then return nil end
  local lvl, letter, z = UnitLevel("player"), raceLetter(), here()
  local best
  for _, e in ipairs(D.outdoors) do
    if Api.onQuest(e.q) then return nil end
    if (e.l or 1) <= lvl and (not e.r or e.r:find(letter, 1, true)) then
      -- The camp where you are, else your race's start.
      local gz = areaName((D.givers[e.q] or {}).z)
      local score = (gz == z and 2 or 0) + (gz == START[letter] and 1 or 0)
      if score > 0 and (not best or score > best.score) then best = { e = e, score = score } end
    end
  end
  if not best then return nil end
  local e, g = best.e, D.givers[best.e.q]
  if not g or off("go" .. e.q) then return nil end
  return { key = "go" .. e.q, icon = QUEST_ICON, head = L().outdoorsHead, src = string.format(L().pickup, D.qnames[e.q] or "The Great Outdoors"),
    gain = L().outdoorsWhy .. " · " .. (giverText(g) or ""), giver = g, title = D.qnames[e.q], order = e.l or lvl, q = e.q, cat = "prof", onRoute = true }
end
local function campTips()
  local tips, lvl, letter, z = {}, UnitLevel("player"), raceLetter(), here()
  local go = outdoorsTip()
  if go then tips[#tips + 1] = go end
  -- The Camping 101 quests open once the campfire quest is done.
  if not outdoorsDone() then return tips end
  for prof in pairs(allProfessions()) do
    local best
    for _, e in ipairs(D.camp and D.camp[prof] or {}) do
      if not Api.questDone(e.q) and not Api.onQuest(e.q) and (e.l or 1) <= lvl + 1 and (not e.r or e.r:find(letter, 1, true)) then
        -- The camp where you are, else your race's start.
        local gz = areaName((D.givers[e.q] or {}).z)
        local score = (gz == z and 2 or 0) + (gz == START[letter] and 1 or 0)
        if not best or score > best.score then best = { e = e, score = score } end
      end
    end
    if best then
      local e, g = best.e, D.givers[best.e.q]
      local key = "p" .. e.q
      if g and not off(key) then
        tips[#tips + 1] = { key = key, icon = QUEST_ICON, head = string.format(L().campHead, L().profNames[prof] or prof),
          src = string.format(L().pickup, D.qnames[e.q] or "Camping 101"), gain = giverText(g) or "", giver = g,
          title = D.qnames[e.q], order = e.l or lvl, q = e.q, cat = "prof", onRoute = true }
      end
    end
  end
  return tips
end

local routeCache, refresh
local function polestar()
  local P = rawget(_G, "Polestar")
  return type(P) == "table" and P or nil
end
-- Our data's name for a dungeon of Polestar's ("Scarlet Monastery:
-- Graveyard" is our "Scarlet Monastery").
local function ourDungeon(name)
  if D.dungeons[name] or D.dquests[name] then return name end
  local base = name:match("^(.-):")
  if base and (D.dungeons[base] or D.dquests[base]) then return base end
  return name
end
-- A dungeon a route step is about: our packs' "Dungeon: <name> (level N)"
-- steps, else a step doing a dungeon quest's objectives (Polestar's guides).
local function stepDungeon(step)
  local title = type(step.title) == "string" and step.title or ""
  local name, lv = title:match("^Dungeon: (.-) %(level ([%d%.]+)%)")
  if lv then lv = math.floor(tonumber(lv) or 0) end
  if not name then name = title:match("^Dungeon: (.+)$") end
  if name then return name, tonumber(lv), true end
  for _, goal in ipairs(type(step.goals) == "table" and step.goals or {}) do
    local gr = type(goal.group) == "table" and goal.group
    if gr and gr.kind == "dungeon" and type(gr.name) == "string" and goal.t == "complete" then return gr.name end
  end
  return nil
end
-- What's left of your Polestar route: the open guide from its current step,
-- then the guides it leads to (`next`). quests: quest id -> the guide it's
-- in; dungeons: the dungeon steps in order; now: the dungeon of the current
-- step. nil without Polestar (or with it turned off in our options).
local function routeInfo()
  local P = polestar()
  if not P or cdb.polestar == false or not (P.Engine and P.Engine.GetGuide) then return nil end
  local ok, g = pcall(P.Engine.GetGuide)
  if not ok or type(g) ~= "table" or type(g.steps) ~= "table" then return nil end
  local ok2, at = pcall(P.Engine.GetStepIndex or function() return 1 end)
  at = ok2 and tonumber(at) or 1
  if routeCache and routeCache.guide == g and routeCache.at == at then return routeCache end
  local info = { guide = g, at = at, quests = {}, dungeons = {} }
  local seen, seenD, i = {}, {}, at
  while g and not seen[g] do
    seen[g] = true
    for si = math.max(i, 1), #g.steps do
      local step = g.steps[si]
      if type(step) == "table" then
        local dn, lv, ours = stepDungeon(step)
        if dn and g == info.guide and si == at then info.now, info.nowData = dn, ourDungeon(dn) end
        if dn and not seenD[dn] then
          seenD[dn] = true
          local spot
          for _, goal in ipairs(type(step.goals) == "table" and step.goals or {}) do
            if ours and goal.t == "goto" and goal.map and goal.x then spot = { map = goal.map, x = goal.x, y = goal.y, n = dn, entrance = true } break end
          end
          local our = ourDungeon(dn)
          info.dungeons[#info.dungeons + 1] = { name = dn, data = our, level = lv or (D.dlevels[dn] and D.dlevels[dn][1]) or (D.dlevels[our] and D.dlevels[our][1]), guide = g, spot = spot }
        end
        for _, goal in ipairs(type(step.goals) == "table" and step.goals or {}) do
          if type(goal.quest) == "number" and not info.quests[goal.quest] then info.quests[goal.quest] = g end
        end
      end
    end
    local nx = g.next
    if type(nx) == "table" then nx = nx[1]; if type(nx) == "table" then nx = nx.id end end
    local ok3, ng = false, nil
    if type(nx) == "string" and P.Guides and P.Guides.Get then ok3, ng = pcall(P.Guides.Get, nx) end
    g = ok3 and type(ng) == "table" and type(ng.steps) == "table" and ng or nil
    i = 1
  end
  routeCache = info
  return info
end
local function polestarGear()
  local P = polestar()
  if not P or not (P.Gear and P.Gear.IsEnabled) then return false end
  local ok, on = pcall(P.Gear.IsEnabled)
  return ok and on and true or false
end

-- Upgrades on your gear path from now to `lead` levels ahead.
local function pathTips(filter)
  local lvl, tips = UnitLevel("player"), {}
  for _, st in ipairs(myPath()) do
    if st.l - cdb.lead <= lvl and lvl < st.u and st.l > lvl - STALE and not Api.questDone(st.q) then
      local g = gain(st.i)
      local key = st.q and ("q" .. st.q .. ":" .. st.i) or ("i" .. st.i)
      if g and not off(key) and (not filter or filter(st)) then
        local src
        if st.a == "vendor" then src = string.format(L().vendor, st.k or "?") .. " · " .. zoneName(st.z)
        elseif st.a == "class" then src = string.format(L().classQuest, st.qn or "?")
        elseif st.a == "dquest" then src = string.format(L().dquest, st.z, st.qn or "?")
        elseif st.a == "group" then src = string.format(L().groupQuest, st.qn or "?") .. " · " .. zoneName(st.z)
        else src = string.format(L().quest, st.qn or "?") .. " · " .. zoneName(st.z) end
        local giver = st.q and D.givers[st.q]
        local where = st.a == "dquest" and D.dcont[st.z] or (D.zones[st.z] and D.cont[D.zones[st.z]]) or (giver and giver.z and D.cont[giver.z])
        tips[#tips + 1] = { key = key, item = st.i, head = Api.itemName(st.i), src = src, gain = gainText(g) .. " · " .. whenText(st.l),
          giver = giver, title = st.qn, order = st.l, q = st.q,
          cat = st.a == "dquest" and "dungeon" or "world", where = where, offRoute = st.a == "quest",
          dungeon = st.a == "dquest" and st.z or nil, kind = st.a,
          pct = g.cur > 0 and (g.v / g.cur - 1) or 0.25 }
      end
    end
  end
  return tips
end

-- "Tu equipo": how your gear compares with what the site's gear path (quests
-- on your route, no drops, no professions) has for your level, slot by slot.
-- Below 100% you're behind someone just doing the quests; a slot well behind
-- gets the path's piece as its replacement, with what it'd add.
local GEAR_ICON = "Interface\Icons\INV_Chest_Chain_11"
local function wornValues(slot)
  local out = {}
  for _, inv in ipairs(INV[slot] or {}) do
    local id = readable(GetInventoryItemID("player", inv))
    out[#out + 1] = id and (D.items[id] and value(id) or estimate(readable(GetInventoryItemLink("player", inv)), slot)) or 0
  end
  table.sort(out, function(a, b) return a > b end)
  return out
end
-- The path's pieces for a slot you'd have by `lvl`, best first.
local function pathFor(slot, lvl)
  local out = {}
  for _, st in ipairs(myPath()) do
    local it = D.items[st.i]
    if it and it.s == slot and st.l <= lvl and not (it.m and lvl < 40) then out[#out + 1] = { st = st, v = value(st.i) } end
  end
  table.sort(out, function(a, b) return a.v > b.v end)
  return out
end
local function gearReport()
  local lvl = UnitLevel("player")
  local rows, have, want = {}, 0, 0
  for slot, invs in pairs(INV) do
    local exp = pathFor(slot, lvl)
    if #exp > 0 and not (slot == "Off Hand" and cdb.spec == "Enhancement") then
      local worn = wornValues(slot)
      local h, w = 0, 0
      for i = 1, #invs do h = h + (worn[i] or 0); w = w + ((exp[i] or {}).v or 0) end
      have, want = have + math.min(h, w * 1.5), want + w
      -- The replacement: the path's best piece for now or within your lead
      -- that beats your weakest one there.
      local soon, best = pathFor(slot, lvl + cdb.lead), nil
      for _, e in ipairs(soon) do
        if e.v > (worn[#invs] or 0) * D.upgrade and not owned(e.st.i) then best = e; break end
      end
      rows[#rows + 1] = { slot = slot, ratio = w > 0 and h / w or 1, have = h, want = w, best = best, low = worn[#invs] or 0 }
    end
  end
  table.sort(rows, function(a, b) return a.ratio < b.ratio end)
  return rows, want > 0 and have / want or 1
end
local function verdict(r)
  if r >= 1 then return L().gearGood, "|cff40ff40" end
  if r >= 0.85 then return L().gearOnTrack, "|cffffd100" end
  if r >= 0.7 then return L().gearBitBehind, "|cffff9020" end
  return L().gearBehind, "|cffff4040"
end
local function gearTips()
  local rows, total = gearReport()
  local lvl = UnitLevel("player")
  local text, color = verdict(total)
  local tips = { { key = "gear:all", icon = GEAR_ICON, head = string.format(L().gearHead, math.floor(total * 100 + 0.5), lvl),
    src = color .. text .. "|r", gain = L().gearHow, lines = { L().gearTip } } }
  for _, r in ipairs(rows) do
    if r.ratio < 0.85 then
      local pct = math.floor(r.ratio * 100 + 0.5)
      local tip = { key = "gear:" .. r.slot, icon = GEAR_ICON, head = string.format(L().gearSlot, slotName(r.slot), pct) }
      if r.best then
        local st = r.best.st
        tip.item, tip.q, tip.giver, tip.title, tip.icon = st.i, st.q, st.q and D.givers[st.q], st.qn, nil
        tip.head = string.format(L().gearSlot, slotName(r.slot), pct) .. ": " .. Api.itemName(st.i)
        if st.a == "vendor" then tip.src = string.format(L().vendor, st.k or "?") .. " · " .. zoneName(st.z)
        elseif st.a == "dquest" then tip.src = string.format(L().dquest, st.z, st.qn or "?")
        else tip.src = string.format(L().quest, st.qn or "?") .. " · " .. zoneName(st.z) end
        tip.gain = pctOf(r.best.v - r.low) .. " · " .. whenText(st.l)
      else
        tip.src = L().gearNoPath
        tip.gain = ""
      end
      tips[#tips + 1] = tip
    end
  end
  if #tips == 1 then tips[1].gain = L().gearAllOk end
  return tips
end
SF.gearReport = gearReport

-- "Pre-raid": the site's pre-raid set (Equipo › Pre-raid: no world drops, PvP
-- in) for your spec, race and crafting professions; the pieces you don't
-- have yet, by what the set loses without each one, and the next step of the
-- Reals and the Tier 0.5 chain (a step is done when one of its quests is).
local preTips
do
  local PRE_ICON = "Interface\\Icons\\INV_Chest_Chain_15"
  local STEP_ICON = "Interface\\Icons\\INV_Misc_Note_01"
  local function langCode() return (db and db.lang) or ((GetLocale() or ""):sub(1, 2) == "es" and "es" or "en") end
  local function prePct(permille)
    local s = string.format("+%.1f%%", permille / 10)
    if langCode() == "es" then s = s:gsub("%.", ",") end
    return s
  end
  local function preSet()
    local P = D.pre
    if not P then return nil, {} end
    local spec = cdb.spec or "Enhancement"
    local _, race = UnitRace("player")
    local rk = (spec ~= "Restoration" and race == "Dwarf") and "d" or "o"
    local profs, mine = {}, myProfessions()
    for en in pairs(mine) do profs[#profs + 1] = en end
    table.sort(profs)
    local function get(k) local s = P.sets[k]; if type(s) == "string" then s = P.sets[s] end; return s end
    local base = spec .. "|" .. rk .. "|"
    local set = get(base .. table.concat(profs, ","))
    if not set then for _, pr in ipairs(profs) do set = get(base .. pr); if set then break end end end
    local names = {}
    for _, en in ipairs(profs) do names[#names + 1] = mine[en].name or en end
    return set or get(base), names
  end
  local function preSrc(id)
    local _, race = UnitRace("player")
    local s = (race == "Dwarf" and D.pre.srcA and D.pre.srcA[id]) or D.pre.src[id] or {}
    if s.k == "t05" then return L().preT05 end
    if s.k == "pvp" then return string.format(L().prePvp, zoneName(s.z)) end
    if s.t == "vendor" then return string.format(L().vendor, s.n or "?") .. " · " .. zoneName(s.z) end
    if s.t == "boss" then return string.format(L().preBoss, s.n or "?", zoneName(s.z)) end
    if s.t == "quest" then return string.format(L().quest, s.n or "?") .. (s.z and (" · " .. zoneName(s.z)) or "") end
    if s.t == "crafted" then local m = myProfessions()[s.n or ""]; return string.format(L().preCraft, m and m.name or s.n or "?") end
    if s.t == "trash" or s.t == "drop" then return string.format(L().preDrop, s.n or zoneName(s.z)) end
    return "?"
  end
  -- Argent Dawn Honored (the step with no quest): its standing, or a later step done.
  local function argentHonored()
    if not GetFactionInfoByID then return false end
    local ok, _, _, standing = pcall(GetFactionInfoByID, 529)
    standing = ok and readable(standing)
    return type(standing) == "number" and standing >= 6
  end
  local function preSteps()
    local steps, later = {}, false
    local list = D.pre.plan or {}
    for i = #list, 1, -1 do
      local st = list[i]
      local done = later
      if not done then
        for _, q in ipairs(st.q or {}) do if Api.questDone(q) then done = true; break end end
        if not done and st.id == "argent" then done = argentHonored() end
      end
      later = later or done
      steps[i] = { st = st, done = done }
    end
    return steps
  end
  preTips = function()
    local set, profs = preSet()
    if not set then return {} end
    local have, left, missing = 0, 0, {}
    for _, e in ipairs(set) do
      if owned(e[1]) then have = have + 1 else missing[#missing + 1] = e; left = left + e[2] end
    end
    local tips = { { key = "pre:all", icon = PRE_ICON, head = string.format(L().preHead, have, #set),
      src = string.format(L().preFor, specName(), #profs > 0 and table.concat(profs, ", ") or L().preNoProf),
      gain = #missing > 0 and string.format(L().preLeft, prePct(left)) or L().preDone, lines = { L().preTip } } }
    local steps, done = preSteps(), 0
    local nextStep
    for _, x in ipairs(steps) do if x.done then done = done + 1 elseif not nextStep then nextStep = x.st end end
    if nextStep then
      local text = nextStep[langCode()] or nextStep.es
      tips[#tips + 1] = { key = "pre:step", icon = STEP_ICON, head = string.format(L().preStep, nextStep.l), src = text,
        gain = string.format(L().preSteps, done, #steps), lines = { text } }
    end
    for _, e in ipairs(missing) do
      local src = D.pre.src[e[1]] or {}
      tips[#tips + 1] = { key = "pre:" .. e[1], item = e[1], head = slotName(src.s) .. ": " .. Api.itemName(e[1]),
        src = preSrc(e[1]), gain = e[2] >= 1 and prePct(e[2]) or L().preSmall }
    end
    return tips
  end
end
SF.preTips = preTips

-- Dungeon quests to pick up before a dungeon of your level: a few levels
-- before its range up to its end. Quests you can't start yet (a chain) point
-- to where the chain starts. inZone: only those given in the zone you're in.
local function pickupTips(inZone)
  local lvl, faction, tips, seenKey = UnitLevel("player"), myFaction(), {}, {}
  local z, me = inZone and here(), here()
  -- Dungeon quests whose reward is on your gear path and beats what you wear.
  local rewardOf = {}
  for _, st in ipairs(myPath()) do
    if st.q and st.a == "dquest" and not rewardOf[st.q] then
      local g = gain(st.i)
      -- The quests before it in its chain lead to it too.
      local q, n = st.q, 0
      while g and q and n < 20 do
        rewardOf[q] = rewardOf[q] or { i = st.i, g = g }
        q, n = D.qpre and D.qpre[q], n + 1
      end
    end
  end
  for dname, list in pairs(D.dquests) do
    local lv = D.dlevels[dname]
    if lv and lvl >= lv[1] - cdb.lead - 1 and lvl <= lv[2] and not off("k" .. dname) then
      local rows = {}
      -- inList: quests of this dungeon; nextOf: the one each quest leads to.
      local inList, nextOf = {}, {}
      for _, e in ipairs(list) do inList[e.q] = true; if e.p then nextOf[e.p] = e end end
      for _, e in ipairs(list) do
        if (not e.f or e.f == faction) and (e.r or 0) <= lvl + cdb.lead and not Api.questDone(e.q) and not Api.onQuest(e.q) then
          local target, chain = e, nil
          if e.p and not Api.questDone(e.p) then
            if inList[e.p] or Api.onQuest(e.p) then target = nil
            else
              local last = e
              while nextOf[last.q] do last = nextOf[last.q] end
              target, chain = { q = e.p, qn = e.pn }, last.qn
            end
          end
          local g = target and D.givers[target.q]
          local key = target and ("k" .. target.q)
          if target and g and not g.inside and not g.item and not off(key) and not seenKey[key]
            and (not inZone or (g.z and areaName(g.z) == z)) then
            seenKey[key] = true
            local src = string.format(L().pickup, target.qn or "?")
            if chain and chain ~= target.qn then src = src .. " " .. string.format(L().chainTo, chain) end
            local third = giverText(g)
            if (e.r or 0) > lvl then third = third .. " · " .. string.format(L().fromLevel, e.r) end
            -- This quest, or the one its chain ends in, rewards a piece of your path.
            local x, rw = e, rewardOf[e.q]
            while not rw and nextOf[x.q] do x = nextOf[x.q]; rw = rewardOf[x.q] end
            local row = { key = key, icon = QUEST_ICON, head = string.format(L().forDungeon, dname, lv[1], lv[2]),
              src = src, gain = third, giver = g, title = target.qn, order = lv[1], q = target.q,
              cat = "dungeon", where = D.dcont[dname] }
            if rw then
              row.item, row.icon, row.head, row.pct = rw.i, nil, Api.itemName(rw.i), rw.g.cur > 0 and (rw.g.v / rw.g.cur - 1) or 0.25
              row.src = src .. " · " .. string.format(L().forDungeon, dname, lv[1], lv[2])
              row.gain = gainText(rw.g) .. " · " .. third
            end
            rows[#rows + 1] = row
          end
        end
      end
      -- One row per dungeon: its quests in the row's tooltip, the click marks
      -- the giver closest to you (one in your zone if there is).
      if #rows == 1 then tips[#tips + 1] = rows[1]
      elseif #rows > 1 then
        -- The one whose reward is on your path first, then the one given here.
        local function score(r) return (r.item and 2 or 0) + (r.giver.z and areaName(r.giver.z) == me and 1 or 0) end
        local pick, lines = rows[1], {}
        for _, r in ipairs(rows) do
          if score(r) > score(pick) then pick = r end
          lines[#lines + 1] = "· " .. (r.title or "?") .. " — " .. (r.gain or "")
        end
        tips[#tips + 1] = { key = "k" .. dname, item = pick.item, icon = pick.icon,
          head = pick.item and pick.head or (pick.head .. " · " .. string.format(L().pickupN, #rows)),
          src = pick.src .. " " .. string.format(L().pickupMore, #rows - 1), gain = pick.gain, lines = lines, giver = pick.giver, title = pick.title, order = lv[1],
          cat = "dungeon", where = pick.where, pct = pick.pct }
      end
    end
  end
  return tips
end

-- The dungeon you're in: its name in the data, or nil.
local function currentDungeon()
  local name, kind, _, _, _, _, _, id = GetInstanceInfo()
  if kind ~= "party" then return nil end
  if id and D.instances[id] then return D.instances[id] end
  if name and (D.dungeons[name] or D.dquests[name]) then return name end
  return nil
end

local function dungeonTips(name)
  local d, tips, lvl, faction = D.dungeons[name] or { drops = {}, quests = {} }, {}, UnitLevel("player"), myFaction()
  -- Its quests: how many you carry; the missing ones in the row's tooltip.
  -- Steps of a chain (a quest another one of the list needs first) count as
  -- the chain's last quest.
  local have, missing, isPre = 0, {}, {}
  for _, e in ipairs(D.dquests[name] or {}) do if e.p then isPre[e.p] = true end end
  for _, e in ipairs(D.dquests[name] or {}) do
    if (not e.f or e.f == faction) and (e.r or 0) <= lvl and not isPre[e.q] and not Api.questDone(e.q) then
      if Api.onQuest(e.q) then have = have + 1
      else
        local g = D.givers[e.q]
        missing[#missing + 1] = e.qn .. (g and (g.item or g.inside) and (" (" .. giverText(g) .. ")") or "")
      end
    end
  end
  if have + #missing > 0 then
    tips[#tips + 1] = { key = "s" .. name .. ":" .. lvl, icon = QUEST_ICON, head = string.format(L().carrying, have, have + #missing),
      src = #missing > 0 and string.format(L().missingN, #missing) or L().allQuests, gain = "", lines = missing, order = -1e9 }
  end
  -- Quest rewards: the best of each quest for you, whether you carry it.
  local best = {}
  for _, q in ipairs(d.quests) do
    if (not q.f or q.f == faction) and not Api.questDone(q.q) then
      local g = gain(q.i)
      if g and (not best[q.q] or g.v > best[q.q].g.v) then best[q.q] = { q = q, g = g } end
    end
  end
  for qid, b in pairs(best) do
    local key = "q" .. qid .. ":" .. b.q.i
    if not off(key) then
      local has = Api.onQuest(qid)
      tips[#tips + 1] = { key = key, item = b.q.i, head = Api.itemName(b.q.i), src = string.format(L().quest, b.q.qn)
        .. " · " .. (has and ("|cff40ff40" .. L().haveIt .. "|r") or ("|cffff6060" .. L().missing .. "|r")),
        gain = gainText(b.g), giver = D.givers[qid], title = b.q.qn, order = -b.g.v / math.max(b.g.cur, 1), q = qid }
    end
  end
  -- Boss drops you can wear soon.
  for _, dr in ipairs(d.drops) do
    local it = D.items[dr.i]
    local key = "d" .. dr.i
    if it and it.r <= lvl + 3 and not off(key) then
      local g = gain(dr.i)
      if g then
        tips[#tips + 1] = { key = key, item = dr.i, head = Api.itemName(dr.i), src = string.format(L().boss, dr.b or "?"),
          gain = gainText(g), order = -g.v / math.max(g.cur, 1) }
      end
    end
  end
  for _, t in ipairs(tips) do t.cat = "dungeon" end
  table.sort(tips, function(a, b) return a.order < b.order end)
  return tips
end

-- The next dungeon of your Polestar route, in one row at the top: its
-- level, the quests to take there and the upgrades it has for you (all in
-- the row's tooltip). The click marks its entrance.
local function nextDungeonTip(info)
  local nd = info and info.dungeons[1]
  if not nd or nd.name == info.now then nd = info and info.dungeons[nd and 2 or 1] end
  if not nd then return nil end
  local lvl = UnitLevel("player")
  -- Only when it's close: a dungeon ten levels away is no news.
  if nd.level and nd.level - lvl > cdb.lead + 2 then return nil end
  local head = nd.level and string.format(L().nextDungeon, nd.name, nd.level) or string.format(L().nextDungeonNoLevel, nd.name)
  if nd.level and nd.level > lvl then head = head .. " · " .. (nd.level - lvl == 1 and L().levelToGo or string.format(L().levelsToGo, nd.level - lvl)) end
  local src, lines, ups = L().noQuestsYet, {}, 0
  for _, t in ipairs(dungeonTips(nd.data or nd.name)) do
    if t.key:sub(1, 1) == "s" then
      src = t.head
      for _, l in ipairs(t.lines or {}) do lines[#lines + 1] = "· " .. l end
    elseif t.item then
      ups = ups + 1
      lines[#lines + 1] = "+ " .. t.head .. " (" .. t.gain .. ")"
    end
  end
  local where = type(nd.guide.title) == "string" and string.format(L().inGuide, nd.guide.title) or nil
  return { key = "n" .. nd.name, icon = "Interface\\Icons\\INV_Misc_Map_01", head = head, src = src,
    gain = (ups > 0 and string.format(L().upgradesN, ups) or L().noUpgrades) .. (where and (" · " .. where) or ""),
    lines = lines, giver = nd.spot, title = nd.name, order = -1e9, cat = "dungeon", where = D.dcont[nd.name], pinned = true,
    skip = nd.name }
end

-- The routes of a pack: its guides "<pack>/<tag>-NN-zone" by tag (the main
-- route has none; variants like "sin-wc" skip or add dungeons), in order,
-- with the dungeons each route runs.
local function routeTag(rest) return rest:match("^(.-)%-?%d%d%-") end
local function packRoutes(packId)
  local P = polestar()
  if not (P and P.Guides and P.Guides.List and P.Guides.Get) then return nil end
  local ok, list = pcall(P.Guides.List)
  if not ok or type(list) ~= "table" then return nil end
  local routes = {}
  for _, h in ipairs(list) do
    local id = type(h) == "table" and h.id
    if type(id) == "string" and id:sub(1, #packId + 1) == packId .. "/" then
      local rest = id:sub(#packId + 2)
      local tag, nn = rest:match("^(.-)%-?(%d%d)%-")
      if nn then
        local r = routes[tag] or { tag = tag, guides = {}, dungeons = {}, folder = h.folder }
        routes[tag] = r
        r.guides[#r.guides + 1] = { id = id, n = tonumber(nn), min = tonumber(h.minLevel), max = tonumber(h.maxLevel), map = tonumber(h.zone) }
      end
    end
  end
  for _, r in pairs(routes) do
    table.sort(r.guides, function(a, b) return a.n < b.n end)
    for _, gh in ipairs(r.guides) do
      local ok2, g = pcall(P.Guides.Get, gh.id)
      for _, st in ipairs(ok2 and type(g) == "table" and type(g.steps) == "table" and g.steps or {}) do
        local dn = type(st) == "table" and stepDungeon(st)
        if dn then r.dungeons[dn] = true end
      end
    end
  end
  return routes
end

-- "Skip this dungeon": the pack's route without it that keeps most of the
-- rest of yours, opened in Polestar at the guide for your level. Polestar
-- checks off what you already did; our tips follow the new route.
function SF.skipDungeon(name)
  local info, P = routeInfo(), polestar()
  local gid = info and type(info.guide.id) == "string" and info.guide.id
  local packId = gid and gid:match("^([^/]+)/")
  local routes = packId and packRoutes(packId)
  if not routes or not (P.Engine and P.Engine.SetGuide) then say(L().noRoute) return end
  local cur = routes[routeTag(gid:sub(#packId + 2)) or ""] or { dungeons = {} }
  local best, score
  for _, r in pairs(routes) do
    if r ~= cur and not r.dungeons[name] then
      local s = 0
      for d in pairs(cur.dungeons) do if d ~= name then s = s + (r.dungeons[d] and 2 or -2) end end
      for d in pairs(r.dungeons) do if not cur.dungeons[d] then s = s - 1 end end
      if not best or s > score then best, score = r, s end
    end
  end
  if not best then
    -- No route without it: at its step, Polestar's own skip moves on.
    if info.now == name and P.Engine.Skip and pcall(P.Engine.Skip) then
      say(string.format(L().stepSkipped, name))
      routeCache = nil
      refresh()
    else say(string.format(L().noVariant, name)) end
    return
  end
  -- The first guide for your level; one in the zone you're in, if the next
  -- few guides have it.
  local lvl, pick = UnitLevel("player"), nil
  local okMap, z = pcall(function() return C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player") end)
  z = okMap and z or nil
  local first
  for i, gh in ipairs(best.guides) do
    if (gh.max or 99) >= lvl then
      first = first or i
      if z and gh.map == z and (gh.min or 0) <= lvl + 1 then pick = gh break end
      if i - first >= 3 then break end
    end
  end
  pick = pick or best.guides[first or #best.guides]
  local ok = pick and pcall(P.Engine.SetGuide, pick.id)
  routeCache = nil
  if not ok then say(L().noRoute) return end
  say(string.format(L().routeSwitched, name, best.folder or pick.id))
  refresh()
end

-- Where this level's talent point goes, in the spec's leveling order.
local function talentLine(lvl)
  local t = D.talents[cdb.spec]
  local p = t and t.at[lvl]
  if not p then return nil end
  return string.format(L().talent, lvl, p[1], p[2], p[3], t.name[lang()] or t.name.en)
end
-- A talent point you haven't spent: a row at the top with where it goes
-- (the first unspent point's level in the spec's order). Clicking it opens
-- the talent window.
local function talentTip()
  local ok, pts = pcall(function() return UnitCharacterPoints and UnitCharacterPoints("player") end)
  pts = ok and readable(pts)
  if type(pts) ~= "number" or pts <= 0 then return nil end
  local lvl = UnitLevel("player")
  local t = D.talents[cdb.spec]
  local p = t and t.at[lvl - pts + 1]
  return { key = "t" .. lvl .. ":" .. pts, icon = "Interface\\Icons\\INV_Misc_Book_11", pinned = true, talent = true,
    head = pts == 1 and L().talentHead1 or string.format(L().talentHeadN, pts),
    src = p and string.format(L().talentWhere, p[1], p[2], p[3]) or L().talentNoPlan,
    gain = L().talentOpen, order = -3e9, cat = "world" }
end

-- The totem quests: each element's totem item is still needed to drop that
-- element's totems. While you don't carry it: the step of the chain in your
-- log, else the first step not done (of its alternatives, the one given in
-- your zone). The click marks where to go.
local function stepQuests(step) return type(step) == "table" and step or { step } end
local function classQuestTips()
  local lvl, tips = UnitLevel("player"), {}
  for _, c in ipairs(D.classq or {}) do
    local chain = c.chains[raceLetter()]
    if chain and lvl >= c.l - cdb.lead and Api.count(c.item) == 0 and not off("cq" .. c.e) then
      local cur, at
      for i, step in ipairs(chain) do
        for _, q in ipairs(stepQuests(step)) do if Api.onQuest(q) then cur, at = q, i end end
      end
      local q = cur
      if not q then
        for i, step in ipairs(chain) do
          local alts, done = stepQuests(step), false
          for _, x in ipairs(alts) do if Api.questDone(x) then done = true end end
          if not done then
            q, at = alts[1], i
            for _, x in ipairs(alts) do
              local g = D.givers[x]
              if g and g.z and areaName(g.z) == here() then q = x break end
            end
            break
          end
        end
      end
      if q then
        local g = D.givers[q]
        local name = Api.questName(q) or D.qnames[q] or "?"
        tips[#tips + 1] = { key = "cq" .. c.e, item = nil, icon = Api.icon(c.item), cat = "world",
          head = string.format(L().totemHead, L().elements[c.e] or c.e),
          src = cur and string.format(L().totemOn, name, at, #chain) or (string.format(L().totemStart, name) .. (g and (" — " .. (giverText(g) or "")) or "")),
          gain = L().totemNeed[c.e] .. " · " .. whenText(c.l), giver = g, title = name, q = q, order = -2e9 + c.l }
      end
    end
  end
  return tips
end

-- The trainer. A rank this spec can skip (data/training.json), or nil.
local function skipRule(name, rank)
  for _, r in ipairs(D.train and D.train.rules or {}) do
    if r.s == name and rank >= r.from and (("," .. r.specs .. ","):find("," .. cdb.spec .. ",", 1, true)) then return r end
  end
end
local function spellKnown(id)
  if not id or id == 0 then return nil end
  local ok, known = pcall(function()
    if IsPlayerSpell then return IsPlayerSpell(id) end
    if IsSpellKnown then return IsSpellKnown(id) end
  end)
  if ok then return known end
end
-- Rank 1 of these totems comes with the totem quest, not from the trainer:
-- Stoneskin (Call of Earth), Searing (Call of Fire), Healing Stream (Call
-- of Water).
local FROM_QUEST = { [8071] = true, [3599] = true, [5394] = true }
-- Ranks up to your level you don't know yet: to buy, and to skip (with
-- why). Without a way to ask the game what you know, the ranks since your
-- last visit to a trainer.
local function trainList()
  local lvl, buy, skip = UnitLevel("player"), {}, {}
  for name, s in pairs(D.train and D.train.spells or {}) do
    -- Only ranks above the highest one you know (lower ones add nothing).
    local top = 0
    for rank = #s.l, 1, -1 do if spellKnown(s.id[rank]) then top = rank break end end
    for rank, l in ipairs(s.l) do
      if rank > top and l > 1 and l <= lvl and not FROM_QUEST[s.id[rank]] then
        local known = spellKnown(s.id[rank])
        if known == nil then known = l <= (cdb.trainedAt or 0) end
        if not known then
          local e = { name = name, rank = rank, l = l, id = s.id[rank], max = #s.l }
          local r = skipRule(name, rank)
          if r then e.why = lang() == "es" and r.es or r.en; skip[#skip + 1] = e else buy[#buy + 1] = e end
        end
      end
    end
  end
  local byLevel = function(a, b) return a.l < b.l or (a.l == b.l and a.name < b.name) end
  table.sort(buy, byLevel); table.sort(skip, byLevel)
  return buy, skip
end
local function spellLabel(e)
  local n = Api.spellName and Api.spellName(e.id) or e.name
  return e.max > 1 and string.format(L().rankOf, n, e.rank) or n
end
-- The Shaman trainer to go to: one in your zone, else one on your continent
-- (a city first), else any of your faction.
local CITY_AREAS = { [1637] = true, [1638] = true, [1537] = true }
local function nearestTrainer()
  local f, z, cont = myFaction():sub(1, 1), here(), myContinent()
  local best, rank
  for _, t in ipairs(D.trainers or {}) do
    if not t.f or t.f == f then
      local r = areaName(t.z) == z and 3 or (cont and D.cont[t.z] == cont and (CITY_AREAS[t.z] and 2 or 1)) or 0
      if not rank or r > rank then best, rank = t, r end
    end
  end
  return best
end
local function trainTip()
  local buy, skip = trainList()
  if #buy == 0 then return nil end
  local names = {}
  for i, e in ipairs(buy) do if i <= 3 then names[#names + 1] = spellLabel(e) end end
  local src = table.concat(names, ", ") .. (#buy > 3 and (" " .. string.format(L().andMore, #buy - 3)) or "")
  local lines = { L().trainBuy }
  for _, e in ipairs(buy) do lines[#lines + 1] = "  " .. spellLabel(e) end
  if #skip > 0 then
    lines[#lines + 1] = L().trainSkipHead
    for _, e in ipairs(skip) do lines[#lines + 1] = "  " .. spellLabel(e) .. " — " .. e.why end
  end
  local t = nearestTrainer()
  local gain = (#skip > 0 and (string.format(L().trainSkipN, #skip) .. " · ") or "") .. (t and string.format(L().trainNear, t.n, areaName(t.z) or "?") or "")
  -- Named after the newest spell on the list: the same list on the next
  -- level is the same tip (seen once), a new spell makes it a new one.
  local newest = 0
  for _, e in ipairs(buy) do newest = math.max(newest, e.l) end
  return { key = "tr" .. newest, icon = "Interface\\Icons\\INV_Misc_Book_09", cat = "world", order = -2.5e9,
    head = #buy == 1 and L().trainHead1 or string.format(L().trainHeadN, #buy), src = src, gain = gain, lines = lines,
    giver = t and { n = t.n, z = t.z, x = t.x, y = t.y }, title = t and t.n }
end

-- The research log: "time|event|level|zone|detail" lines. Besides what you
-- do (zones, levels, quests), what the addon did: what popped up, what it
-- said in the chat, the trainer's advice, your clicks and any error. The
-- game writes it to the SavedVariables on logout or /reload, where
-- scripts/read-log.js reads it.
-- Text without the game's color and icon codes, and no "|" (the separator).
local function plain(v)
  v = tostring(v or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|A.-|a", ""):gsub("|H.-|h(.-)|h", "%1")
  return (v:gsub("|", "/"):gsub("\n", " / "))
end
local function log(event, detail)
  if not (cdb and cdb.log) then return end
  local l = cdb.log
  l[#l + 1] = table.concat({ time(), event, UnitLevel("player"), plain(here()), plain(detail) }, "|")
  while #l > LOG_MAX do table.remove(l, 1) end
end
logChat = function(msg) log("chat", msg) end
-- A tip in a few words for the log: its key and its headline.
local function tipWords(tip) return tostring(tip.key) .. " " .. plain(tip.head or tip.title or "") end
-- Runs fn; an error goes to the log (and to the game's error frame).
local function guarded(name, fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok then
    log("error", name .. ": " .. tostring(err))
    if geterrorhandler then geterrorhandler()(err) end
  end
end

-- Window -------------------------------------------------------------------------
local show
local frame, rows, logFrame = nil, {}, nil
-- ROWS: rows made (the most a tall window shows); AUTO: rows of a window
-- you never resized. Size bounds: MIN_W..MAX_W, MIN_H..MAX_H.
local ROWS, AUTO, ROW_H, W, TOP = 16, 10, 44, 420, 58
local MIN_W, MAX_W, MIN_H, MAX_H = 340, 900, TOP + 12 + 2 * ROW_H, TOP + 26 + 16 * ROW_H

-- You carry the quest of a tip, or a step of its chain (set further down).
local carrying = function() return false end

local rewardLines, questWorth
-- Beside the window, on the side with room (people keep it in a corner), so
-- the item and its comparison never cover it.
local function rowTooltip(r)
  local tip = r.tip
  GameTooltip:SetOwner(r, "ANCHOR_NONE")
  GameTooltip:ClearAllPoints()
  local dy = (r:GetTop() or 0) - (frame:GetTop() or 0)
  local x = frame:GetCenter() or 0
  if x < (UIParent:GetWidth() or 0) / 2 then GameTooltip:SetPoint("TOPLEFT", frame, "TOPRIGHT", 6, dy)
  else GameTooltip:SetPoint("TOPRIGHT", frame, "TOPLEFT", -6, dy) end
  if tip.item then GameTooltip:SetItemByID(tip.item) else GameTooltip:SetText(tip.head, 1, 0.82, 0) end
  if tip.q and carrying(tip.q) then GameTooltip:AddLine(L().haveQuestTip, 0.4, 0.8, 1) end
  if tip.q and questWorth then
    local lines = questWorth(tip.q)
    if #lines > 0 then
      GameTooltip:AddLine(" ")
      GameTooltip:AddLine(Api.questName(tip.q), 1, 0.82, 0)
      for _, line in ipairs(lines) do GameTooltip:AddLine("  " .. line, 1, 1, 1) end
    end
  end
  for _, line in ipairs(tip.lines or {}) do GameTooltip:AddLine(line, 1, 1, 1) end
  local gt = giverText(tip.giver)
  if gt then
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(gt, 0.4, 0.8, 1)
    if tip.giver.x then GameTooltip:AddLine(L().clickArrow, 0.6, 0.6, 0.6) end
  end
  if tip.skip then GameTooltip:AddLine(L().skipHint, 0.6, 0.6, 0.6) end
  GameTooltip:Show()
end

-- A tip marked "Listo" (done) or dismissed (gone) is kept with what it
-- showed, for its tab; older saves only have `true` and stay hidden.
local leadLine, xpText
local function inProgress()
  local tips, seen = {}, {}
  for _, st in ipairs(myPath()) do
    if st.q and not seen[st.q] and not Api.questDone(st.q) and carrying(st.q) then
      seen[st.q] = true
      local key = "q" .. st.q .. ":" .. st.i
      if not off(key) then
        local g = gain(st.i)
        local src = st.a == "class" and string.format(L().classQuest, st.qn or "?") or string.format(L().quest, st.qn or "?")
        local worth = g and gainText(g) or leadLine(st.q) or ("|cffaaaaaa" .. L().noLonger .. "|r")
        local xp = xpText(st.q)
        tips[#tips + 1] = { key = key, item = st.i, head = Api.itemName(st.i), src = src, gain = worth .. (xp and (" · " .. xp) or ""),
          giver = D.givers[st.q], title = st.qn, order = st.l, q = st.q }
      end
    end
  end
  for dname, list in pairs(D.dquests or {}) do
    for _, e in ipairs(list) do
      if not seen[e.q] and Api.onQuest(e.q) then
        seen[e.q] = true
        local key = "k" .. e.q
        if not off(key) then
          local lv = D.dlevels[dname] or { e.l or 0, e.l or 0 }
          tips[#tips + 1] = { key = key, icon = QUEST_ICON, head = string.format(L().forDungeon, dname, lv[1], lv[2]),
            src = Api.questName(e.q), gain = xpText(e.q), giver = D.givers[e.q], title = e.qn, order = lv[1], q = e.q }
        end
      end
    end
  end
  table.sort(tips, function(a, b) return a.order < b.order end)
  return tips
end

-- The gear a quest rewards, as lines: "item: +12% over yours" (your race,
-- faction and spec; nothing for pieces nobody in your spec wears).
local function smallestBag()
  local n = GetContainerNumSlots or (C_Container and C_Container.GetContainerNumSlots)
  if not n then return nil end
  local least
  for bag = 1, 4 do
    local slots = readable(n(bag)) or 0
    least = least and math.min(least, slots) or slots
  end
  return least
end
function rewardLines(qid, onlyUpgrades)
  local out = {}
  for _, b in ipairs(D.qbag and D.qbag[qid] or {}) do
    local least = smallestBag()
    local better = least and b[2] > least
    if better or not onlyUpgrades then
      out[#out + 1] = string.format(better and L().bagBetter or L().bagSame, Api.itemName(b[1]), b[2], least or 0)
    end
  end
  local f, me = myFaction():sub(1, 1), raceLetter()
  for _, id in ipairs(D.qr and D.qr[qid] or {}) do
    local ok = false
    for _, e in ipairs(D.iq[id] or {}) do
      if e[1] == qid and (not e[2] or e[2] == f) and (not e[3] or e[3]:find(me, 1, true)) then ok = true end
    end
    if ok and value(id) > 0 then
      local g = gain(id)
      if g or not onlyUpgrades then
        out[#out + 1] = Api.itemName(id) .. ": " .. (g and gainText(g) or (owned(id) and L().haveIt or L().noUpgrade))
      end
    end
  end
  return out
end
-- Quests a step opens further on that reward gear: { step -> { quest… } }.
local leads
local function leadsOf(q)
  if not leads then
    leads = {}
    for r in pairs(D.qr or {}) do
      local seen, p = {}, D.qpre[r]
      while p and not seen[p] do
        seen[p] = true
        for _, a in ipairs(D.qalt and D.qalt[p] or { p }) do
          leads[a] = leads[a] or {}
          table.insert(leads[a], r)
        end
        p = D.qpre[p]
      end
    end
  end
  return leads[q] or {}
end
-- "Leads to <quest>: <item> +12%" when a later step of its chain is an upgrade.
function leadLine(q)
  for _, r in ipairs(leadsOf(q)) do
    if not Api.questDone(r) then
      local up = rewardLines(r, true)
      if #up > 0 then return string.format(L().leadsTo, Api.questName(r), up[1]) end
    end
  end
end
function xpText(q)
  local xp = Api.questXP(q)
  if not xp or xp <= 0 then return nil end
  return string.format(L().xp, BreakUpLargeNumbers and BreakUpLargeNumbers(xp) or tostring(xp))
end
-- What a quest is worth to you, in lines: its gear (or that none helps you
-- any more), the chain's later upgrade, its XP.
function questWorth(q)
  local lines = rewardLines(q)
  local up = rewardLines(q, true)
  if #lines > 0 and #up == 0 then
    local lead = leadLine(q)
    if lead then lines[#lines + 1] = lead end
  elseif #lines == 0 then
    local lead = leadLine(q)
    if lead then lines[#lines + 1] = lead end
  end
  local xp = xpText(q)
  if xp then lines[#lines + 1] = xp end
  return lines
end
-- Hovering an NPC: its quests for you (not done, your race), with their gear,
-- what they lead to and their XP.
local function npcLines(npcId)
  local out = {}
  local me, lvl = raceLetter(), UnitLevel("player")
  for _, qid in ipairs(D.npcq and D.npcq[npcId] or {}) do
    local r = D.qrace and D.qrace[qid]
    local req = D.qreq and D.qreq[qid]
    -- Quests you can take now or within 5 levels.
    if not Api.questDone(qid) and (not r or r:find(me, 1, true)) and (not req or req <= lvl + 5) then
      local lines = questWorth(qid)
      -- A quest with a timer: say it before you take it.
      local tm = D.qtimer and D.qtimer[qid]
      if tm then
        table.insert(lines, 1, "|cffff9933" .. (tm > 0 and string.format(L().timerMin, tm) or L().timer) .. "|r")
      end
      if #lines > 0 then
        local name = Api.questName(qid) .. (Api.onQuest(qid) and (" · " .. L().haveQuestShort) or "")
          .. (req and req > lvl and (" · " .. string.format(L().fromLevel, req)) or "")
        out[#out + 1] = { name, lines }
      end
    end
  end
  return out
end

local render, archive
function archive(tip, kind)
  cdb[kind][tip.key] = { item = tip.item, icon = tip.icon, head = tip.head, src = tip.src, when = time() }
end
-- Hidden tips, newest first: marked done or dismissed (kind says which).
local function archived()
  local list = {}
  for _, kind in ipairs({ "done", "gone" }) do
    for key, v in pairs(cdb[kind]) do
      if type(v) == "table" then
        list[#list + 1] = { key = key, item = v.item, icon = v.icon, head = v.head or key, when = v.when or 0, kind = kind,
          src = v.src or "" }
      end
    end
  end
  table.sort(list, function(a, b) return a.when > b.when end)
  return list
end

local function makeRow(i)
  local r = CreateFrame("Button", nil, frame)
  r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  r:SetHeight(ROW_H)
  r:SetPoint("TOPLEFT", 10, -TOP - (i - 1) * ROW_H)
  r:SetPoint("RIGHT", frame, "RIGHT", -10, 0)
  r.have = r:CreateTexture(nil, "BACKGROUND")
  r.have:SetAllPoints()
  r.have:SetColorTexture(0.15, 0.45, 0.75, 0.25)
  r.have:Hide()
  r.icon = r:CreateTexture(nil, "ARTWORK")
  r.icon:SetSize(32, 32)
  r.icon:SetPoint("LEFT", 0, 0)
  local function line(font, anchor, dy)
    local fs = r:CreateFontString(nil, "OVERLAY", font)
    fs:SetPoint("TOPLEFT", anchor, anchor == r.icon and "TOPRIGHT" or "BOTTOMLEFT", anchor == r.icon and 6 or 0, dy)
    fs:SetPoint("RIGHT", -26, 0)
    fs:SetJustifyH("LEFT")
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    return fs
  end
  r.head = line("GameFontNormal", r.icon, 2)
  r.src = line("GameFontHighlightSmall", r.head, -1)
  r.gain = line("GameFontDisableSmall", r.src, -1)
  r.gain:SetTextColor(0.4, 1, 0.4)
  r.dismiss = CreateFrame("Button", nil, r, "UIPanelCloseButton")
  r.dismiss:SetSize(22, 22)
  r.dismiss:SetPoint("RIGHT", 2, 0)
  r.dismiss:SetScript("OnClick", function()
    GameTooltip:Hide()
    if frame.tab == "hidden" then cdb.done[r.tip.key] = nil; cdb.gone[r.tip.key] = nil; log("restore", tipWords(r.tip))
    else archive(r.tip, "done"); log("done", tipWords(r.tip)) end
    render()
  end)
  r.dismiss:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(frame.tab == "hidden" and L().restoreTip or L().dismissTip, 1, 1, 1, 1, true); GameTooltip:Show()
  end)
  r.dismiss:SetScript("OnLeave", function() GameTooltip:Hide() end)
  r:SetScript("OnEnter", rowTooltip)
  r:SetScript("OnLeave", function() GameTooltip:Hide() end)
  -- An item from a quest: the step of its chain you're at (as Shift+click on
  -- any item); anything else: who gives it.
  r:SetScript("OnClick", function(self, button)
    local tip = self.tip
    log("click", (button == "RightButton" and "right " or "") .. tipWords(tip))
    if button == "RightButton" then
      if tip.skip then SF.skipDungeon(tip.skip) end
      return
    end
    if tip.talent then
      if not InCombatLockdown() then pcall(function() if ToggleTalentFrame then ToggleTalentFrame() end end) end
      return
    end
    if tip.q and SF.markQuest then SF.markQuest(tip.q, tip.item and Api.itemName(tip.item) or tip.title) return end
    if tip.item and SF.markItem and SF.markItem(tip.item) then return end
    waypoint(tip.giver, tip.title or tip.head)
  end)
  return r
end

local function makeFrame()
  frame = CreateFrame("Frame", "ShamanForeverGuideFrame", UIParent)
  frame:SetSize(cdb.size and cdb.size[1] or W, 100)
  frame:SetResizable(true)
  if frame.SetResizeBounds then frame:SetResizeBounds(MIN_W, MIN_H, MAX_W, MAX_H)
  elseif frame.SetMinResize then frame:SetMinResize(MIN_W, MIN_H); frame:SetMaxResize(MAX_W, MAX_H) end
  local grip = CreateFrame("Button", nil, frame)
  grip:SetSize(16, 16)
  grip:SetPoint("BOTTOMRIGHT", -2, 2)
  grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
  grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
  grip:SetScript("OnMouseDown", function() if cdb.locked then return end frame.sizing = true; frame:StartSizing("BOTTOMRIGHT") end)
  grip:SetScript("OnMouseUp", function()
    frame:StopMovingOrSizing()
    frame.sizing = false
    cdb.size = { math.floor(frame:GetWidth() + 0.5), math.floor(frame:GetHeight() + 0.5) }
    render()
  end)
  grip:SetScript("OnDoubleClick", function() cdb.size = nil; frame:SetWidth(W); render() end)
  grip:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:SetText(L().resizeTip, 1, 1, 1, 1, true); GameTooltip:Show()
  end)
  grip:SetScript("OnLeave", function() GameTooltip:Hide() end)
  -- Lock: neither moving nor resizing (for click-happy hands).
  local lock = CreateFrame("Button", nil, frame)
  lock:SetSize(16, 16)
  lock:SetPoint("RIGHT", grip, "LEFT", -2, 0)
  local function paintLock()
    local tex = cdb.locked and "Interface\\Buttons\\LockButton-Locked-Up" or "Interface\\Buttons\\LockButton-Unlocked-Up"
    lock:SetNormalTexture(tex)
    grip:SetAlpha(cdb.locked and 0.25 or 1)
  end
  lock:SetScript("OnClick", function() cdb.locked = not cdb.locked; paintLock() end)
  lock:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:SetText(cdb.locked and L().unlockTip or L().lockTip, 1, 1, 1, 1, true); GameTooltip:Show()
  end)
  lock:SetScript("OnLeave", function() GameTooltip:Hide() end)
  paintLock()
  -- While dragging the corner: as many rows as fit.
  frame:SetScript("OnSizeChanged", function() if frame.sizing then render() end end)
  -- Per character; a new one starts where you last left it on another.
  local pos = cdb.pos or db.pos
  if pos then frame:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else frame:SetPoint("TOPRIGHT", -220, -180) end
  -- Under the game's windows (quest and gossip dialogs, bags): you can
  -- still read and accept a quest where the window sits.
  frame:SetFrameStrata("LOW")
  frame:SetClampedToScreen(true)
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", function(self) if not cdb.locked then self:StartMoving() end end)
  frame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, rel, x, y = self:GetPoint()
    cdb.pos = { point, rel, x, y }
    db.pos = cdb.pos
  end)
  local bg = frame:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(0.04, 0.05, 0.08, 0.92)
  local bar = frame:CreateTexture(nil, "BORDER")
  bar:SetPoint("TOPLEFT"); bar:SetPoint("TOPRIGHT"); bar:SetHeight(2)
  bar:SetColorTexture(0, 0.44, 0.87, 1)
  frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  frame.title:SetPoint("TOPLEFT", 10, -10)
  frame.title:SetPoint("RIGHT", -130, 0)
  frame.title:SetJustifyH("LEFT")
  if frame.title.SetWordWrap then frame.title:SetWordWrap(false) end
  local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", 2, 2)
  close:SetScript("OnClick", function() frame:Hide(); cdb.shown = false end)
  frame.spec = CreateFrame("Button", nil, frame)
  frame.spec:SetSize(100, 18)
  frame.spec:SetPoint("TOPRIGHT", -28, -10)
  frame.spec.text = frame.spec:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  frame.spec.text:SetPoint("RIGHT")
  frame.spec:SetScript("OnClick", function()
    cdb.spec = D.specs[specIndex() % #D.specs + 1]
    SF.open(true)
  end)
  frame.spec:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:SetText(L().specTip, 1, 1, 1); GameTooltip:Show()
  end)
  frame.spec:SetScript("OnLeave", function() GameTooltip:Hide() end)
  frame.empty = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  frame.empty:SetPoint("TOPLEFT", 10, -TOP - 4)
  frame.empty:SetPoint("RIGHT", -10, 0)
  frame.empty:SetJustifyH("LEFT")
  frame.more = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  -- Tabs: the tips, the ones marked done, the dismissed ones.
  frame.tab = "next"
  frame.tabs = {}
  local x = 10
  for _, kind in ipairs({ "next", "prog", "hidden", "gear", "pre" }) do
    local b = CreateFrame("Button", nil, frame)
    b:SetHeight(20)
    b:SetPoint("TOPLEFT", x, -32)
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.text:SetPoint("LEFT", 4, 0)
    b.line = b:CreateTexture(nil, "ARTWORK")
    b.line:SetPoint("BOTTOMLEFT"); b.line:SetPoint("BOTTOMRIGHT"); b.line:SetHeight(2)
    b.line:SetColorTexture(0, 0.44, 0.87, 1)
    b:SetScript("OnClick", function() frame.tab = kind; render() end)
    b:SetWidth(120)
    frame.tabs[kind] = b
    x = x + 124
  end
  -- What a click does, under the list.
  frame.hint = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  frame.hint:SetJustifyH("LEFT")
  for i = 1, ROWS do rows[i] = makeRow(i) end
end

-- Shows a list of tips with a title.
-- The quest log changed: repaint the open window (you just took a quest).
local function repaint()
  if frame and frame:IsShown() then show(frame.lastTitle or "", frame.lastTips or {}, true) end
end
function show(title, tips, keepTab)
  if not frame then makeFrame() end
  frame.lastTitle, frame.lastTips = title, tips
  if not keepTab then frame.tab = "next" end
  render()
end
function render()
  local tab = frame.tab
  local tips = {}
  local prog = inProgress()
  if tab == "next" then
    -- What you already carry is under "En curso".
    for _, t in ipairs(frame.lastTips or {}) do
      if not off(t.key) and not (t.q and carrying(t.q)) then tips[#tips + 1] = t end
    end
    -- Opened by itself and nothing left (all done or dismissed): it goes
    -- away. Opened by you, it stays.
    if frame.auto and #tips == 0 and frame:IsShown() then
      frame.auto = false
      frame:Hide()
      cdb.shown = false
      return
    end
  elseif tab == "prog" then
    tips = prog
  elseif tab == "gear" then
    tips = gearTips()
  elseif tab == "pre" then
    tips = preTips()
  else
    tips = archived()
  end
  local counts = { prog = #prog, hidden = #archived() }
  local labels = { prog = L().tabProg, hidden = L().tabHidden }
  for kind, b in pairs(frame.tabs) do
    local label = kind == "next" and L().tabNext or kind == "gear" and L().tabGear or kind == "pre" and L().tabPre or string.format(labels[kind], counts[kind])
    b.text:SetText(label)
    b:SetWidth(b.text:GetStringWidth() + 10)
    b.line:SetShown(kind == tab)
    b.text:SetTextColor(kind == tab and 1 or 0.6, kind == tab and 0.82 or 0.6, kind == tab and 0 or 0.6)
  end
  frame.tabs.prog:SetPoint("TOPLEFT", frame.tabs.next, "TOPRIGHT", 6, 0)
  frame.tabs.hidden:SetPoint("TOPLEFT", frame.tabs.prog, "TOPRIGHT", 6, 0)
  frame.tabs.gear:SetPoint("TOPLEFT", frame.tabs.hidden, "TOPRIGHT", 6, 0)
  frame.tabs.pre:SetPoint("TOPLEFT", frame.tabs.gear, "TOPRIGHT", 6, 0)
  frame.title:SetText(frame.lastTitle or "")
  frame.spec.text:SetText(string.format(L().spec, specName()))
  local fit = cdb.size and math.max(1, math.min(ROWS, math.floor(((frame.sizing and frame:GetHeight() or cdb.size[2]) - TOP - 26) / ROW_H))) or AUTO
  for i = 1, ROWS do
    local r, tip = rows[i], i <= fit and tips[i] or nil
    r.tip = tip
    if tip then
      r.icon:SetTexture(tip.icon or Api.icon(tip.item))
      r.head:SetText(tip.head)
      r.src:SetText(tip.src)
      local have = tip.q and carrying(tip.q)
      r.have:SetShown(have and true or false)
      r.gain:SetText(have and (L().haveQuest .. (tip.gain and (" · " .. tip.gain) or "")) or tip.gain or "")
      r:SetAlpha((tab == "next" or tab == "prog" or tab == "gear" or tab == "pre") and 1 or 0.75)
      r.dismiss:SetShown(tab ~= "gear" and tab ~= "pre")
      r:Show()
    else
      r:Hide()
    end
  end
  local n = math.min(#tips, fit)
  frame.empty:SetText(#tips == 0 and (tab == "next" and L().nothing or tab == "prog" and L().nothingProg or tab == "pre" and L().preNone or L().nothingHidden) or "")
  frame.more:ClearAllPoints()
  frame.more:SetPoint("TOPLEFT", 10, -TOP - 4 - n * ROW_H)
  frame.more:SetText(#tips > fit and string.format(L().more, #tips - fit) or "")
  local extra = #tips > fit and 14 or 0
  frame.hint:ClearAllPoints()
  frame.hint:SetPoint("TOPLEFT", 10, -TOP - 4 - n * ROW_H - extra)
  frame.hint:SetPoint("RIGHT", -40, 0)
  frame.hint:SetText(n > 0 and (tab == "hidden" and L().hintHidden or tab == "gear" and L().hintGear or tab == "pre" and L().hintPre or L().hint) or "")
  if not frame.sizing then
    if cdb.size then frame:SetSize(cdb.size[1], cdb.size[2])
    else frame:SetHeight(#tips == 0 and (TOP + 34) or (TOP + 26 + n * ROW_H + extra)) end
  end
  frame:Show()
  cdb.shown = true
end

-- Tips shown by themselves are marked seen: they don't pop up again.
local pending
-- How much a tip matters now: upgrades on your route and for your level
-- first, by how much they improve.
local function priority(t)
  local lvl = UnitLevel("player")
  local p = 0
  if t.onRoute then p = p + 2 end
  if t.item then p = p + math.min(t.pct or 0.25, 2) end
  if (t.order or 99) <= lvl then p = p + 1 end
  if t.cat == "prof" then p = p + 0.3 end
  return p
end
local POPUP_MAX = 3
local function popup(title, tips)
  local new = {}
  for _, tip in ipairs(tips) do if not cdb.seen[tip.key] and not tip.pinned then new[#new + 1] = tip end end
  if #new == 0 then return end
  for _, tip in ipairs(new) do cdb.seen[tip.key] = true end
  -- Only the few that matter most pop up; the rest wait in /sf.
  local total = #new
  local said = {}
  for _, tip in ipairs(new) do said[#said + 1] = tipWords(tip) end
  log("pop", plain(title) .. " (" .. total .. "): " .. table.concat(said, " ; "))
  if total > POPUP_MAX then
    table.sort(new, function(a, b) return priority(a) > priority(b) end)
    for i = #new, POPUP_MAX + 1, -1 do table.remove(new, i) end
    table.sort(new, function(a, b) return (a.order or 0) < (b.order or 0) end)
    say(string.format(L().chatNewMore, total, POPUP_MAX))
  else
    say(string.format(L().chatNew, total))
  end
  if cdb.quiet then return end
  -- Never in the middle of a fight: after it.
  if InCombatLockdown() then pending = { title, new } return end
  show(title, new)
  frame.live, frame.auto = false, true
end

local function craftTips()
  local tips, best, lvl, faction = {}, {}, UnitLevel("player"), myFaction()
  for prof, p in pairs(myProfessions()) do
    for _, c in ipairs(D.crafts and D.crafts[prof] or {}) do
      local id, req, skill = c[1], c[2], c[3]
      if skill <= p.max and req <= lvl + cdb.lead and req > lvl - STALE then
        local g = gain(id)
        local key = "c" .. id
        if g and not off(key) then
          local learn = c[4] == "f" and string.format(L().learnFavor, c[5] or 0, (faction == "alliance" and c[7] or c[6]) or "?")
            or L().learnTrainer
          local need = p.skill < skill and (" · |cffff9933" .. string.format(L().skillNeed, skill - p.skill) .. "|r") or ""
          local tip = { key = key, item = id, head = Api.itemName(id),
            src = string.format(L().craft, p.name, skill) .. need .. " · " .. learn, gain = gainText(g) .. " · " .. whenText(req),
            order = req, cat = "prof", v = g.v, slot = g.slot, skill = skill }
          -- One per slot: the best one (the easier to make on a tie).
          local cur = best[g.slot]
          if not cur or tip.v > cur.v or (tip.v == cur.v and tip.skill < cur.skill) then best[g.slot] = tip end
        end
      end
    end
  end
  for _, tip in pairs(best) do tips[#tips + 1] = tip end
  table.sort(tips, function(a, b) return a.order < b.order end)
  return tips
end

-- How long a piece made now lasts: the first level where your gear path
-- (quests, dungeons, vendors) or a better recipe of yours replaces it; nil
-- when nothing does.
local function lastsUntil(id)
  local it = D.items[id]
  if not it then return nil end
  local v, from = value(id), math.max(UnitLevel("player"), it.r or 1)
  local best
  local function consider(other, l, how)
    local o = D.items[other]
    if o and other ~= id and o.s == it.s and l > from and value(other) > v * D.upgrade and (not best or l < best.l) then
      best = { l = l, i = other, how = how }
    end
  end
  for _, st in ipairs(myPath()) do consider(st.i, st.l, "path") end
  for prof in pairs(myProfessions()) do
    for _, c in ipairs(D.crafts and D.crafts[prof] or {}) do consider(c[1], c[2], "craft") end
  end
  return best
end
-- Whether to make a piece now: "yes", "soon" (in a few levels), "short"
-- (replaced too soon to spend the materials on it), "no" (no better than
-- what you have), "have", "later" (far off); nil: not gear for your spec.
local SOON, SHORT = 3, 2
local function craftVerdict(id)
  local it = D.items[id]
  if not it or value(id) <= 0 then return nil end
  if owned(id) then return "have" end
  local lvl, req = UnitLevel("player"), it.r or 1
  if req > lvl + SOON then return "later" end
  if not gain(id) then return "no" end
  local last = lastsUntil(id)
  if last and last.l - math.max(lvl, req) <= SHORT then return "short", last end
  return req > lvl and "soon" or "yes", last
end

-- Off the route and worth a detour: OFF without a Polestar route, ROUTE_OFF
-- with one (you follow it; only a big upgrade is worth leaving it).
local FAR, OFF, ROUTE_OFF = 0.35, 0.2, 0.35
local function nearby(tips)
  if cdb.showFar then return tips end
  local mine, out = myContinent(), {}
  for _, t in ipairs(tips) do
    local keep = true
    if mine and t.where and t.where ~= mine then
      keep = (t.pct or 0) >= FAR
      if keep then t.gain = (t.gain or "") .. " · |cffffd100" .. L().worthTrip .. "|r" end
    elseif t.offRoute then
      keep = (t.pct or 0) >= (t.minPct or OFF)
    end
    if keep then out[#out + 1] = t end
  end
  return out
end
local function upcoming()
  local info = routeInfo()
  local tips, inRoute = {}, {}
  for _, d in ipairs(info and info.dungeons or {}) do inRoute[d.name], inRoute[d.data or d.name] = true, true end
  -- With a route, the next dungeon's row says which of its quests you still
  -- need; the pick-up rows (every dungeon in range) are only noise.
  local told = {}
  if not info then
    for _, t in ipairs(pickupTips(false)) do
      tips[#tips + 1] = t
      if t.item then told[t.item] = true end
    end
  end
  for _, t in ipairs(pathTips()) do if not told[t.item] then tips[#tips + 1] = t end end
  if info then
    -- Upgrades the route gets you go first, with the guide that does them;
    -- the rest is off the route (shown only when it's worth it).
    for _, t in ipairs(tips) do
      if t.item then
        local g = t.q and info.quests[t.q]
        local label = g and (type(g.title) == "string" and g.title or "?") or (t.dungeon and inRoute[t.dungeon] and t.dungeon)
        if label then
          t.onRoute, t.offRoute, t.where = true, false, nil
          t.src = t.src .. " · |cff40c0ff" .. string.format(L().onRoute, label) .. "|r"
        elseif t.kind == "quest" or t.kind == "route" or t.kind == "dquest" then
          t.minPct = ROUTE_OFF
          -- (Our own route gives way to Polestar's; class quests are in its class guides.)
          t.offRoute = true
          t.order = t.order + 0.5
        end
      end
    end
  end
  tips = nearby(tips)
  if info then
    for _, t in ipairs(tips) do
      if t.offRoute and t.item then t.src = t.src .. " · |cff999999" .. L().offRouteTag .. "|r" end
    end
    local nd = nextDungeonTip(info)
    if nd then tips[#tips + 1] = nd end
    -- Your spec and the route's: Enhancement routes ("-enh") count on its
    -- weapons; Elemental and Restoration have their own ("-cast").
    local gid = type(info.guide.id) == "string" and info.guide.id or ""
    local pack = gid:match("^(sf%-[%a]+%-)")
    local caster = cdb.spec == "Elemental" or cdb.spec == "Restoration"
    if pack and ((caster and gid:find("^sf%-%a+%-enh/")) or (not caster and gid:find("^sf%-%a+%-cast/"))) then
      tips[#tips + 1] = { key = "r" .. pack .. cdb.spec, icon = "Interface\\Icons\\INV_Misc_Map_01", pinned = true,
        head = caster and L().routeForCaster or L().routeForEnh, src = L().routeSwitchHow, gain = "", order = -2e9, cat = "world" }
    end
  end
  for _, t in ipairs(craftTips()) do tips[#tips + 1] = t end
  for _, t in ipairs(campTips()) do tips[#tips + 1] = t end
  local tt = talentTip()
  if tt and not off(tt.key) then tips[#tips + 1] = tt end
  local tr = trainTip()
  if tr and not off(tr.key) then tips[#tips + 1] = tr end
  for _, t in ipairs(classQuestTips()) do tips[#tips + 1] = t end
  table.sort(tips, function(a, b) return a.order < b.order end)
  return tips
end

-- What the window shows: the dungeon you're in, the dungeon your Polestar
-- route has you run now, or everything coming up.
local function currentView()
  local dname = currentDungeon()
  if dname then return string.format(L().inDungeon, dname), dungeonTips(dname) end
  local info = routeInfo()
  if info and info.now then
    local tips = dungeonTips(info.nowData or info.now)
    if tips[1] and tips[1].key:sub(1, 1) == "s" then tips[1].skip = info.now end
    return string.format(L().routeStep, info.now), tips
  end
  return string.format(L().upcoming, UnitLevel("player")), upcoming()
end

-- "/sf": open or close the window.
function SF.open(keep)
  if frame and frame:IsShown() and not keep then frame:Hide(); cdb.shown = false return end
  local title, tips = currentView()
  show(title, tips)
  frame.live, frame.auto = true, false
end

-- Recompute what the window shows (a moment later, once; not in combat),
-- keeping the tab if it's still the same view.
local refreshPending
function refresh()
  if refreshPending then return end
  refreshPending = true
  C_Timer.After(0.5, function()
    refreshPending = false
    if frame and frame:IsShown() and not InCombatLockdown() then
      local title, tips = currentView()
      show(title, tips, title == frame.lastTitle)
      frame.live = true
    end
  end)
end

-- Polestar moved to another step or guide: the window follows (a moment
-- later, once; not in combat).
local polestarHooked
local function followPolestar()
  local P = polestar()
  if polestarHooked or not P or type(P.On) ~= "function" then return end
  polestarHooked = true
  local function again() routeCache = nil; refresh() end
  pcall(P.On, "STEP_CHANGED", again)
  pcall(P.On, "GUIDE_CHANGED", again)
end

-- Minimap button: click shows or hides the window; drag it around the edge.
local mmButton
local function placeMinimapButton()
  local a = math.rad(cdb.mmAngle or db.mmAngle or 200)
  local r = (Minimap:GetWidth() or 140) / 2 + 8
  mmButton:ClearAllPoints()
  mmButton:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
end
local function makeMinimapButton()
  if mmButton or not Minimap then return end
  local b = CreateFrame("Button", "ShamanForeverGuideMinimapButton", Minimap)
  mmButton = b
  b:SetSize(31, 31)
  b:SetFrameStrata("MEDIUM")
  b:SetFrameLevel(8)
  b:RegisterForClicks("AnyUp")
  b:RegisterForDrag("LeftButton")
  b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
  local bg = b:CreateTexture(nil, "BACKGROUND")
  bg:SetSize(20, 20)
  bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
  bg:SetPoint("TOPLEFT", 7, -5)
  local icon = b:CreateTexture(nil, "ARTWORK")
  icon:SetSize(17, 17)
  icon:SetTexture("Interface\\Icons\\Spell_Nature_LightningShield")
  icon:SetPoint("TOPLEFT", 7, -6)
  local border = b:CreateTexture(nil, "OVERLAY")
  border:SetSize(53, 53)
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  border:SetPoint("TOPLEFT")
  b:SetScript("OnClick", function(_, button) if button == "RightButton" then SF.options() else SF.open() end end)
  b:SetScript("OnDragStart", function(self)
    self:SetScript("OnUpdate", function()
      local mx, my = Minimap:GetCenter()
      local px, py = GetCursorPosition()
      local scale = Minimap:GetEffectiveScale()
      cdb.mmAngle = math.deg(math.atan2(py / scale - my, px / scale - mx))
      placeMinimapButton()
    end)
  end)
  b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText("Shaman Forever Guide", 1, 0.82, 0)
    GameTooltip:AddLine(L().mmTip, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  placeMinimapButton()
  b:SetShown(not cdb.mmHide)
end
-- The minimap's addon list (Addon Compartment), named in the .toc, and the
-- key bindings (Bindings.xml; Esc > Options > Keybindings > AddOns).
function ShamanForeverGuide_Toggle() SF.open() end
function ShamanForeverGuide_MarkFirst()
  if not frame or not frame.lastTips then SF.open(true) end
  for _, t in ipairs(frame and frame.lastTips or {}) do
    if not off(t.key) and not (t.q and carrying(t.q)) and not t.pinned then
      if t.q and SF.markQuest then SF.markQuest(t.q, t.item and Api.itemName(t.item) or t.title)
      elseif t.item and SF.markItem and SF.markItem(t.item) then
      else waypoint(t.giver, t.title or t.head) end
      return
    end
  end
  say(L().nothing)
end
BINDING_HEADER_SHAMANFOREVER = "Shaman Forever Guide"
BINDING_NAME_SHAMANFOREVER_TOGGLE = (GetLocale() or ""):sub(1, 2) == "es" and "Mostrar u ocultar la ventana" or "Show or hide the window"
BINDING_NAME_SHAMANFOREVER_MARK = (GetLocale() or ""):sub(1, 2) == "es" and "Marcar en el mapa el primer aviso" or "Mark the first tip on the map"

-- Events -------------------------------------------------------------------------
local function zoneTips()
  local z = here()
  -- With a Polestar route it already walks you through the zone: only the
  -- upgrades of this zone the route gets you (or big ones off it).
  if routeInfo() then
    local tips = {}
    for _, t in ipairs(upcoming()) do
      if t.item and t.giver and areaName(t.giver.z) == z and (t.onRoute or (t.pct or 0) >= ROUTE_OFF) then tips[#tips + 1] = t end
    end
    return tips
  end
  local tips = pickupTips(true)
  for _, t in ipairs(pathTips(function(st) return st.a ~= "dquest" and st.a ~= "class" and zoneName(st.z) == z end)) do tips[#tips + 1] = t end
  -- Your trainer is here and you have spells to learn.
  local tr = trainTip()
  if tr and tr.giver and areaName(tr.giver.z) == z and not off(tr.key) then tips[#tips + 1] = tr end
  -- The campfire quest, when its giver is here.
  local go = outdoorsTip()
  if go and go.giver and areaName(go.giver.z) == z then tips[#tips + 1] = go end
  -- A totem quest you can start here.
  for _, t in ipairs(classQuestTips()) do
    if t.giver and t.giver.z and areaName(t.giver.z) == z and not Api.onQuest(t.q) then tips[#tips + 1] = t end
  end
  table.sort(tips, function(a, b) return a.order < b.order end)
  return tips
end

local lastZone, lastDungeon
local function onZone()
  local dname = currentDungeon()
  if dname ~= lastDungeon then
    if lastDungeon then log("out", lastDungeon) end
    if dname then log("in", dname) end
    lastDungeon = dname
  end
  if dname then
    popup(string.format(L().inDungeon, dname), dungeonTips(dname))
    return
  end
  local z = here()
  if z ~= lastZone then
    lastZone = z
    log("zone")
    popup(string.format(L().inZone, z), zoneTips())
  end
end

-- Polestar (0.2.4+) has our Shaman plan and reminds you of talent points.
local function polestarTalents()
  local P = polestar()
  local T = P and P.Talents
  if type(T) ~= "table" or not (T.Data and T.Get) then return false end
  local ok, on = pcall(function() return T.Data("SHAMAN") and T.Get("enabled") ~= false and T.Get("reminder") ~= false end)
  return ok and on and true or false
end

local function onLevel(lvl)
  log("level")
  if cdb.talents and not polestarTalents() then
    local t = talentLine(lvl)
    if t then say(t) end
  end
  popup(string.format(L().upcoming, lvl), zoneTips())
end

-- Quest XP as the game pays it, for the route planner: the data lacks it
-- for some of Forever's new quests (scripts/import-quest-xp.js reads it from
-- the SavedVariables). Account-wide: { [quest id] = { xp, your level } };
-- the reward window and the turn-in both tell.
local function noteXp(id, xp)
  id, xp = readable(id), readable(xp)
  if type(id) ~= "number" or id <= 0 or type(xp) ~= "number" or xp <= 0 then return end
  db.qxp = db.qxp or {}
  db.qxp[id] = { xp, UnitLevel("player") }
end
local function noteRewardXp()
  local id = GetQuestID and GetQuestID()
  local xp = GetRewardXP and GetRewardXP()
  pcall(noteXp, id, xp)
end

-- The profession window's panel (further down).
local craftPanel, paintCrafts, showCraftPanel, hideCraftPanel
-- The scanner and the gold log live in one table: the main chunk is at
-- Lua 5.1's limit of 200 locals.
local Scan = (function()
  -- Levels of the hostile units you see (target, mouseover, nameplates): a
  -- skinned corpse's level is known even when it isn't your target.
  local unitLevel = {}
  -- When you last skinned: a loot window right after it is a skin; leather in
  -- any other is what the beast dropped when it died.
  local skinnedAt, skinning, lootDone = nil, false, false
  -- A skin waiting for the loot to reach your bags: what's counted is what
  -- came in (the loot window's quantity isn't always right).
  local pendingSkin
  local SKINNING = { [8613] = true, [8617] = true, [8618] = true, [10768] = true }
  local function isSkinning(spell)
    if SKINNING[spell] then return true end
    local name = GetSpellInfo and GetSpellInfo(spell)
    if not name and C_Spell and C_Spell.GetSpellInfo then local i = C_Spell.GetSpellInfo(spell) name = i and i.name end
    name = readable(name)
    return name == "Skinning" or name == "Desuello" or name == "Desollar"
  end
  local function noteUnit(unit)
    local guid = UnitGUID and readable(UnitGUID(unit))
    local lvl = readable(UnitLevel(unit))
    if guid and type(lvl) == "number" and lvl > 0 and UnitCanAttack and UnitCanAttack("player", unit) then unitLevel[guid] = lvl end
  end

  -- Recipe scanner: what profession trainers and vendors offer here, and the
  -- color of each recipe at your skill. Saved account-wide in
  -- ShamanForeverGuideDB.scan for scripts/import-scan.js (the site's recipe
  -- sources come from web data that misses Forever's own vendors).
  --   trainers/vendors[npc id] = { n, z, x, y, f (faction), t (time), list }
  --   trainer list[service name] = { item, skill, prof, level, cost, kind }
  --   vendor list[item id] = { name, price, cost = { {n, what} }, stock }
  --   colors[profession][item id][kind] = { lowest skill, highest skill }
  --   spells[npc id] = a class trainer: list[spell (rank)] = { level, cost, kind },
  --     what learning costs in Forever (nobody lists it)
  local function npcHere()
    local guid = readable(UnitGUID and UnitGUID("npc"))
    local id = guid and tonumber((select(6, strsplit("-", guid))))
    if not id then return end
    local x, y
    local map = C_Map and C_Map.GetBestMapForUnit and readable(C_Map.GetBestMapForUnit("player"))
    local ok, pos = pcall(function() return map and C_Map.GetPlayerMapPosition(map, "player") end)
    if ok and pos then
      local px, py = pos:GetXY()
      px, py = readable(px), readable(py)
      if px and py then x, y = math.floor(px * 1000 + 0.5) / 10, math.floor(py * 1000 + 0.5) / 10 end
    end
    return id, { n = readable(UnitName("npc")), z = here(), x = x, y = y, f = myFaction(), t = time() }
  end
  local function itemIdOf(link) return tonumber(tostring(link or ""):match("item:(%d+)")) end
  local function scanStore(kind, id, info, list)
    db.scan = db.scan or {}
    db.scan[kind] = db.scan[kind] or {}
    local old = db.scan[kind][id]
    info.list = list
    db.scan[kind][id] = info
    local n = 0
    for _ in pairs(list) do n = n + 1 end
    log("scan", kind .. " " .. tostring(info.n) .. " " .. id .. ": " .. n)
    if n > 0 and not old and kind ~= "spells" then say(string.format(L().scanSaved, n, tostring(info.n))) end
  end

  -- Every service of a profession trainer, the ones you can't learn yet too
  -- (the filters are opened for the scan and put back).
  local TRAINER_KINDS = { available = true, unavailable = true, used = true, header = true }
  local function scanTrainer()
    if not GetNumTrainerServices then return end
    local classTrainer = not (IsTradeskillTrainer and IsTradeskillTrainer())
    local id, info = npcHere()
    if not id then return end
    -- Forever's client takes true/false; older ones 1/0. If neither works,
    -- what the filters show is scanned.
    local function setFilter(f, on)
      if not pcall(SetTrainerServiceTypeFilter, f, on) then pcall(SetTrainerServiceTypeFilter, f, on and 1 or 0) end
    end
    local filters = {}
    if GetTrainerServiceTypeFilter and SetTrainerServiceTypeFilter then
      for _, f in ipairs({ "available", "unavailable", "used" }) do
        local ok, on = pcall(GetTrainerServiceTypeFilter, f)
        filters[f] = ok and on and on ~= 0
        if not filters[f] then setFilter(f, true) end
      end
    end
    local list = {}
    for i = 1, (readable(GetNumTrainerServices()) or 0) do
      local name, sub, kind = GetTrainerServiceInfo(i)
      -- Forever's client has no rank column: name, kind, icon.
      if TRAINER_KINDS[sub] then sub, kind = nil, sub end
      if name and kind ~= "header" then
        local e = { kind = kind, sub = sub ~= "" and sub or nil }
        e.item = GetTrainerServiceItemLink and itemIdOf(GetTrainerServiceItemLink(i))
        if GetTrainerServiceSkillReq then e.prof, e.skill = GetTrainerServiceSkillReq(i) end
        e.level = GetTrainerServiceLevelReq and readable(GetTrainerServiceLevelReq(i))
        e.cost = GetTrainerServiceCost and readable(GetTrainerServiceCost(i))
        list[name .. (e.sub and " (" .. e.sub .. ")" or "")] = e
      end
    end
    for f, on in pairs(filters) do
      if not on then setFilter(f, false) end
    end
    if classTrainer then scanStore("spells", id, info, list) return end
    scanStore("trainers", id, info, list)
    -- What it teaches that you don't know, for the panel beside it.
    local mine, offer = myProfessions(), {}
    for name, e in pairs(list) do
      if e.item and e.kind ~= "used" then
        local p = mine[PROF_NAMES[e.prof or ""] or e.prof or ""]
        offer[#offer + 1] = { id = e.item, name = name, need = e.skill, have = p and p.skill, price = e.cost }
      end
    end
    showCraftPanel(offer)
  end

  -- A vendor's recipes (patterns, plans, formulas...), with their price in
  -- money and in anything else (Merchant's Favor, reputation tokens).
  -- A recipe item: class 9, or by its name while the item isn't cached.
  local RECIPE_WORDS = { "^Pattern:", "^Plans:", "^Formula:", "^Recipe:", "^Schematic:", "^Manual:", "^Patrón:", "^Diseño:", "^Fórmula:", "^Receta:", "^Esquema:" }
  -- What a piece's materials cost at your auction house: Auctionator's last
  -- scan (its public API), else the vendor price it knows. nil without
  -- Auctionator or without the recipe's reagents; missing: reagents without a price.
  local function auctionPrice(item)
    local api = Auctionator and Auctionator.API and Auctionator.API.v1
    if not api then return nil end
    local ok, p = pcall(api.GetAuctionPriceByItemID, "Shaman Forever Guide", item)
    if ok and p then return p end
    ok, p = pcall(api.GetVendorPriceByItemID, "Shaman Forever Guide", item)
    return ok and p or nil
  end
  local function matsCost(id)
    local m = D.mats and D.mats[id]
    if not (m and Auctionator and Auctionator.API) then return nil end
    local total, missing = 0, 0
    for i = 1, #m, 2 do
      local p = auctionPrice(m[i])
      if p then total = total + p * m[i + 1] else missing = missing + 1 end
    end
    return total, missing
  end

  -- An item's class (9: recipe) and name; Forever has them under C_Item only.
  local function itemClass(item)
    local f = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not (f and item) then return nil end
    local ok, _, _, _, _, _, classID = pcall(f, item)
    return ok and classID or nil
  end
  local function itemInfoName(item)
    local f = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    return f and item and (f(item)) or nil
  end
  local function isRecipe(item, name)
    local classID = itemClass(item)
    if classID == 9 then return true end
    for _, w in ipairs(RECIPE_WORDS) do if tostring(name or ""):match(w) then return true end end
    return false
  end
  local function scanVendor()
    if not (GetMerchantNumItems and GetMerchantItemLink) then log("scan", "vendor: no API") return end
    local id, info = npcHere()
    if not id then log("scan", "vendor: no npc") return end
    local list, goods, total, unknown = {}, {}, readable(GetMerchantNumItems()) or 0, 0
    for i = 1, total do
      local item = itemIdOf(GetMerchantItemLink(i))
      local name, price, stock
      if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
        local m = C_MerchantFrame.GetItemInfo(i) or {}
        name, price, stock = m.name, m.price, m.numAvailable
      elseif GetMerchantItemInfo then
        local _
        name, _, price, _, stock = GetMerchantItemInfo(i)
      end
      if not item then unknown = unknown + 1 end
      -- Recipes, and crafting materials (item class 7: their price, for the site).
      local recipe, good = isRecipe(item, name), itemClass(item) == 7
      if recipe or good then
        local e = { name = name, price = readable(price), stock = stock and stock >= 0 and stock or nil }
        for j = 1, (GetMerchantItemCostInfo and GetMerchantItemCostInfo(i) or 0) do
          local _, n, link, currency = GetMerchantItemCostItem(i, j)
          e.cost = e.cost or {}
          e.cost[#e.cost + 1] = { n, currency or itemIdOf(link) or tostring(link) }
        end
        if recipe then list[item or name] = e else goods[item] = e end
      end
    end
    local n, g = 0, 0
    for _ in pairs(list) do n = n + 1 end
    for _ in pairs(goods) do g = g + 1 end
    log("scan", "vendor " .. tostring(info.n) .. " " .. id .. ": " .. total .. " items, " .. (unknown > 0 and (unknown .. " not loaded, ") or "") .. n .. " recipes, " .. g .. " materials")
    if next(list) then scanStore("vendors", id, info, list) end
    if next(goods) then
      db.scan = db.scan or {}
      db.scan.goods = db.scan.goods or {}
      info.list = goods
      db.scan.goods[id] = info
    end
    return unknown
  end

  -- Recipes in your bags (looted, bought, from a quest): which and since when.
  -- And the ones you loot: from which creature (or object) and where.
  local bagsLogged
  local function scanBags()
    local num = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
    local itemAt = (C_Container and C_Container.GetContainerItemID) or GetContainerItemID
    if not (num and itemAt) then return end
    db.scan = db.scan or {}
    db.scan.bags = db.scan.bags or {}
    local seen, odd = 0, {}
    for bag = 0, 5 do
      for i = 1, (readable(num(bag)) or 0) do
        local item = readable(itemAt(bag, i))
        if item then seen = seen + 1 end
        -- The name from the slot's link: an item not cached yet has no GetItemInfo.
        local nm = itemInfoName(item)
        if item and not nm and C_Container and C_Container.GetContainerItemInfo then
          local info = C_Container.GetContainerItemInfo(bag, i)
          nm = info and tostring(info.hyperlink or ""):match("%[(.-)%]")
        end
        if nm and not isRecipe(item) and isRecipe(nil, nm) and #odd < 5 then
          odd[#odd + 1] = item .. " " .. nm .. " class " .. tostring(itemClass(item))
        end
        if item and not db.scan.bags[item] and isRecipe(item, nm) then
          local name = nm
          db.scan.bags[item] = { name = name, z = here(), l = UnitLevel("player"), t = time() }
          log("scan", "bag recipe " .. tostring(name) .. " " .. item)
        end
      end
    end
    if not bagsLogged and seen > 0 then
      bagsLogged = true
      log("scan", "bags " .. seen .. " items" .. (#odd > 0 and (", recipe names of another class: " .. table.concat(odd, "; ")) or ""))
    end
  end
  local function scanLoot()
    if not (GetNumLootItems and GetLootSlotLink) then return end
    -- LOOT_READY comes first (before auto loot empties the window), then LOOT_OPENED: once.
    if lootDone then return end
    lootDone = true
    -- Leathers, hides and scraps: a loot window with them is a skin.
    local SKIN_ITEMS = { [2934] = true, [2318] = true, [783] = true, [2319] = true, [4232] = true, [4234] = true, [4235] = true,
      [4304] = true, [8169] = true, [8171] = true, [249427] = true, [249428] = true, [249429] = true }
    local function scanSkin()
      local got, guid = {}, nil
      local skin = skinnedAt and GetTime() - skinnedAt < 5
      for slot = 1, (readable(GetNumLootItems()) or 0) do
        local item = itemIdOf(GetLootSlotLink(slot))
        if item and SKIN_ITEMS[item] then
          local ok, _, _, n = pcall(GetLootSlotInfo, slot)
          got[item] = (got[item] or 0) + (ok and readable(n) or 1)
          guid = guid or (GetLootSourceInfo and readable((GetLootSourceInfo(slot))))
        end
      end
      if not next(got) then return end
      -- The beast's level: the corpse you have targeted, when it's the source,
      -- or one you saw; 0 when not known (so the lost ones show).
      local lvl = guid and (UnitGUID and readable(UnitGUID("target")) == guid and readable(UnitLevel("target")) or unitLevel[guid])
      if not lvl or lvl < 1 then lvl = 0 end
      -- Skins in scan.skins; leather a beast dropped when killed, in scan.kills.
      -- Saved when the window closes, with what reached the bags.
      local before = {}
      for item in pairs(got) do before[item] = Api.count(item) end
      pendingSkin = { kind = skin and "skins" or "kills", lvl = lvl, got = got, before = before }
      if skin then skinnedAt = nil end
    end
    pcall(scanSkin)
    for slot = 1, (readable(GetNumLootItems()) or 0) do
      local link = GetLootSlotLink(slot)
      local item = itemIdOf(link)
      if item and isRecipe(item, tostring(link):match("%[(.-)%]")) then
        local guid = GetLootSourceInfo and readable((GetLootSourceInfo(slot)))
        local kind, npc = tostring(guid or ""):match("^(%a+)%-"), guid and tonumber((select(6, strsplit("-", guid))))
        local mob = guid and UnitGUID and readable(UnitGUID("target")) == guid and readable(UnitName("target")) or nil
        db.scan = db.scan or {}
        db.scan.drops = db.scan.drops or {}
        local d = db.scan.drops[item] or { name = tostring(link):match("%[(.-)%]"), from = {} }
        db.scan.drops[item] = d
        local key = (kind or "?") .. ":" .. tostring(npc or "?")
        local f = d.from[key] or { n = mob, z = here(), c = 0 }
        f.c = f.c + 1
        d.from[key] = f
        log("scan", "loot recipe " .. tostring(d.name) .. " " .. item .. " from " .. key .. " " .. tostring(mob))
        say(string.format(L().scanLoot, tostring(d.name), mob or here()))
      end
    end
  end

  -- Your recipes' colors at your skill: where each one turns yellow, green, grey.
  -- The window's profession and skill: GetTradeSkillLine where the client has
  -- it, otherwise the crafting profession whose recipes these are.
  local scanPending, colorsSaid
  local lastColors
  local function scanColors()
    local list = {}
    local all = Api.tradeList()
    for _, e in ipairs(all) do
      if e.learned then list[#list + 1] = { e.id, e.kind } end
    end
    local prof, rank = Api.tradeLine()
    prof = prof and (PROF_NAMES[prof] or prof)
    if not rank then
      local mine = myProfessions()
      for en, m in pairs(mine) do
        for _, c in ipairs(D.crafts and D.crafts[en] or {}) do
          if list[1] and c[1] == list[1][1] then prof, rank = en, m.skill end
        end
      end
    end
    -- Every recipe the window lists, learned or not (Forever lists them all):
    -- recipes the web data lacks show up here. The first time, the fields the
    -- game gives a recipe, for the log.
    if prof and #all > 0 then
      db.scan = db.scan or {}
      db.scan.recipes = db.scan.recipes or {}
      local r = {}
      for _, e in ipairs(all) do r[e.id] = { name = e.name, rid = e.rid, grey = e.grey, learned = e.learned or nil } end
      db.scan.recipes[prof] = r
      if not db.scan.fields then
        local f = {}
        for k, v in pairs(all[1].info or {}) do if type(v) ~= "table" then f[#f + 1] = k .. "=" .. tostring(v) end end
        table.sort(f)
        db.scan.fields = table.concat(f, " ")
        log("scan", "fields " .. db.scan.fields)
      end
    end
    -- How to learn the ones you don't know yet, as the game words it.
    if prof then
      for _, e in ipairs(all) do
        if not e.learned and e.source then
          db.scan = db.scan or {}
          db.scan.sources = db.scan.sources or {}
          db.scan.sources[prof] = db.scan.sources[prof] or {}
          db.scan.sources[prof][e.id] = { name = e.name, source = plain(e.source) }
        end
      end
    end
    local T = C_TradeSkillUI
    -- In the log once per skill and recipe count (it scans on every craft).
    local said = tostring(prof) .. " " .. tostring(rank) .. ": " .. #list .. " of " .. #all
    if said ~= lastColors then
      lastColors = said
      log("scan", "colors " .. said .. (T and (" ids " .. #(T.GetAllRecipeIDs and T.GetAllRecipeIDs() or {}) .. (T.GetRecipeSourceText and " src" or " nosrc")) or ""))
    end
    if not (prof and rank and #list > 0) then return end
    db.scan = db.scan or {}
    db.scan.colors = db.scan.colors or {}
    local c = db.scan.colors[prof] or {}
    db.scan.colors[prof] = c
    for _, e in ipairs(list) do
      local item, kind = e[1], e[2] or "?"
      c[item] = c[item] or {}
      local r = c[item][kind] or { rank, rank }
      r[1], r[2] = math.min(r[1], rank), math.max(r[2], rank)
      c[item][kind] = r
    end
    -- Once per skill: in the chat, so you know it was saved.
    colorsSaid = colorsSaid or {}
    if not colorsSaid[prof] then
      colorsSaid[prof] = true
      say(string.format(L().scanColors, #list, prof, rank))
    end
  end

  -- Gold you earn per level, for the site's "share of a level's quest gold":
  -- cdb.income[level] = { q = from quests, all = everything you gained }.
  -- And what you spend, by where the money went (the window open then):
  -- cdb.spend[level] = { class = spells, prof = profession trainer, vendor,
  -- ah = auction house, flight, mail, other }.
  local lastMoney
  local open = {}
  local function spentOn()
    if open.trainer then return (IsTradeskillTrainer and IsTradeskillTrainer()) and "prof" or "class" end
    for _, k in ipairs({ "vendor", "ah", "flight", "mail" }) do if open[k] then return k end end
    return "other"
  end
  local function noteSpend(coin)
    if not coin or coin <= 0 then return end
    cdb.spend = cdb.spend or {}
    local l = UnitLevel("player")
    local e = cdb.spend[l] or {}
    local k = spentOn()
    e[k] = (e[k] or 0) + coin
    cdb.spend[l] = e
    log("spend", k .. " " .. coin)
  end
  local function noteIncome(kind, coin)
    if not coin or coin <= 0 then return end
    cdb.income = cdb.income or {}
    local l = UnitLevel("player")
    local e = cdb.income[l] or { q = 0, all = 0 }
    e[kind] = (e[kind] or 0) + coin
    cdb.income[l] = e
  end
  -- Whether each craft raised the skill, by the skill you had and the
  -- recipe's color: db.scan.crafts[profession][item][skill] = { n, up, kind }.
  -- The game's "Your skill in X has increased to N." says it: the skill read
  -- from the window lags when you craft many in a row. A craft with no such
  -- message within a moment didn't raise it.
  local casting, lastSkill, skillMsg = nil, {}, nil
  local function saveCraft(c, rank, up)
    db.scan = db.scan or {}
    db.scan.crafts = db.scan.crafts or {}
    local p = db.scan.crafts[c.prof] or {}
    db.scan.crafts[c.prof] = p
    local e = p[c.item] or {}
    p[c.item] = e
    local r = e[rank] or { n = 0, up = 0, kind = c.kind }
    r.n = r.n + 1
    if up then r.up = r.up + 1 end
    e[rank] = r
  end
  local pendingCraft
  local function credit(n)
    local c = pendingCraft
    pendingCraft = nil
    c.saved = true
    lastSkill[c.prof] = n
    saveCraft(c, n - 1, true)
  end
  local function castStart(spell)
    casting = nil
    skinning = isSkinning(readable(spell))
    local T = C_TradeSkillUI
    spell = readable(spell)
    local info = T and T.GetRecipeInfo and spell and T.GetRecipeInfo(spell)
    if not info then return end
    local prof, rank = Api.tradeLine()
    if not (prof and rank) then return end
    local item
    if T.GetRecipeOutputItemData then
      local ok, o = pcall(T.GetRecipeOutputItemData, spell)
      item = ok and o and (o.itemID or tonumber(tostring(o.hyperlink or ""):match("item:(%d+)")))
    end
    casting = { prof = prof, rank = rank, item = item or -spell, kind = info.difficulty or DIFFICULTY[info.relativeDifficulty] or "?" }
  end
  local function castDone()
    if skinning then skinnedAt, skinning = GetTime(), false end
    local c = casting
    casting = nil
    if not c then return end
    -- An earlier craft still waiting: no message came for it.
    if pendingCraft and not pendingCraft.saved then
      local o = pendingCraft
      o.saved = true
      saveCraft(o, math.max(o.rank, lastSkill[o.prof] or 0), false)
    end
    c.t = GetTime()
    pendingCraft = c
    -- The message may come just before the cast's end.
    if skillMsg and GetTime() - skillMsg.t < 1 and skillMsg.text:find(c.prof, 1, true) then
      local n = skillMsg.n
      skillMsg = nil
      return credit(n)
    end
    C_Timer.After(2, function()
      if pendingCraft == c and not c.saved then
        pendingCraft = nil
        c.saved = true
        saveCraft(c, math.max(c.rank, lastSkill[c.prof] or 0), false)
      end
    end)
  end
  local function skillUp(text)
    text = tostring(readable(text) or "")
    local n = tonumber(text:match("(%d+)%D*$"))
    if not n then return end
    local c = pendingCraft
    if c and not c.saved and GetTime() - c.t < 2 and text:find(c.prof, 1, true) then return credit(n) end
    skillMsg = { text = text, n = n, t = GetTime() }
  end

  -- Experience per level: cdb.xp[level] = { q = from quests, all = everything }.
  local lastXp, lastMax, lastLvl
  local function noteXpGain()
    local xp, max, l = readable(UnitXP("player")), readable(UnitXPMax("player")), UnitLevel("player")
    if lastXp and xp and lastLvl then
      local d = l == lastLvl and xp - lastXp or (lastMax - lastXp) + xp
      if d > 0 then
        cdb.xp = cdb.xp or {}
        local e = cdb.xp[lastLvl] or { q = 0, all = 0 }
        e.all = e.all + d
        cdb.xp[lastLvl] = e
      end
    end
    lastXp, lastMax, lastLvl = xp, max, l
  end
  local function noteQuestXp(xp)
    xp = readable(xp)
    if type(xp) ~= "number" or xp <= 0 then return end
    cdb.xp = cdb.xp or {}
    local l = UnitLevel("player")
    local e = cdb.xp[l] or { q = 0, all = 0 }
    e.q = e.q + xp
    cdb.xp[l] = e
  end

  return {
    trainer = scanTrainer, vendor = scanVendor, bags = scanBags, loot = scanLoot, colors = scanColors,
    matsCost = matsCost, income = noteIncome, unit = noteUnit, castStart = castStart, castDone = castDone,
    skillUp = skillUp,
    lootClosed = function()
      lootDone = false
      local p = pendingSkin
      pendingSkin = nil
      if not p then return end
      -- A moment for the bags to update.
      C_Timer.After(0.5, function()
        local items, said = {}, {}
        for item, n in pairs(p.got) do
          local came = Api.count(item) - (p.before[item] or 0)
          items[item] = came > 0 and came or n
          said[#said + 1] = item .. " ventana " .. n .. " bolsa " .. came
        end
        db.scan = db.scan or {}
        db.scan[p.kind] = db.scan[p.kind] or {}
        local e = db.scan[p.kind][p.lvl] or { n = 0, items = {} }
        e.n = e.n + 1
        for item, n in pairs(items) do e.items[item] = (e.items[item] or 0) + n end
        db.scan[p.kind][p.lvl] = e
        log("scan", p.kind .. " nv " .. p.lvl .. ": " .. table.concat(said, ", "))
      end)
    end,
    xp = noteXpGain, questXp = noteQuestXp,
    -- "/sf medidas": what's been measured so far, to see it's working.
    summary = function()
      local scan = db.scan or {}
      local skins, lv = 0, {}
      for l, e in pairs(scan.skins or {}) do skins = skins + (e.n or 0); if l > 0 then lv[#lv + 1] = l end end
      table.sort(lv)
      local n, up = 0, 0
      for _, items in pairs(scan.crafts or {}) do for _, ranks in pairs(items) do for _, r in pairs(ranks) do n, up = n + r.n, up + r.up end end end
      local x = (cdb.xp or {})[UnitLevel("player")] or {}
      return string.format(L().measures, skins, #lv > 0 and (lv[1] .. "-" .. lv[#lv]) or "-", n, up, UnitLevel("player"), x.q or 0, x.all or 0)
    end,
    -- The profession list can fill after the window opens: one more look.
    colorsSoon = function()
      if scanPending then return end
      scanPending = true
      C_Timer.After(0.5, function() scanPending = false guarded("scan", scanColors) end)
    end,
    moneyStart = function() if GetMoney then lastMoney = readable(GetMoney()) end end,
    -- Money you gain (loot, sales, quests) and what you spend.
    money = function()
      local now = readable(GetMoney())
      if now and lastMoney and now > lastMoney then pcall(noteIncome, "all", now - lastMoney) end
      if now and lastMoney and now < lastMoney then pcall(noteSpend, lastMoney - now) end
      lastMoney = now
    end,
    -- A window where money goes opens or closes (trainer, vendor, ah, flight, mail).
    place = function(k, on) open[k] = on or nil end
  }
end)()

-- The trainer panel (further down).
local trainerPanel, paintTrainer, showTrainerPanel
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
local onEvent
ev:SetScript("OnEvent", function(self, event, ...) guarded(event, onEvent, self, event, ...) end)
onEvent = function(self, event, ...)
  if event == "ADDON_LOADED" then
    if ... ~= ADDON then return end
    ShamanForeverGuideDB = ShamanForeverGuideDB or {}
    ShamanForeverGuideCharDB = ShamanForeverGuideCharDB or {}
    db, cdb = ShamanForeverGuideDB, ShamanForeverGuideCharDB
    for k, v in pairs(DEFAULTS) do if cdb[k] == nil then cdb[k] = v end end
    if not cdb.nowFirst then cdb.lead, cdb.nowFirst = 0, true end
    cdb.seen, cdb.done, cdb.gone, cdb.log = cdb.seen or {}, cdb.done or {}, cdb.gone or {}, cdb.log or {}
    local _, race = UnitRace("player")
    log("load", Api.version() .. " " .. tostring(race) .. " " .. cdb.spec .. (cdb.quiet and " quiet" or "") .. " lead " .. tostring(cdb.lead))
    self:UnregisterEvent("ADDON_LOADED")
    pcall(makeOptions)
    self:RegisterEvent("PLAYER_ENTERING_WORLD")
    self:RegisterEvent("ZONE_CHANGED_NEW_AREA")
    self:RegisterEvent("PLAYER_LEVEL_UP")
    self:RegisterEvent("PLAYER_REGEN_ENABLED")
    self:RegisterEvent("PLAYER_REGEN_DISABLED")
    self:RegisterEvent("QUEST_TURNED_IN")
    pcall(self.RegisterEvent, self, "PLAYER_MONEY")
    self:RegisterEvent("QUEST_ACCEPTED")
    self:RegisterEvent("QUEST_REMOVED")
    self:RegisterEvent("QUEST_DETAIL")
    self:RegisterEvent("QUEST_COMPLETE")
    self:RegisterEvent("SKILL_LINES_CHANGED")
    self:RegisterEvent("BAG_UPDATE_DELAYED")
    -- Spending a talent point takes its row away (an event older clients have).
    pcall(self.RegisterEvent, self, "CHARACTER_POINTS_CHANGED")
    pcall(self.RegisterEvent, self, "TRAINER_SHOW")
    pcall(self.RegisterEvent, self, "TRAINER_UPDATE")
    pcall(self.RegisterEvent, self, "TRAINER_CLOSED")
    pcall(self.RegisterEvent, self, "TRADE_SKILL_SHOW")
    pcall(self.RegisterEvent, self, "TRADE_SKILL_UPDATE")
    pcall(self.RegisterEvent, self, "TRADE_SKILL_LIST_UPDATE")
    pcall(self.RegisterEvent, self, "TRADE_SKILL_CLOSE")
    pcall(self.RegisterEvent, self, "LEARNED_SPELL_IN_TAB")
    pcall(self.RegisterEvent, self, "MERCHANT_SHOW")
    -- Where the money you spend goes.
    for _, e in ipairs({ "MERCHANT_CLOSED", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "TAXIMAP_OPENED", "TAXIMAP_CLOSED", "MAIL_SHOW", "MAIL_CLOSED" }) do pcall(self.RegisterEvent, self, e) end
    pcall(self.RegisterEvent, self, "LOOT_OPENED")
    pcall(self.RegisterEvent, self, "LOOT_READY")
    pcall(self.RegisterEvent, self, "LOOT_CLOSED")
    -- What the scanner measures: beasts' levels, skill-ups per craft, experience.
    for _, e in ipairs({ "PLAYER_XP_UPDATE", "PLAYER_TARGET_CHANGED", "UPDATE_MOUSEOVER_UNIT", "NAME_PLATE_UNIT_ADDED", "CHAT_MSG_SKILL" }) do pcall(self.RegisterEvent, self, e) end
    if self.RegisterUnitEvent then
      pcall(self.RegisterUnitEvent, self, "UNIT_SPELLCAST_START", "player")
      pcall(self.RegisterUnitEvent, self, "UNIT_SPELLCAST_SUCCEEDED", "player")
    end
  elseif event == "CHARACTER_POINTS_CHANGED" or event == "LEARNED_SPELL_IN_TAB" then
    if frame and frame.live then refresh() end
  elseif event == "TRAINER_SHOW" then
    Scan.place("trainer", true)
    cdb.trainedAt = UnitLevel("player")
    -- The trainer's window lays out a moment after the event.
    C_Timer.After(0.1, function() guarded("trainer", showTrainerPanel) end)
    C_Timer.After(0.3, function() guarded("scan", Scan.trainer) end)
    if frame and frame.live then refresh() end
  elseif event == "TRAINER_UPDATE" then
    if trainerPanel and trainerPanel:IsShown() then pcall(paintTrainer) end
  elseif event == "TRAINER_CLOSED" then
    Scan.place("trainer", false)
    if trainerPanel then trainerPanel:Hide() end
    if craftPanel and craftPanel.offer then hideCraftPanel() end
    if frame and frame.live then refresh() end
  elseif event == "TRADE_SKILL_SHOW" then
    C_Timer.After(0.1, function() guarded("crafts", showCraftPanel) end)
    C_Timer.After(0.3, function() guarded("scan", Scan.colors) end)
  elseif event == "TRADE_SKILL_UPDATE" or event == "TRADE_SKILL_LIST_UPDATE" then
    if craftPanel and craftPanel.live and not craftPanel.offer then guarded("crafts", paintCrafts) end
    -- The list can fill after the window opens.
    Scan.colorsSoon()
  elseif event == "MERCHANT_CLOSED" or event == "AUCTION_HOUSE_SHOW" or event == "AUCTION_HOUSE_CLOSED" or event == "TAXIMAP_OPENED"
    or event == "TAXIMAP_CLOSED" or event == "MAIL_SHOW" or event == "MAIL_CLOSED" then
    local k = event:find("MERCHANT") and "vendor" or event:find("AUCTION") and "ah" or event:find("TAXI") and "flight" or "mail"
    Scan.place(k, event:find("SHOW") or event:find("OPENED"))
  elseif event == "MERCHANT_SHOW" then
    Scan.place("vendor", true)
    -- Items not loaded yet come a moment later: one more look.
    C_Timer.After(0.3, function()
      guarded("scan", function() if (Scan.vendor() or 0) > 0 then C_Timer.After(1.5, function() guarded("scan", Scan.vendor) end) end end)
    end)
  elseif event == "LOOT_READY" or event == "LOOT_OPENED" then
    guarded("scan", Scan.loot)
  elseif event == "LOOT_CLOSED" then
    Scan.lootClosed()
  elseif event == "TRADE_SKILL_CLOSE" then
    if craftPanel then hideCraftPanel() end
  elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
    -- The zone's name settles a moment after a loading screen.
    C_Timer.After(2, function() guarded("zone", onZone) end)
    C_Timer.After(3, function() guarded("scan", Scan.bags) end)
    Scan.moneyStart()
    pcall(Scan.xp)
    followPolestar()
    if event == "PLAYER_ENTERING_WORLD" and not mmButton then
      makeMinimapButton()
      -- Open again if you left it open (also after /reload).
      if cdb.shown then C_Timer.After(2.5, function() if not (frame and frame:IsShown()) and not InCombatLockdown() then SF.open(true) end end) end
      -- First time on this character: the setup.
      if not cdb.setupDone then C_Timer.After(4, function() if not cdb.setupDone and not InCombatLockdown() then SF.setup() end end) end
    end
  elseif event == "PLAYER_LEVEL_UP" then
    local lvl = ...
    -- UnitLevel catches up a moment later.
    C_Timer.After(1, function() guarded("level", onLevel, tonumber(lvl) or UnitLevel("player")) end)
  elseif event == "QUEST_DETAIL" or event == "QUEST_COMPLETE" then
    noteRewardXp()
  elseif event == "QUEST_TURNED_IN" then
    local id, xp, coin = ...
    pcall(noteXp, id, xp)
    pcall(Scan.questXp, xp)
    pcall(Scan.income, "q", readable(coin))
    log("quest", tostring(id))
    if frame and frame.live then refresh() else C_Timer.After(0.5, repaint) end
  elseif event == "PLAYER_MONEY" then
    Scan.money()
  elseif event == "CHAT_MSG_SKILL" then
    pcall(Scan.skillUp, (...))
  elseif event == "PLAYER_XP_UPDATE" then
    pcall(Scan.xp)
  elseif event == "PLAYER_TARGET_CHANGED" then
    pcall(Scan.unit, "target")
  elseif event == "UPDATE_MOUSEOVER_UNIT" then
    pcall(Scan.unit, "mouseover")
  elseif event == "NAME_PLATE_UNIT_ADDED" then
    pcall(Scan.unit, (...))
  elseif event == "UNIT_SPELLCAST_START" then
    local unit, _, spell = ...
    if unit == "player" then pcall(Scan.castStart, spell) end
  elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
    local unit = ...
    if unit == "player" then pcall(Scan.castDone) end
  elseif event == "BAG_UPDATE_DELAYED" then
    bagBest = nil
    guarded("scan", Scan.bags)
  elseif event == "SKILL_LINES_CHANGED" then
    C_Timer.After(1, function()
      if frame and frame.live then refresh() end
    end)
  elseif event == "QUEST_REMOVED" then
    if frame and frame.live then refresh() else C_Timer.After(0.5, repaint) end
  elseif event == "QUEST_ACCEPTED" then
    -- QUEST_ACCEPTED gives (index, id) on old clients, (id) on new ones.
    local a, b = ...
    log("accept", tostring(b or a))
    if frame and frame.live then refresh() else C_Timer.After(0.5, repaint) end
  elseif event == "PLAYER_REGEN_DISABLED" then
    if cdb.hideCombat and frame and frame:IsShown() then frame:Hide(); frame.hiddenByCombat = true end
  elseif event == "PLAYER_REGEN_ENABLED" and frame and frame.hiddenByCombat and not pending then
    frame.hiddenByCombat = nil
    frame:Show()
  elseif event == "PLAYER_REGEN_ENABLED" and pending then
    local p = pending
    pending = nil
    show(p[1], p[2])
    frame.live, frame.auto = false, true
  end
end

-- A piece the site doesn't know (a random "of the Monkey" green, something on
-- the auction house): its slot from where it's worn, nil if a Shaman can't use
-- it. Armor: cloth, leather, mail (from 40), shields; weapons: axes, maces,
-- staves, fists and daggers (one-handers in the off hand only with Dual Wield).
local EQUIP = {
  INVTYPE_HEAD = "Head", INVTYPE_NECK = "Neck", INVTYPE_SHOULDER = "Shoulder", INVTYPE_CLOAK = "Back", INVTYPE_CHEST = "Chest",
  INVTYPE_ROBE = "Chest", INVTYPE_WRIST = "Wrist", INVTYPE_HAND = "Hands", INVTYPE_WAIST = "Waist", INVTYPE_LEGS = "Legs",
  INVTYPE_FEET = "Feet", INVTYPE_FINGER = "Finger", INVTYPE_TRINKET = "Trinket", INVTYPE_WEAPON = "Weapon",
  INVTYPE_2HWEAPON = "Weapon", INVTYPE_WEAPONMAINHAND = "Weapon", INVTYPE_SHIELD = "Off Hand", INVTYPE_HOLDABLE = "Off Hand",
  INVTYPE_RELIC = "Relic",
}
local ARMOR_OK = { [0] = true, [1] = true, [2] = true, [3] = true, [6] = true, [9] = true, [11] = true }
local WEAPON_OK = { [0] = true, [1] = true, [4] = true, [5] = true, [10] = true, [13] = true, [15] = true }
local function unknownSlot(link)
  local f = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
  if not f then return nil end
  local _, _, _, loc, _, class, sub = f(link)
  local slot = EQUIP[readable(loc) or ""]
  if not slot then return nil end
  if class == 4 and not ARMOR_OK[sub] then return nil end
  if class == 2 and not WEAPON_OK[sub] then return nil end
  if slot == "Off Hand" and cdb.spec == "Enhancement" then return nil end
  return slot, class == 4 and sub == 3
end

-- The Elements (Dungeon Set 1): each piece is handed in for its Tier 0.5
-- piece, at the quest of its stage.
SF.T05_HANDIN = {
  [16671] = "An Earnest Proposition", [16673] = "Just Compensation", [16672] = "Just Compensation",
  [16670] = "Anthion's Parting Words", [16668] = "Anthion's Parting Words", [16669] = "Anthion's Parting Words",
  [16667] = "Saving the Best for Last", [16666] = "Saving the Best for Last",
}
-- Item tooltips: better or worse than what you wear, for your spec.
local function onTooltip(tt, id, link)
  if not cdb or not id then return end
  if not D.items[id] then
    -- Not in the site's data: read its real stats (its exact roll) instead.
    local slot, mail
    if link then slot, mail = unknownSlot(link) end
    if not slot or (polestarGear() and not cdb.tipAlways) then return end
    local v = estimate(link, slot)
    if v <= 0 then return end
    local cur = wornValue(slot)
    local text, r, g, b
    if cur <= 0 then text, r, g, b = string.format(L().tipEmpty, specName()), 0.4, 1, 0.4
    elseif v >= cur then text, r, g, b = pctText(v, cur, L().tipBetter):gsub("^%l", string.upper) .. " (" .. specName() .. ")", 0.4, 1, 0.4
    else text, r, g, b = string.format(L().tipWorse, math.floor((1 - v / cur) * 100 + 0.5), specName()), 0.6, 0.6, 0.6 end
    if mail and UnitLevel("player") < 40 then text, r, g, b = text .. " · " .. L().tipMail40, 0.6, 0.6, 0.6 end
    tt:AddLine("Shaman Forever Guide: " .. text, r, g, b)
    return
  end
  if polestarGear() and not cdb.tipAlways then
    if D.iq and D.iq[id] then tt:AddLine(L().markHint, 0.5, 0.75, 1) end
    return
  end
  local v = value(id)
  local quest = SF.T05_HANDIN[id]
  if quest then tt:AddLine("Shaman Forever Guide: " .. string.format(L().tipT05, quest), 1, 0.82, 0) end
  if v <= 0 then
    -- Not for your spec: say so (and whose it is), instead of nothing.
    local best, bv = nil, 0
    for i, s in ipairs(D.specs) do
      local x = D.items[id].v[i] or 0
      if i ~= specIndex() and x > bv then best, bv = s, x end
    end
    if best then tt:AddLine("Shaman Forever Guide: " .. string.format(L().tipNotYou, specName(), L().specs[best] or best), 0.6, 0.6, 0.6) end
    return
  end
  local cur = wornValue(D.items[id].s)
  local text, r, g, b
  if cur <= 0 then text, r, g, b = string.format(L().tipEmpty, specName()), 0.4, 1, 0.4
  elseif v >= cur then text, r, g, b = pctText(v, cur, L().tipBetter):gsub("^%l", string.upper) .. " (" .. specName() .. ")", 0.4, 1, 0.4
  else text, r, g, b = string.format(L().tipWorse, math.floor((1 - v / cur) * 100 + 0.5), specName()), 0.6, 0.6, 0.6 end
  tt:AddLine("Shaman Forever Guide: " .. text, r, g, b)
  if D.iq and D.iq[id] then tt:AddLine(L().markHint, 0.5, 0.75, 1) end
  for prof, p in pairs(myProfessions()) do
    for _, c in ipairs(D.crafts and D.crafts[prof] or {}) do
      if c[1] == id then
        tt:AddLine(string.format(L().youCraft, p.name, c[3]) .. (p.skill < c[3] and (" · " .. string.format(L().skillNeed, c[3] - p.skill)) or ""), 1, 0.6, 0.2)
        local last = lastsUntil(id)
        tt:AddLine(last and string.format(L().craftLast, last.l, Api.itemName(last.i) or "?") or L().craftLastLong, 1, 0.6, 0.2)
      end
    end
  end
end

-- Shift+click on an item: a mark on the map where to pick up the quest that
-- rewards it, at the step of its chain you're at (or where to turn it in, if
-- you already carry that step).
-- Which quest that rewards an item is yours: one whose chain you started,
-- else one outside another race's starting zone, else any (all not done);
-- (quest, true) when you already did one.
local stepOf
local function questOf(id)
  local f, me = myFaction():sub(1, 1), raceLetter()
  local started, near, any, did
  for _, e in ipairs(D.iq[id] or {}) do
    if (not e[2] or e[2] == f) and (not e[3] or e[3]:find(me, 1, true)) then
      if Api.questDone(e[1]) then did = did or e[1]
      else
        local _, state, n = stepOf(e[1])
        if state == "turnin" or n > 1 then started = started or e[1] end
        if not e[4] or e[4]:find(me, 1, true) then near = near or e[1] end
        any = any or e[1]
      end
    end
  end
  -- Got the item from one of them already: nothing else to suggest.
  if did then return did, true end
  return started or near or any
end
-- A chain, first step first; a step with alternatives (any of them opens the
-- next) counts as done or carried when any of them is.
local function chainOf(qid)
  local list, seen = {}, {}
  while qid and not seen[qid] do
    seen[qid] = true
    table.insert(list, 1, qid)
    qid = D.qpre[qid]
  end
  return list
end
local function anyOf(q, test)
  for _, a in ipairs(D.qalt and D.qalt[q] or { q }) do if test(a) then return a end end
end
-- The step of qid's chain you're at: (quest, "turnin" | "pickup" | "done", n, total).
function stepOf(qid)
  local chain = chainOf(qid)
  for i = #chain, 1, -1 do
    local q = chain[i]
    local on = anyOf(q, Api.onQuest)
    if on then return on, "turnin", i, #chain end
    if anyOf(q, Api.questDone) then
      if i == #chain then return q, "done", i, #chain end
      return chain[i + 1], "pickup", i + 1, #chain
    end
  end
  -- Not started: of the ways in, the one given in your zone, else the first.
  local first = chain[1]
  local z = here()
  local pick = anyOf(first, function(a) local g = D.givers[a] return g and g.z and areaName(g.z) == z end)
  return pick or first, "pickup", 1, #chain
end
carrying = function(q) return q and stepOf(q) and select(2, stepOf(q)) == "turnin" end
-- Marks on the map the step of a quest's chain you're at. `label`: what it's for.
function SF.markQuest(qid, label)
  local step, state, n, total = stepOf(qid)
  local name = Api.questName(step)
  if state == "done" then say(string.format(L().markDone, label or name)) return true end
  if total > 1 then say(string.format(L().markInfo, label or name, name, n, total)) end
  local g = state == "turnin" and D.enders[step] or D.givers[step]
  if g then waypoint(g, string.format(state == "turnin" and L().markTurnIn or L().pickup, name))
  else say(string.format(L().markNoWhere, name)) end
  return true
end
function SF.markItem(id, linkName)
  if not cdb or not D.iq or not D.iq[id] then return false end
  local qid, done = questOf(id)
  if not qid then return false end
  local item = linkName or Api.itemName(id)
  if done then say(string.format(L().markDone, item)) return true end
  return SF.markQuest(qid, item)
end
-- Shift+click anywhere items are (bags, chat links, loot lists, quest
-- rewards) goes through HandleModifiedItemClick; with the chat box open it's
-- linking the item, so it's left alone.
-- Each thing bought at a trainer, with its price: what learning costs.
if hooksecurefunc then
  pcall(hooksecurefunc, "BuyTrainerService", function(i)
    pcall(function()
      local name = GetTrainerServiceInfo(i)
      local cost = GetTrainerServiceCost and GetTrainerServiceCost(i)
      local prof = IsTradeskillTrainer and IsTradeskillTrainer()
      log("learn", (prof and "prof " or "class ") .. tostring(name) .. " " .. tostring(cost or "?"))
    end)
  end)
end

if hooksecurefunc and HandleModifiedItemClick then
  hooksecurefunc("HandleModifiedItemClick", function(link)
    if not cdb or not IsShiftKeyDown() or IsControlKeyDown() or IsAltKeyDown() then return end
    if ChatEdit_GetActiveWindow and ChatEdit_GetActiveWindow() then return end
    link = readable(link)
    local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
    if id then pcall(SF.markItem, id, link:match("|h%[(.-)%]|h")) end
  end)
end
-- The link carries the random suffix, so an unknown green reads its own roll.
local function safeTooltip(tt, id, link)
  id = readable(id)
  if id then pcall(onTooltip, tt, id, link) end
end
local function tipLink(tt)
  local ok, _, link = pcall(tt.GetItem, tt)
  return ok and readable(link) or nil
end
if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt, data)
    if tt == GameTooltip or tt == ItemRefTooltip then safeTooltip(tt, data and data.id, tipLink(tt)) end
  end)
else
  GameTooltip:HookScript("OnTooltipSetItem", function(tt)
    local link = tipLink(tt)
    safeTooltip(tt, link and tonumber(link:match("item:(%d+)")), link)
  end)
end

-- Quest givers: the gear their quests reward, for you.
local function onUnitTooltip(tt, guid)
  if not cdb or cdb.npcTips == false or type(guid) ~= "string" then return end
  local kind, _, _, _, _, id = strsplit("-", guid)
  if kind ~= "Creature" then return end
  local list = npcLines(tonumber(id))
  if #list == 0 then return end
  tt:AddLine(" ")
  tt:AddLine("Shaman Forever Guide", 0, 0.44, 0.87)
  for i, q in ipairs(list) do
    if i > 3 then break end
    tt:AddLine(q[1], 1, 0.82, 0)
    for _, line in ipairs(q[2]) do tt:AddLine("  " .. line, 1, 1, 1) end
  end
  tt:Show()
end
if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Unit then
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tt, data)
    if tt == GameTooltip then pcall(onUnitTooltip, tt, readable(data and data.guid)) end
  end)
elseif GameTooltip.HookScript then
  GameTooltip:HookScript("OnTooltipSetUnit", function(tt)
    local _, unit = tt:GetUnit()
    pcall(onUnitTooltip, tt, unit and readable(UnitGUID(unit)))
  end)
end

-- The log, in a box to copy from.
local function showLog()
  if not logFrame then
    logFrame = CreateFrame("Frame", "ShamanForeverGuideLog", UIParent)
    logFrame:SetSize(520, 320)
    logFrame:SetPoint("CENTER")
    logFrame:SetFrameStrata("DIALOG")
    local bg = logFrame:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.04, 0.05, 0.08, 0.95)
    local t = logFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    t:SetPoint("TOPLEFT", 10, -10)
    logFrame.title = t
    local close = CreateFrame("Button", nil, logFrame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 2, 2)
    local scroll = CreateFrame("ScrollFrame", nil, logFrame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 10, -32)
    scroll:SetPoint("BOTTOMRIGHT", -30, 10)
    local box = CreateFrame("EditBox", nil, scroll)
    box:SetMultiLine(true)
    box:SetFontObject(ChatFontNormal)
    box:SetWidth(470)
    box:SetAutoFocus(false)
    box:SetScript("OnEscapePressed", function() logFrame:Hide() end)
    scroll:SetScrollChild(box)
    logFrame.box = box
    tinsert(UISpecialFrames, "ShamanForeverGuideLog")
  end
  logFrame.title:SetText(L().logTitle)
  local _, race = UnitRace("player")
  local text = "SF1|" .. tostring(race) .. "|" .. cdb.spec .. "|" .. Api.version() .. "\n" .. table.concat(cdb.log, "\n")
  logFrame.box:SetText(text)
  logFrame:Show()
  logFrame.box:SetFocus()
  logFrame.box:HighlightText()
end

-- Options -------------------------------------------------------------------------
local panel
local function makeOptions()
  if panel then return end
  panel = CreateFrame("Frame", "ShamanForeverGuideOptions")
  panel.name = "Shaman Forever Guide"
  local y = -16
  local function text(str, font, x)
    local fs = panel:CreateFontString(nil, "ARTWORK", font or "GameFontHighlight")
    fs:SetPoint("TOPLEFT", x or 16, y)
    fs:SetJustifyH("LEFT")
    fs:SetText(str)
    return fs
  end
  local title = text("Shaman Forever Guide " .. Api.version(), "GameFontNormalLarge")
  y = y - 26
  local sub = text("", "GameFontHighlightSmall")
  sub:SetWidth(560)
  y = y - 34
  panel.widgets = {}
  -- Spec: three buttons.
  panel.specLabel = text("", "GameFontNormal")
  y = y - 22
  local x = 16
  panel.specButtons = {}
  for _, spec in ipairs(D.specs) do
    local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    b:SetSize(130, 22)
    b:SetPoint("TOPLEFT", x, y)
    b:SetScript("OnClick", function() cdb.spec = spec; panel.refresh(); if frame and frame:IsShown() then SF.open(true) end end)
    panel.specButtons[spec] = b
    x = x + 136
  end
  y = y - 36
  -- Checkboxes: { label key, get, set }.
  local function check(key, get, set)
    local c = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    c:SetSize(26, 26)
    c:SetPoint("TOPLEFT", 12, y)
    c.label = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    c.label:SetPoint("LEFT", c, "RIGHT", 4, 0)
    c:SetScript("OnClick", function(self) set(self:GetChecked() and true or false); panel.refresh() end)
    c.refresh = function() c:SetChecked(get() and true or false); c.label:SetText(L().opt[key]) end
    panel.widgets[#panel.widgets + 1] = c
    y = y - 30
  end
  check("popup", function() return not cdb.quiet end, function(v) cdb.quiet = not v end)
  check("talents", function() return cdb.talents end, function(v) cdb.talents = v end)
  check("npcTips", function() return cdb.npcTips ~= false end, function(v) cdb.npcTips = v end)
  check("minimap", function() return not cdb.mmHide end, function(v)
    cdb.mmHide = not v
    if mmButton then mmButton:SetShown(v) end
  end)
  check("tomtom", function() return cdb.tomtom end, function(v) cdb.tomtom = v end)
  check("showFar", function() return cdb.showFar end, function(v) cdb.showFar = v end)
  check("hideCombat", function() return cdb.hideCombat end, function(v) cdb.hideCombat = v end)
  check("polestar", function() return cdb.polestar ~= false end, function(v) cdb.polestar = v; routeCache = nil end)
  check("tipAlways", function() return cdb.tipAlways end, function(v) cdb.tipAlways = v end)
  -- Lead: how many levels ahead.
  y = y - 8
  panel.leadLabel = text("", "GameFontHighlight")
  local minus = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
  minus:SetSize(26, 22); minus:SetPoint("TOPLEFT", 330, y + 4); minus:SetText("-")
  minus:SetScript("OnClick", function() cdb.lead = math.max(0, cdb.lead - 1); panel.refresh() end)
  local plus = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
  plus:SetSize(26, 22); plus:SetPoint("LEFT", minus, "RIGHT", 4, 0); plus:SetText("+")
  plus:SetScript("OnClick", function() cdb.lead = math.min(5, cdb.lead + 1); panel.refresh() end)
  y = y - 34
  -- Language.
  panel.langLabel = text("", "GameFontHighlight")
  x = 330
  for _, lang in ipairs({ "es", "en" }) do
    local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    b:SetSize(70, 22); b:SetPoint("TOPLEFT", x, y + 4); b:SetText(lang == "es" and "Español" or "English")
    b:SetScript("OnClick", function() db.lang = lang; zoneNames = nil; panel.refresh(); if frame and frame:IsShown() then SF.open(true) end end)
    x = x + 76
  end
  y = y - 44
  -- Actions.
  local function action(labelKey, fn, ax)
    local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    b:SetSize(170, 24); b:SetPoint("TOPLEFT", ax, y)
    b:SetScript("OnClick", fn)
    b.refresh = function() b:SetText(L().opt[labelKey]) end
    panel.widgets[#panel.widgets + 1] = b
  end
  action("open", function() SF.open(true) end, 16)
  action("log", function() showLog() end, 192)
  y = y - 30
  action("size", function() cdb.size = nil; if frame then frame:SetWidth(W); if frame:IsShown() then render() end end end, 16)
  y = y + 30
  action("reset", function() wipe(cdb.seen); wipe(cdb.done); wipe(cdb.gone); say(L().reset); if frame and frame:IsShown() then render() end end, 368)
  panel.refresh = function()
    title:SetText("Shaman Forever Guide " .. Api.version())
    sub:SetText(L().opt.intro)
    panel.specLabel:SetText(L().opt.spec)
    for spec, b in pairs(panel.specButtons) do
      b:SetText((spec == cdb.spec and "> " or "") .. (L().specs[spec] or spec) .. (spec == cdb.spec and " <" or ""))
    end
    for _, w in ipairs(panel.widgets) do w.refresh() end
    panel.leadLabel:SetText(string.format(L().opt.lead, cdb.lead))
    panel.langLabel:SetText(L().opt.lang)
  end
  panel:SetScript("OnShow", panel.refresh)
  if Settings and Settings.RegisterCanvasLayoutCategory then
    local cat = Settings.RegisterCanvasLayoutCategory(panel, panel.name)
    Settings.RegisterAddOnCategory(cat)
    panel.category = cat
  elseif InterfaceOptions_AddCategory then
    InterfaceOptions_AddCategory(panel)
  end
end
function SF.options()
  makeOptions()
  if InCombatLockdown() then return end
  if Settings and Settings.OpenToCategory and panel.category then
    Settings.OpenToCategory(panel.category:GetID())
  elseif InterfaceOptionsFrame_OpenToCategory then
    InterfaceOptionsFrame_OpenToCategory(panel)
    InterfaceOptionsFrame_OpenToCategory(panel)
  end
end

-- At the trainer ----------------------------------------------------------------
-- Beside the class trainer's window: what to buy and what this spec can
-- skip (with why), and a button that buys what's recommended. The game names
-- spells in your language: each one's id gives the same name.
local localName
local function englishName(name)
  if not localName then
    localName = {}
    for en, s in pairs(D.train and D.train.spells or {}) do
      for _, id in ipairs(s.id) do
        local n = Api.spellName(id)
        if n then localName[n] = en break end
      end
    end
  end
  return localName[name] or name
end
-- The trainer's spells you can learn now: { i, name (English), rank, cost, skip rule }.
local SERVICE_KINDS = { available = true, unavailable = true, used = true, header = true }
-- Forever's client has no rank column (name, kind, icon): the rank is the
-- one learned at the level the trainer asks for.
local function serviceRank(en, i, sub)
  local r = tonumber(tostring(sub or ""):match("%d+"))
  if r then return r end
  local s = D.train and D.train.spells and D.train.spells[en]
  local need = GetTrainerServiceLevelReq and readable(GetTrainerServiceLevelReq(i))
  if s and need then
    for rank = #s.l, 1, -1 do if s.l[rank] > 0 and s.l[rank] <= need then return rank end end
  end
  return 1
end
local function trainerOffer()
  local list = {}
  local n = readable(GetNumTrainerServices and GetNumTrainerServices()) or 0
  for i = 1, n do
    local name, sub, kind = GetTrainerServiceInfo(i)
    if SERVICE_KINDS[sub] then sub, kind = nil, sub end
    if kind == "available" and name then
      local en = englishName(name)
      local rank = serviceRank(en, i, sub)
      local cost = GetTrainerServiceCost and readable(GetTrainerServiceCost(i)) or 0
      list[#list + 1] = { i = i, name = en, shown = name, rank = rank, cost = cost, rule = skipRule(en, rank) }
    end
  end
  return list
end

-- From the last to the first: buying one doesn't move the ones above it.
local function buyRecommended()
  local list, n = trainerOffer(), 0
  for k = #list, 1, -1 do
    local e = list[k]
    if not e.rule and pcall(BuyTrainerService, e.i) then n = n + 1 end
  end
  log("buy", tostring(n))
  say(string.format(L().trainBought, n))
end
local function money(c)
  if GetCoinTextureString then return GetCoinTextureString(c) end
  local g, sv, cu = math.floor(c / 10000), math.floor(c % 10000 / 100), c % 100
  return ((g > 0 and g .. "g " or "") .. (sv > 0 and sv .. "s " or "") .. (cu > 0 and cu .. "c" or "")):gsub(" $", "")
end
function paintTrainer()
  local f = trainerPanel
  local buy, skip, cost, saved = {}, {}, 0, 0
  for _, e in ipairs(trainerOffer()) do
    local label = e.shown .. (e.rank > 1 and (" " .. string.format(L().rankShort, e.rank)) or "")
    if e.rule then
      skip[#skip + 1] = "|cff999999" .. label .. "|r — " .. (lang() == "es" and e.rule.es or e.rule.en)
      saved = saved + (e.cost or 0)
    else
      buy[#buy + 1] = label
      cost = cost + (e.cost or 0)
    end
  end
  local lines = {}
  if #buy > 0 then lines[#lines + 1] = "|cffffd100" .. string.format(L().trainPanelBuy, #buy) .. "|r " .. table.concat(buy, ", ") end
  if #skip > 0 then
    lines[#lines + 1] = "|cffffd100" .. string.format(L().trainPanelSkip, #skip) .. "|r"
    for _, s in ipairs(skip) do lines[#lines + 1] = "· " .. s end
    if saved > 0 then lines[#lines + 1] = string.format(L().trainSaved, money(saved)) end
  end
  if #buy == 0 and #skip == 0 then lines[#lines + 1] = L().trainPanelNone end
  f.text:SetText(table.concat(lines, "\n"))
  f.buy:SetText(cost > 0 and string.format(L().trainBtnCost, money(cost)) or L().trainBtn)
  f.buy:SetEnabled(#buy > 0)
  f:SetHeight(math.max(110, (f.text:GetStringHeight() or 60) + 86))
end
function showTrainerPanel()
  if not (UnitClass and select(2, UnitClass("player")) == "SHAMAN") then return end
  if IsTradeskillTrainer and IsTradeskillTrainer() then return end
  if not trainerPanel then
    local f = CreateFrame("Frame", "ShamanForeverGuideTrainer", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    trainerPanel = f
    f:SetWidth(300)
    f:SetFrameStrata("HIGH")
    if f.SetBackdrop then
      f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 14, insets = { left = 4, right = 4, top = 4, bottom = 4 } })
    end
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.title:SetPoint("TOPLEFT", 12, -10)
    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.text:SetPoint("TOPLEFT", 12, -30)
    f.text:SetPoint("RIGHT", -12, 0)
    f.text:SetJustifyH("LEFT")
    f.note = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.note:SetPoint("BOTTOMLEFT", 12, 40)
    f.note:SetPoint("RIGHT", -12, 0)
    f.note:SetJustifyH("LEFT")
    f.buy = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.buy:SetSize(276, 24)
    f.buy:SetPoint("BOTTOM", 0, 10)
    f.buy:SetScript("OnClick", buyRecommended)
  end
  local f = trainerPanel
  f:ClearAllPoints()
  if ClassTrainerFrame and ClassTrainerFrame:IsShown() then f:SetPoint("TOPLEFT", ClassTrainerFrame, "TOPRIGHT", -30, -12)
  else f:SetPoint("LEFT", UIParent, "CENTER", 120, 0) end
  f.title:SetText(string.format(L().trainPanelTitle, specName()))
  f.note:SetText(L().trainSource)
  paintTrainer()
  f:Show()
  local buy, skip = {}, {}
  for _, e in ipairs(trainerOffer()) do
    local label = e.name .. " " .. e.rank
    if e.rule then skip[#skip + 1] = label else buy[#buy + 1] = label end
  end
  log("trainer", "buy: " .. table.concat(buy, ", ") .. " · skip: " .. table.concat(skip, ", "))
end

-- Beside the profession window: of the pieces you can make, which are worth
-- making now for your spec (and until when they last), which in a few
-- levels, and which aren't worth the materials.
local function recipes()
  local out = {}
  for _, e in ipairs(Api.tradeList()) do
    if e.learned then out[#out + 1] = e end
  end
  return out
end
-- A recipe that can still raise your skill (orange, yellow, green).
local SKILL_UP = { optimal = true, medium = true, easy = true }
-- One piece per slot in each group: the best you can make now, one in a few
-- levels only if it beats that, and the most valuable of those not worth it.
local SHORT_MAX = 6
-- list: { id, kind, name } from the profession window, or a trainer's offer
-- { id, name, need (skill it asks), have (your skill), price }.
local function craftReview(list)
  local yes, soon, short, no = {}, {}, {}, 0
  for _, r in ipairs(list or recipes()) do
    local verdict, last = craftVerdict(r.id)
    local it, v = D.items[r.id], value(r.id)
    local e = it and { id = r.id, slot = it.s, v = v, last = last, up = SKILL_UP[r.kind], name = Api.itemName(r.id) or r.name or "?",
      need = r.need, have = r.have, price = r.price }
    local group = verdict == "yes" and yes or verdict == "soon" and soon or verdict == "short" and short
    if group then
      local cur = group[e.slot]
      if cur then no = no + 1 end
      if not cur or e.v > cur.v then group[e.slot] = e end
    elseif verdict == "no" or verdict == "have" then
      no = no + 1
    end
  end
  for slot, e in pairs(soon) do if yes[slot] and yes[slot].v >= e.v then soon[slot] = nil; no = no + 1 end end
  for slot, e in pairs(short) do if yes[slot] or soon[slot] then short[slot] = nil; no = no + 1 end end
  local function list(group, line, order)
    local out = {}
    for _, e in pairs(group) do
      out[#out + 1] = { v = order(e), name = e.name,
        text = "|cffffffff" .. e.name .. "|r  |cffaaaaaa" .. slotName(e.slot) .. "|r\n     " .. line(e) }
    end
    table.sort(out, function(a, b) return a.v < b.v end)
    return out
  end
  -- How much better: "+25%", "x3" (twice or more), or new for an empty slot.
  local function better(e)
    local g = gain(e.id)
    if not g then return nil end
    if g.cur <= 0 then return "|cff40ff40" .. L().craftEmpty .. "|r" end
    local r = g.v / g.cur
    return "|cff40ff40" .. (r >= 2 and ("x" .. math.floor(r)) or ("+" .. math.floor((r - 1) * 100 + 0.5) .. "%")) .. "|r"
  end
  local function untilText(e) return e.last and string.format(L().craftUntilShort, e.last.l) or L().craftUntilLong end
  -- At a trainer: the skill it asks when you don't have it yet, and its price.
  local function offerText(e, parts)
    local t = {}
    for i = 1, 3 do if parts[i] then t[#t + 1] = parts[i] end end
    if e.need and e.have and e.need > e.have then t[#t + 1] = "|cffff9933" .. string.format(L().offerSkill, e.need, e.have) .. "|r" end
    if e.price and e.price > 0 then t[#t + 1] = money(e.price) end
    -- The materials at your auction house (Auctionator's last scan).
    local cost, missing = Scan.matsCost(e.id)
    if cost and cost > 0 then t[#t + 1] = "|cffbbbbbb" .. string.format(L().matsCost, money(cost)) .. (missing > 0 and "+" or "") .. "|r" end
    return table.concat(t, " · ")
  end
  local Y = list(yes, function(e) return offerText(e, { better(e), untilText(e), e.up and L().craftSkillUp or nil }) end,
    function(e) return -e.v end)
  local S = list(soon, function(e) return offerText(e, { string.format(L().craftFrom, D.items[e.id].r), untilText(e) }) end, function(e) return D.items[e.id].r end)
  local N = list(short, function(e) return offerText(e, { string.format(L().craftShortWhy, e.last.l, Api.itemName(e.last.i) or "?") }) end, function(e) return e.last.l end)
  while #N > SHORT_MAX do table.remove(N); no = no + 1 end
  return Y, S, N, no
end
function paintCrafts()
  local f = craftPanel
  local yes, soon, short, no = craftReview(f.offer or nil)
  local lines = {}
  local function group(head, list)
    if #list == 0 then return end
    lines[#lines + 1] = "|cffffd100" .. string.format(head, #list) .. "|r"
    for _, e in ipairs(list) do lines[#lines + 1] = e.text end
    lines[#lines + 1] = " "
  end
  group(L().craftYes, yes)
  group(L().craftSoon, soon)
  group(L().craftShort, short)
  if no > 0 then lines[#lines + 1] = "|cff999999" .. string.format(L().craftNo, no) .. "|r" end
  if #yes + #soon + #short == 0 then lines[#lines + 1] = f.offer and L().offerNone or L().craftNone end
  f.text:SetText(table.concat(lines, "\n"))
  -- The note goes under the list, never over it.
  f.label = string.format(f.offer and L().offerToggle or L().craftToggle, #yes + #soon)
  if rawget(f, "toggle") then f.toggle:SetText(f.label) end
  f:SetHeight(math.max(90, (f.text:GetStringHeight() or 60) + (f.note:GetStringHeight() or 24) + 52))
  return yes, soon, short, no
end
function hideCraftPanel()
  craftPanel.live = false
  craftPanel:Hide()
  if rawget(craftPanel, "toggle") then craftPanel.toggle:Hide() end
end
-- offer: a trainer's recipes you don't know (nil: the profession window's).
function showCraftPanel(offer)
  if not (UnitClass and select(2, UnitClass("player")) == "SHAMAN") then return end
  -- Only professions that make gear: the rest have nothing to say here.
  local any = false
  for _, r in ipairs(offer or recipes()) do if D.items[r.id] then any = true break end end
  if not any then if craftPanel then hideCraftPanel() end return end
  if not craftPanel then
    local f = CreateFrame("Frame", "ShamanForeverGuideCrafts", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    craftPanel = f
    f:SetWidth(340)
    f:SetFrameStrata("HIGH")
    if f.SetBackdrop then
      f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = true, tileSize = 16, edgeSize = 14, insets = { left = 4, right = 4, top = 4, bottom = 4 } })
      if f.SetBackdropColor then f:SetBackdropColor(0, 0, 0, 0.92) end
    end
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.title:SetPoint("TOPLEFT", 12, -10)
    f.title:SetPoint("RIGHT", -12, 0)
    f.title:SetJustifyH("LEFT")
    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.text:SetPoint("TOPLEFT", 12, -32)
    f.text:SetPoint("RIGHT", -12, 0)
    f.text:SetJustifyH("LEFT")
    f.text:SetSpacing(2)
    f.note = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.note:SetPoint("TOPLEFT", f.text, "BOTTOMLEFT", 0, -6)
    f.note:SetPoint("RIGHT", -12, 0)
    f.note:SetJustifyH("LEFT")
  end
  local f = craftPanel
  f.offer = offer or false
  if not rawget(f, "toggle") then
    local b = CreateFrame("Button", "ShamanForeverGuideCraftsToggle", UIParent, "UIPanelButtonTemplate")
    b:SetSize(230, 22)
    b:SetFrameStrata("HIGH")
    b:SetScript("OnClick", function()
      cdb.craftOpen = not cdb.craftOpen
      f:SetShown(cdb.craftOpen)
      b:SetText(f.label)
    end)
    f.toggle = b
  end
  local host = offer and ClassTrainerFrame or ProfessionsFrame or TradeSkillFrame
  if not (host and host:IsShown()) then host = nil end
  f:ClearAllPoints()
  f.toggle:ClearAllPoints()
  if host then
    f.toggle:SetPoint("BOTTOMRIGHT", host, "TOPRIGHT", 0, 2)
    -- Clear of the tabs on the window's right edge.
    f:SetPoint("TOPLEFT", host, "TOPRIGHT", 36, 0)
  else
    f.toggle:SetPoint("BOTTOM", UIParent, "CENTER", 120, 160)
    f:SetPoint("TOPLEFT", f.toggle, "BOTTOMLEFT", 0, -4)
  end
  f.title:SetText(string.format(offer and L().offerTitle or L().craftTitle, specName()))
  f.note:SetText(offer and L().offerNote or L().craftNote)
  f.live = true
  local yes, soon, short, no = paintCrafts()
  f:SetShown(cdb.craftOpen and true or false)
  f.toggle:Show()
  local names = function(list) local t = {} for _, e in ipairs(list) do t[#t + 1] = e.name or "?" end return table.concat(t, ", ") end
  log(offer and "offer" or "crafts", "yes: " .. names(yes) .. " · soon: " .. names(soon) .. " · short: " .. names(short) .. " · no " .. no)
end

-- Slash commands -----------------------------------------------------------------
-- First-run setup (once per character; /sf setup brings it back): your
-- spec, whether the window may open by itself, and your route in Polestar.
local PACK_OF_RACE = { U = "sf-tauren", O = "sf-orc", T = "sf-orc", S = "sf-sky", D = "sf-dwarf" }
local function myRouteStart()
  local P = polestar()
  if not (P and P.Guides and P.Guides.List and P.Engine and P.Engine.SetGuide) then return nil end
  local kind = (cdb.spec == "Elemental" or cdb.spec == "Restoration") and "cast" or "enh"
  local prefix = (PACK_OF_RACE[raceLetter()] or "sf-orc") .. "-" .. kind .. "/"
  local ok, list = pcall(P.Guides.List)
  if not ok or type(list) ~= "table" then return nil end
  -- The main route's guide for your level (variants have a tag before the
  -- number): the first one that doesn't end below you.
  local lvl, best, bestN = UnitLevel("player"), nil, nil
  for _, h in ipairs(list) do
    local id = type(h) == "table" and h.id
    local n = type(id) == "string" and id:sub(1, #prefix) == prefix and tonumber(id:sub(#prefix + 1):match("^(%d%d)%-"))
    if n and (tonumber(h.maxLevel) or 99) >= lvl and (not bestN or n < bestN) then best, bestN = id, n end
  end
  return best
end
local setupFrame
function SF.setup()
  if InCombatLockdown() then return end
  if not setupFrame then
    local f = CreateFrame("Frame", "ShamanForeverGuideSetup", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    setupFrame = f
    f:SetSize(380, 230)
    f:SetPoint("CENTER", 0, 80)
    f:SetFrameStrata("DIALOG")
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    if f.SetBackdrop then
      f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background", edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
        tile = true, tileSize = 32, edgeSize = 32, insets = { left = 11, right = 12, top = 12, bottom = 11 } })
    end
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(32, 32)
    f.icon:SetPoint("TOPLEFT", 20, -18)
    f.icon:SetTexture("Interface\\Icons\\Spell_Nature_LightningShield")
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    f.title:SetPoint("LEFT", f.icon, "RIGHT", 10, 0)
    f.title:SetText("Shaman Forever Guide")
    f.step = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.step:SetPoint("TOPRIGHT", -22, -24)
    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    f.text:SetPoint("TOPLEFT", 22, -64)
    f.text:SetPoint("RIGHT", -22, 0)
    f.text:SetJustifyH("LEFT")
    f.buttons = {}
    for i = 1, 3 do
      local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
      b:SetSize(108, 26)
      b:SetPoint("BOTTOMLEFT", 22 + (i - 1) * 114, 20)
      f.buttons[i] = b
    end
    f.close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    f.close:SetPoint("TOPRIGHT", -4, -4)
    f.close:SetScript("OnClick", function() cdb.setupDone = true; f:Hide() end)
  end
  local f = setupFrame
  local function page(n, text, buttons)
    f.step:SetText(string.format(L().setupStep, n, 3))
    f.text:SetText(text)
    for i, b in ipairs(f.buttons) do
      local spec = buttons[i]
      b:SetShown(spec ~= nil)
      if spec then b:SetText(spec[1]); b:SetScript("OnClick", spec[2]) end
    end
  end
  local pages = {}
  pages[1] = function()
    local function pick(spec) return function() cdb.spec = spec; routeCache = nil; pages[2]() end end
    page(1, L().setupSpec, { { L().specs.Enhancement, pick("Enhancement") }, { L().specs.Elemental, pick("Elemental") },
      { L().specs.Restoration, pick("Restoration") } })
  end
  pages[2] = function()
    local function pick(quiet) return function() cdb.quiet = quiet; pages[3]() end end
    page(2, L().setupPopups, { { L().yes, pick(false) }, { L().no, pick(true) } })
  end
  pages[3] = function()
    local start = myRouteStart()
    local done = function() cdb.setupDone = true; f:Hide(); SF.open(true) end
    if start then
      page(3, string.format(L().setupRoute, L().specs[cdb.spec] or cdb.spec), {
        { L().setupOpen, function() pcall(polestar().Engine.SetGuide, start); routeCache = nil; done() end },
        { L().setupLater, done } })
    else
      page(3, polestar() and L().setupNoPack or L().setupNoPolestar, { { L().setupFinish, done } })
    end
  end
  pages[1]()
  f:Show()
end

local SPEC_WORDS = { mejora = "Enhancement", enh = "Enhancement", enhancement = "Enhancement", ele = "Elemental", elemental = "Elemental",
  resto = "Restoration", restauracion = "Restoration", ["restauración"] = "Restoration", restoration = "Restoration" }
local function onOff(b) return b and L().on or L().off end

SLASH_SHAMANFOREVER1 = "/sf"
SLASH_SHAMANFOREVER2 = "/shamanforever"
SlashCmdList.SHAMANFOREVER = function(msg)
  local cmd, arg = (msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
  if cmd == "" then SF.open()
  elseif cmd == "spec" and SPEC_WORDS[arg] then
    cdb.spec = SPEC_WORDS[arg]
    say(string.format(L().specSet, specName()))
  elseif (cmd == "anticipo" or cmd == "lead") and tonumber(arg) then
    cdb.lead = math.max(0, math.min(5, math.floor(tonumber(arg))))
    say(string.format(L().leadSet, cdb.lead))
  elseif cmd == "silencio" or cmd == "quiet" then
    cdb.quiet = not cdb.quiet
    say(L().help[4]:format(onOff(cdb.quiet)))
  elseif cmd == "equipo" or cmd == "gear" then
    SF.open(true)
    if frame then frame.tab = "gear"; render() end
  elseif cmd == "prerraid" or cmd == "preraid" or cmd == "pre" then
    SF.open(true)
    if frame then frame.tab = "pre"; render() end
  elseif cmd == "talentos" or cmd == "talents" then
    cdb.talents = not cdb.talents
    say(L().help[5]:format(onOff(cdb.talents)))
    local t = talentLine(UnitLevel("player"))
    if cdb.talents and t then say(t) end
  elseif cmd == "reiniciar" or cmd == "reset" then
    wipe(cdb.seen); wipe(cdb.done); wipe(cdb.gone)
    say(L().reset)
  elseif cmd == "registro" or cmd == "log" then showLog()
  elseif cmd == "medidas" or cmd == "measures" then say(Scan.summary())
  elseif cmd == "setup" or cmd == "inicio" then SF.setup()
  elseif cmd == "config" or cmd == "opciones" or cmd == "options" then SF.options()
  elseif cmd == "flecha" or cmd == "arrow" then
    cdb.tomtom = not cdb.tomtom
    say(string.format(L().arrowMode, onOff(cdb.tomtom)))
  elseif cmd == "minimapa" or cmd == "minimap" then
    cdb.mmHide = not cdb.mmHide
    makeMinimapButton()
    if mmButton then mmButton:SetShown(not cdb.mmHide) end
  elseif cmd == "saltear" or cmd == "skip" then
    local info = routeInfo()
    local nd = info and (info.now or (info.dungeons[1] and info.dungeons[1].name))
    if nd then SF.skipDungeon(nd) else say(L().noRoute) end
  elseif cmd == "dondeestoy" or cmd == "whereami" then
    local name, kind, _, _, _, _, _, id = GetInstanceInfo()
    local map = C_Map and C_Map.GetBestMapForUnit and readable(C_Map.GetBestMapForUnit("player"))
    say(string.format("zona=%s subzona=%s mapa=%s instancia=%s (%s, %s) -> %s", here(), readable(GetSubZoneText()) or "", tostring(map),
      tostring(name), tostring(kind), tostring(id), tostring(currentDungeon())))
  elseif (cmd == "idioma" or cmd == "lang") and SF.L[arg] then
    db.lang = arg
    zoneNames = nil
  else
    for i, line in ipairs(L().help) do
      if i == 3 then line = line:format(cdb.lead)
      elseif i == 4 then line = line:format(onOff(cdb.quiet))
      elseif i == 5 then line = line:format(onOff(cdb.talents)) end
      say(line)
    end
  end
end

-- For the headless test (scripts/test-addon.lua).
SF.test = { pathTips = pathTips, pickupTips = pickupTips, dungeonTips = dungeonTips, zoneTips = zoneTips, upcoming = upcoming,
  gain = gain, onZone = onZone, onLevel = onLevel, talentLine = talentLine, giverText = giverText, waypoint = waypoint,
  archive = function(tip, kind) archive(tip, kind) end, inProgress = function() return inProgress() end, archived = function() return archived() end,
  npcLines = function(id) return npcLines(id) end, craftTips = function() return craftTips() end,
  currentView = function() return currentView() end, trainerOffer = trainerOffer, buyRecommended = buyRecommended,
  classQuestTips = classQuestTips, trainList = trainList, craftVerdict = craftVerdict, lastsUntil = lastsUntil,
  craftReview = function(list) return craftReview(list) end }
