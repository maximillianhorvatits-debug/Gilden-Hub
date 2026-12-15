-- GildenHub – Scan/Professions.lua
-- Scannt die eigenen Berufe (beim Login) und Rezepte (bei offenem Berufsfenster)
-- und schreibt sie über GH.store ins Model. APIs geprüft auf warcraft.wiki.gg:
--   GetProfessions()          -> prof1, prof2, archaeology, fishing, cooking (Spell-Tab-Indizes oder nil)
--   GetProfessionInfo(i)      -> name, icon, skillLevel, maxSkillLevel, numAbilities, spelloffset,
--                                skillLine, skillModifier, specializationIndex, specializationOffset, skillLineName
--   C_TradeSkillUI.IsTradeSkillReady()      true, wenn das Berufsfenster offen und geladen ist
--   C_TradeSkillUI.GetBaseProfessionInfo()  { professionID, professionName, skillLevel, maxSkillLevel, ... }
--   C_TradeSkillUI.GetAllRecipeIDs()        gelernte UND ungelernte Rezepte des offenen Berufs
--   C_TradeSkillUI.GetRecipeInfo(id)        { recipeID, name, learned, categoryID, ... }
--   C_TradeSkillUI.IsTradeSkillLinked/IsTradeSkillGuild/IsNPCCrafting: fremdes Fenster, nicht speichern
-- Alles in Forever seit 1.60.1 vorhanden, außer IsTradeSkillLinked/Guild (im Wiki ohne Forever-Angabe,
-- deshalb per Feature-Detection).

local _, GH = ...
local L = GH.L

local Professions = {}
GH.Professions = Professions

local RETRY_DELAY = 2
local MAX_RETRIES = 3

Professions.log = {} -- letzte Ereignisse für /gh debug prof
Professions.lastRecipeScan = nil

local function now()
  return type(GetServerTime) == "function" and GetServerTime() or time()
end

local function log(fmt, ...)
  local entry = string.format("%s " .. fmt, date and date("%H:%M:%S") or tostring(now()), ...)
  table.insert(Professions.log, entry)
  if #Professions.log > 15 then
    table.remove(Professions.log, 1)
  end
end

local function tsui(name)
  return C_TradeSkillUI and type(C_TradeSkillUI[name]) == "function" and C_TradeSkillUI[name] or nil
end

local function tsuiCall(name, ...)
  local fn = tsui(name)
  if fn then
    return fn(...)
  end
  return nil
end

-- Voller eigener Name. In Forever liefert UnitFullName("player") den Nachnamen im Realm-Feld
-- (im Spiel geprüft: "Pét", "Nat"), die Gildenliste "Pét Nat". GetRealmName() ist leer.
function Professions.OwnName()
  local first, second
  if type(UnitFullName) == "function" then
    first, second = UnitFullName("player")
  end
  if not first and type(UnitName) == "function" then
    first = UnitName("player")
  end
  if not first then
    return nil
  end
  local realm = type(GetRealmName) == "function" and GetRealmName() or ""
  local full = first
  if second and second ~= "" and second ~= realm then
    full = first .. " " .. second
  end
  return GH.NormalizeName(full)
end

----------------------------------------------------------------------
-- Berufe + Skill (geht jederzeit, ohne offenes Fenster)
----------------------------------------------------------------------

function Professions.ReadSkills()
  local out = {}
  if type(GetProfessions) ~= "function" or type(GetProfessionInfo) ~= "function" then
    return out
  end
  -- Forever liefert hier mehr als die 5 Retail-Werte (im Spiel: Erste Hilfe auf Platz 3),
  -- deshalb alle Rückgabewerte durchgehen statt feste Plätze anzunehmen.
  local indices = { GetProfessions() }
  for slot = 1, select("#", GetProfessions()) do
    local idx = indices[slot]
    if idx then
      local name, _, skill, max, _, _, skillLine = GetProfessionInfo(idx)
      if name and name ~= "" then
        out[#out + 1] = { name = name, skill = skill, max = max, skillLine = skillLine, slot = slot }
      end
    end
  end
  return out
end

function Professions.ScanSkills()
  local me = Professions.OwnName()
  if not (me and GH.store) then
    return
  end
  local c = GH.store:EnsureChar(me)
  c.hasAddon = true
  c.addonVersion = GH.version
  local changed = 0
  for _, p in ipairs(Professions.ReadSkills()) do
    if GH.store:SetOwnProfession(me, p.name, { skill = p.skill, max = p.max, skillLine = p.skillLine }) then
      changed = changed + 1
    end
  end
  log("Skills gescannt, %d geändert", changed)
  if changed > 0 and GH.Net then
    GH.Net.OwnDataChanged()
  end
end

----------------------------------------------------------------------
-- Rezepte (nur bei offenem, eigenem Berufsfenster)
----------------------------------------------------------------------

-- Liefert nil + Grund, wenn das Fenster nicht gescannt werden darf.
function Professions.WindowState()
  if not tsui("GetAllRecipeIDs") then
    return nil, "no-api"
  end
  if tsui("IsTradeSkillReady") and not C_TradeSkillUI.IsTradeSkillReady() then
    return nil, "not-ready"
  end
  if tsuiCall("IsTradeSkillLinked") then
    return nil, "linked"
  end
  if tsuiCall("IsTradeSkillGuild") then
    return nil, "guild"
  end
  if tsuiCall("IsNPCCrafting") then
    return nil, "npc"
  end
  local base = tsuiCall("GetBaseProfessionInfo")
  if type(base) ~= "table" or not base.professionName or base.professionName == "" then
    return nil, "no-profession"
  end
  return base
end

-- Liest die Rezepte des offenen Fensters: learned (IDs), all (IDs), base (Infotabelle)
function Professions.ReadRecipes()
  local base, reason = Professions.WindowState()
  if not base then
    return nil, reason
  end
  local learned, all, infos = {}, {}, {}
  for _, id in ipairs(C_TradeSkillUI.GetAllRecipeIDs() or {}) do
    all[#all + 1] = id
    local info = tsuiCall("GetRecipeInfo", id)
    if type(info) == "table" then
      infos[id] = info
      if info.learned then
        learned[#learned + 1] = id
      end
    end
  end
  return { base = base, learned = learned, all = all, infos = infos }
end

-- Falls der Beruf schon unter anderem Namen mit derselben skillLine gespeichert ist
-- (GetProfessionInfo und GetBaseProfessionInfo könnten verschieden benennen), diesen Namen nehmen.
function Professions.ResolveName(me, name, skillLine)
  local c = skillLine and GH.store:GetChar(me)
  if c then
    for stored, p in pairs(c.professions or {}) do
      if p.skillLine == skillLine then
        return stored
      end
    end
  end
  return name
end

-- Rezeptname und hergestellter Gegenstand je Rezept-ID merken (für Suche und Tooltip,
-- auch wenn das Fenster zu ist). Nur Einträge, die noch fehlen, damit es schnell bleibt.
-- Version des Cache-Formats. Ältere Einträge werden beim nächsten Scan neu gelesen.
-- 2: mit Reagenzien (reagents = { {itemID, Anzahl}, ... }) und Menge (qty)
Professions.CACHE_FORMAT = 2

-- Basis-Reagenzien aus GetRecipeSchematic(id).reagentSlotSchematics:
-- reagentType 1 = Basic (Enum.CraftingReagentType), reagents[1].itemID, quantityRequired.
local BASIC_REAGENT = (Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic) or 1

local function readReagents(schematic)
  local out = {}
  for _, slot in ipairs(schematic.reagentSlotSchematics or {}) do
    local first = slot.reagents and slot.reagents[1]
    if slot.reagentType == BASIC_REAGENT and first and first.itemID and (slot.quantityRequired or 0) > 0 then
      out[#out + 1] = { first.itemID, slot.quantityRequired }
    end
  end
  return out
end
Professions.ReadReagents = readReagents

-- Rezeptname, hergestellter Gegenstand und Reagenzien je Rezept-ID merken (für Suche, Filter
-- und Tooltip, auch wenn das Fenster zu ist). Nur fehlende oder veraltete Einträge, damit es schnell bleibt.
function Professions.CacheRecipeInfo(profName, data)
  local db = GH.store.db
  db.recipeInfo = db.recipeInfo or {}
  local cache = db.recipeInfo
  local added = 0
  for _, id in ipairs(data.all) do
    local entry = cache[id]
    if not entry or entry.prof ~= profName or entry.v ~= Professions.CACHE_FORMAT then
      local info = data.infos[id]
      local item, reagents, qty
      local schematic = tsuiCall("GetRecipeSchematic", id, false)
      if type(schematic) == "table" then
        item = schematic.outputItemID
        qty = schematic.quantityMin
        reagents = readReagents(schematic)
      end
      cache[id] = {
        v = Professions.CACHE_FORMAT, name = info and info.name, item = item, qty = qty,
        prof = profName, cat = info and info.categoryID, reagents = reagents,
      }
      added = added + 1
    end
  end
  if added > 0 then
    Professions.cacheVersion = (Professions.cacheVersion or 0) + 1
    log("%s: %d Rezepte im Namens-Cache ergänzt", profName, added)
  end
end

-- Rezepte anderer Spieler (aus dem Sync): Name und Gegenstand ohne offenes Berufsfenster
-- versuchen (GetRecipeInfo/GetRecipeSchematic mit beliebiger ID, Feature-Detection).
-- Klappt es nicht, nimmt die Suche den Zaubernamen (C_Spell.GetSpellName).
function Professions.CacheRemoteRecipes(profName, ids)
  local db = GH.store.db
  db.recipeInfo = db.recipeInfo or {}
  local cache = db.recipeInfo
  local added = 0
  for _, id in ipairs(ids) do
    if not cache[id] then
      local info = tsuiCall("GetRecipeInfo", id)
      local schematic = tsuiCall("GetRecipeSchematic", id, false)
      local item, qty, reagents
      if type(schematic) == "table" then
        item, qty, reagents = schematic.outputItemID, schematic.quantityMin, readReagents(schematic)
      end
      local name = type(info) == "table" and info.name or nil
      if not name and C_Spell and type(C_Spell.GetSpellName) == "function" then
        name = C_Spell.GetSpellName(id)
      end
      if name or item then
        cache[id] = {
          v = Professions.CACHE_FORMAT, name = name, item = item, qty = qty, prof = profName,
          cat = type(info) == "table" and info.categoryID or nil, reagents = reagents, remote = true,
        }
        added = added + 1
      end
    end
  end
  if added > 0 then
    Professions.cacheVersion = (Professions.cacheVersion or 0) + 1
    log("%s: %d fremde Rezepte im Cache ergänzt", profName, added)
  end
  return added
end

-- Referenzquelle "data" (Model/Reference.lua): mitgelieferte Rezeptliste Data/Recipes.lua
if GH.Reference then
  GH.Reference.Register("data", function()
    return GH.Reference.FromData(GH.RecipeData and GH.RecipeData.recipes, Professions.LocalNames())
  end)
  GH.Reference.Register("known", function()
    return GH.Reference.FromChars(GH.store.db.chars)
  end)
end

-- Berufsnamen je Skill-Line in der Sprache dieses Clients
function Professions.LocalNames()
  local lang = type(GetLocale) == "function" and GetLocale() or "enUS"
  local me = Professions.OwnName()
  return GH.Reference.ProfessionNames(me and GH.store:GetChar(me), lang)
end

-- Berufe aller (oder eines) Charaktere auf lokale Namen bringen (fremdsprachige Clients)
function Professions.Localize(onlyChar)
  if GH.Reference and GH.store then
    return GH.store:LocalizeProfessions(Professions.LocalNames(), onlyChar)
  end
  return 0
end

-- /gh debug missing: Referenzliste je Beruf (Referenz, Gilde kann, fehlend)
function Professions.DebugMissing()
  local reference, counts = GH.Reference.Merge()
  local catalog = GH.store:BuildCatalog()
  GH.Print("== Referenzliste ==")
  GH.Print("Daten: %s", GH.RecipeData and GH.RecipeData.version or "fehlen")
  for name, n in pairs(counts) do
    GH.Print("Quelle %s: %s Rezepte", name, tostring(n))
  end
  local summary = GH.Reference.Summary(reference, catalog)
  local profs = {}
  for prof in pairs(summary) do profs[#profs + 1] = prof end
  table.sort(profs)
  for _, prof in ipairs(profs) do
    local s = summary[prof]
    local own = 0
    local ids = (GH.store.db.recipeRef or {})[prof]
    GH.Print("%s: Referenz %d, Gilde kann %d, fehlend %d%s", prof, s.total, s.known, s.missing,
      ids and string.format(" (Berufsfenster: %d)", #ids) or "")
    -- Gelerntes, das nicht in der Referenz steht (Hinweis auf Lücken in der Liste)
    for id in pairs(catalog) do
      if GH.store:Knows(GH.Professions.OwnName(), id) and not reference[prof][id] then
        local info = (GH.store.db.recipeInfo or {})[id]
        if info and info.prof == prof then
          own = own + 1
          if own <= 5 then
            GH.Print("  nicht in Referenz: %d %s", id, tostring(info.name))
          end
        end
      end
    end
    if own > 5 then
      GH.Print("  ... insgesamt %d gelernte Rezepte nicht in der Referenz", own)
    end
  end
end

local retries = 0

function Professions.ScanRecipes()
  local me = Professions.OwnName()
  if not (me and GH.store) then
    return
  end
  local data, reason = Professions.ReadRecipes()
  if not data then
    log("Rezept-Scan übersprungen: %s", reason)
    return
  end
  local name = Professions.ResolveName(me, data.base.professionName, data.base.professionID)
  if #data.all == 0 then
    log("%s: noch keine Rezepte geladen", name)
    return
  end

  -- Gesamtliste (gelernt + ungelernt) als Grundlage für "fehlend" (M5) merken
  local db = GH.store.db
  db.recipeRef = db.recipeRef or {}
  db.recipeRef[name] = GH.Store.CleanIds(data.all)

  Professions.CacheRecipeInfo(name, data)

  local changed, why = GH.store:SetOwnProfession(me, name, {
    skill = data.base.skillLevel,
    max = data.base.maxSkillLevel,
    skillLine = data.base.professionID,
    recipes = data.learned,
  })
  Professions.lastRecipeScan = {
    time = now(), profession = name, learned = #data.learned, total = #data.all, result = why or (changed and "saved" or "unchanged"),
  }
  log("%s: %d von %d gelernt -> %s", name, #data.learned, #data.all, Professions.lastRecipeScan.result)

  if why == "partial" then
    if retries < MAX_RETRIES and C_Timer and type(C_Timer.After) == "function" then
      retries = retries + 1
      C_Timer.After(RETRY_DELAY, Professions.ScanRecipes)
    end
    return
  end
  retries = 0
  if changed then
    if GH.Net then
      GH.Net.OwnDataChanged()
    end
    GH.Print(L.RECIPES_SCANNED, name, #data.learned, #data.all)
    if GH.UI and GH.UI.Refresh then
      GH.UI.Refresh()
    end
  end
end

----------------------------------------------------------------------
-- Events
----------------------------------------------------------------------

local scanPending = false
local function scheduleRecipeScan(event)
  log("Event %s", event)
  if scanPending then
    return
  end
  scanPending = true
  local run = function()
    scanPending = false
    Professions.ScanRecipes()
  end
  if C_Timer and type(C_Timer.After) == "function" then
    C_Timer.After(0.5, run)
  else
    run()
  end
end

function Professions.OnLogin()
  Professions.ScanSkills()
  -- Daten anderssprachiger Mitglieder (aus älteren Versionen) auf lokale Berufsnamen bringen
  local n = Professions.Localize()
  if n > 0 then
    log("%d Berufe auf lokale Namen umbenannt", n)
  end
  GH.RegisterEvent("SKILL_LINES_CHANGED", function() Professions.ScanSkills() end)
  for _, ev in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED" }) do
    GH.RegisterEvent(ev, scheduleRecipeScan)
  end
  GH.RegisterEvent("TRADE_SKILL_CLOSE", function(event) log("Event %s", event) end)
end

----------------------------------------------------------------------
-- /gh debug prof
----------------------------------------------------------------------

local function fmtValues(...)
  local parts = {}
  for i = 1, select("#", ...) do
    parts[i] = tostring((select(i, ...)))
  end
  return table.concat(parts, ", ")
end

function Professions.DebugReport()
  GH.Print("== Berufe ==")
  local first, second
  if type(UnitFullName) == "function" then
    first, second = UnitFullName("player")
  end
  GH.Print("Eigener Name: %s (UnitFullName: %s / %s)", tostring(Professions.OwnName()), tostring(first), tostring(second))

  if type(GetProfessions) == "function" then
    GH.Print("GetProfessions: %s", fmtValues(GetProfessions()))
    local indices = { GetProfessions() }
    for slot = 1, select("#", GetProfessions()) do
      if indices[slot] then
        GH.Print("  [%d] GetProfessionInfo(%s): %s", slot, tostring(indices[slot]), fmtValues(GetProfessionInfo(indices[slot])))
      end
    end
  end

  GH.Print("Fenster: Ready %s, Linked %s, Guild %s, NPC %s",
    tostring(tsuiCall("IsTradeSkillReady")), tostring(tsuiCall("IsTradeSkillLinked")),
    tostring(tsuiCall("IsTradeSkillGuild")), tostring(tsuiCall("IsNPCCrafting")))
  local base = tsuiCall("GetBaseProfessionInfo")
  if type(base) == "table" then
    GH.Print("GetBaseProfessionInfo: id %s, Name %s, Skill %s/%s, primär %s, Eltern %s/%s",
      tostring(base.professionID), tostring(base.professionName), tostring(base.skillLevel),
      tostring(base.maxSkillLevel), tostring(base.isPrimaryProfession),
      tostring(base.parentProfessionID), tostring(base.parentProfessionName))
  end
  local child = tsuiCall("GetChildProfessionInfo")
  if type(child) == "table" then
    GH.Print("GetChildProfessionInfo: id %s, Name %s, Skill %s/%s", tostring(child.professionID),
      tostring(child.professionName), tostring(child.skillLevel), tostring(child.maxSkillLevel))
  end

  local ids = tsuiCall("GetAllRecipeIDs")
  if type(ids) == "table" then
    local learned = 0
    for _, id in ipairs(ids) do
      local info = tsuiCall("GetRecipeInfo", id)
      if type(info) == "table" and info.learned then
        learned = learned + 1
      end
    end
    GH.Print("GetAllRecipeIDs: %d gesamt, %d gelernt", #ids, learned)
    for i = 1, math.min(#ids, 5) do
      local info = tsuiCall("GetRecipeInfo", ids[i]) or {}
      GH.Print("  %s: %s, gelernt %s, Kategorie %s", tostring(ids[i]), tostring(info.name),
        tostring(info.learned), tostring(info.categoryID))
    end
  end

  local me = Professions.OwnName()
  local c = me and GH.store and GH.store:GetChar(me)
  if c then
    for name, p in pairs(c.professions or {}) do
      GH.Print("Gespeichert: %s %s/%s, %d Rezepte, skillLine %s, rev %s", name, tostring(p.skill),
        tostring(p.max), #(p.recipes or {}), tostring(p.skillLine), tostring(p.rev))
    end
  else
    GH.Print("Gespeichert: nichts für %s", tostring(me))
  end
  for _, line in ipairs(Professions.log) do
    GH.Print("Log: %s", line)
  end
end

return Professions
