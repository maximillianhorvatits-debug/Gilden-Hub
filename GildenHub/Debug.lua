-- GildenHub Debug: gibt Rohdaten der Spiel-API aus, damit wir nicht raten.
-- Jede API wird nur per Feature-Detection und pcall aufgerufen; fehlende
-- Funktionen erscheinen als MISSING, Fehler als ERROR.
local _, GH = ...
local L = GH.L

local D = {}
GH.Debug = D

local CHAT_LINES = 12        -- so viele Zeilen je Abschnitt im Chat
local ROSTER_LIMIT = 1000    -- Obergrenze gespeicherter Mitglieder
local RECIPE_SAMPLE = 8      -- so viele Rezepte je Beruf mit allen Rohfeldern

-- Hilfsfunktionen ---------------------------------------------------------

local function pack(...)
  return { n = select("#", ...), ... }
end

-- Löst "C_TradeSkillUI.GetAllRecipeIDs" in _G auf.
local function resolve(path)
  local obj = _G
  for part in path:gmatch("[^%.]+") do
    if type(obj) ~= "table" then return nil end
    obj = obj[part]
  end
  return obj
end
D.resolve = resolve

-- Ruft eine API sicher auf. Rückgabe: status ("OK", "MISSING", "ERROR"), Ergebnisse.
local function call(path, ...)
  local fn = resolve(path)
  if type(fn) ~= "function" then
    return "MISSING", { n = 0 }
  end
  local r = pack(pcall(fn, ...))
  if not r[1] then
    return "ERROR", { n = 1, tostring(r[2]) }
  end
  local out = { n = r.n - 1 }
  for i = 2, r.n do out[i - 1] = r[i] end
  return "OK", out
end
D.call = call

-- Wandelt einen Wert in lesbaren Text um (Tabellen begrenzt tief).
local function dump(v, depth)
  depth = depth or 0
  local t = type(v)
  if t == "string" then
    return string.format("%q", v)
  elseif t == "table" then
    if depth >= 2 then return "{...}" end
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    local parts = {}
    for i = 1, math.min(#keys, 40) do
      local k = keys[i]
      parts[#parts + 1] = tostring(k) .. "=" .. dump(v[k], depth + 1)
    end
    if #keys > 40 then parts[#parts + 1] = "...(" .. #keys .. " keys)" end
    return "{" .. table.concat(parts, ", ") .. "}"
  else
    return tostring(v)
  end
end
D.dump = dump

local function dumpResults(r)
  local parts = {}
  for i = 1, r.n do parts[i] = dump(r[i]) end
  return "n=" .. r.n .. ": " .. table.concat(parts, ", ")
end
D.dumpResults = dumpResults

-- Listet alle Bytes außer A-Z/a-z mit Position und Hex-Wert, damit wir sehen,
-- wie Vor-/Nachname und Realm getrennt sind (Leerzeichen, Bindestrich, Sonderzeichen).
local function nameBytes(s)
  if type(s) ~= "string" then return "(no string)" end
  local parts = {}
  for i = 1, #s do
    local b = s:byte(i)
    local isLetter = (b >= 65 and b <= 90) or (b >= 97 and b <= 122)
    if not isLetter then
      parts[#parts + 1] = string.format("%d:%02X", i, b)
    end
  end
  return "len=" .. #s .. " non-letter bytes=[" .. table.concat(parts, " ") .. "]"
end
D.nameBytes = nameBytes

-- Ausgabe-Puffer ------------------------------------------------------------

local current -- { name = ..., lines = {} }

local function begin(name)
  current = { name = name, lines = {} }
end

local function add(text)
  current.lines[#current.lines + 1] = text
end

-- Ruft auf und protokolliert "pfad(args) -> STATUS n=..: ..."
local function probe(label, path, ...)
  local status, r = call(path, ...)
  if status == "OK" then
    add(label .. " -> " .. dumpResults(r))
  elseif status == "MISSING" then
    add(label .. " -> MISSING")
  else
    add(label .. " -> ERROR " .. tostring(r[1]))
  end
  return status, r
end

local function finish(silent)
  local db = GH.db
  if db then
    db.debug = db.debug or {}
    db.debug.sections = db.debug.sections or {}
    db.debug.sections[current.name] = {
      time = date and date("%Y-%m-%d %H:%M:%S") or "?",
      lines = current.lines,
    }
  end
  if not silent then
    GH.Print("|cffffff00== " .. current.name .. " ==|r")
    local n = #current.lines
    for i = 1, math.min(n, CHAT_LINES) do GH.Print(current.lines[i]) end
    if n > CHAT_LINES then GH.Print(L.MORE_LINES:format(n - CHAT_LINES)) end
  end
  current = nil
end

-- Abschnitt: info -------------------------------------------------------------

function D.Info()
  begin("info")
  local status, r = probe("GetBuildInfo()", "GetBuildInfo")
  if status == "OK" then
    add("INTERFACE NUMBER = " .. tostring(r[4]) .. " (TOC says 16001)")
  end
  add("WOW_PROJECT_ID = " .. tostring(_G.WOW_PROJECT_ID))
  probe("GetLocale()", "GetLocale")
  probe("GetRealmName()", "GetRealmName")
  probe("GetNormalizedRealmName()", "GetNormalizedRealmName")
  probe("RegionalUniqueNamesEnabled()", "RegionalUniqueNamesEnabled")
  probe("C_PlayerInfo.ShouldDisplaySurname()", "C_PlayerInfo.ShouldDisplaySurname")
  local _, un = probe("UnitName('player')", "UnitName", "player")
  add("  bytes: " .. nameBytes(un[1]))
  local _, fn = probe("UnitFullName('player')", "UnitFullName", "player")
  add("  bytes: " .. nameBytes(fn[1]))
  local _, gn = probe("GetUnitName('player', true)", "GetUnitName", "player", true)
  add("  bytes: " .. nameBytes(gn[1]))
  probe("NameUtil.GetUnmodifiedUnitFullName('player')", "NameUtil.GetUnmodifiedUnitFullName", "player")
  probe("NameUtil.GetFullNameWithoutRealm('player')", "NameUtil.GetFullNameWithoutRealm", "player")
  probe("NameUtil.GetUnitFirstName('player')", "NameUtil.GetUnitFirstName", "player")
  probe("NameUtil.FormatUnitNameForDisplay('player')", "NameUtil.FormatUnitNameForDisplay", "player")
  probe("NameUtil.IsPlayerMe(UnitName)", "NameUtil.IsPlayerMe", un[1])
  probe("UnitGUID('player')", "UnitGUID", "player")
  probe("UnitClass('player')", "UnitClass", "player")
  probe("UnitLevel('player')", "UnitLevel", "player")
  probe("time()", "time")
  probe("GetServerTime()", "GetServerTime")
  finish()
end

-- Abschnitt: api (welche Funktionen gibt es?) ---------------------------------

local API_LIST = {
  -- Gilde
  "IsInGuild", "GetGuildInfo", "GetNumGuildMembers", "GetGuildRosterInfo",
  "GuildRoster", "C_GuildInfo.GuildRoster", "C_GuildInfo.GetGuildRankOrder",
  "GuildControlGetNumRanks", "GuildControlGetRankName", "GetGuildRosterShowOffline",
  "SetGuildRosterShowOffline", "C_Club.GetGuildClubId", "C_GuildInfo.CanEditOfficerNote",
  -- Namen
  "Ambiguate", "UnitFullName", "GetNormalizedRealmName", "NameUtil.SplitPlayerNameIntoParts",
  "C_NameUtil.ReplaceSurnameSeparatorWithLinkSeparator", "C_PlayerInfo.ShouldDisplaySurname",
  -- Berufe (Retail-Stil)
  "GetProfessions", "GetProfessionInfo", "C_TradeSkillUI.GetAllRecipeIDs",
  "C_TradeSkillUI.GetRecipeInfo", "C_TradeSkillUI.GetFilteredRecipeIDs",
  "C_TradeSkillUI.GetBaseProfessionInfo", "C_TradeSkillUI.GetChildProfessionInfo",
  "C_TradeSkillUI.GetChildProfessionInfos", "C_TradeSkillUI.GetProfessionInfoBySkillLineID",
  "C_TradeSkillUI.GetTradeSkillLine", "C_TradeSkillUI.IsTradeSkillReady",
  "C_TradeSkillUI.IsTradeSkillLinked", "C_TradeSkillUI.IsTradeSkillGuild",
  "C_TradeSkillUI.GetRecipeSchematic", "C_TradeSkillUI.GetRecipeItemLink",
  "C_TradeSkillUI.GetCategoryInfo", "C_TradeSkillUI.OpenTradeSkill",
  "C_TradeSkillUI.CanTradeSkillShowCraftingUI", "C_TradeSkillUI.HasNoReagentCost",
  "C_TradeSkillUI.GetAllProfessionTradeSkillLines",
  -- Berufe (Classic-Stil)
  "GetNumTradeSkills", "GetTradeSkillInfo", "GetTradeSkillLine", "GetTradeSkillRecipeLink",
  "GetTradeSkillItemLink", "GetNumCrafts", "GetCraftInfo", "GetCraftDisplaySkillLine",
  "GetNumSkillLines", "GetSkillLineInfo",
  -- Fertigkeiten (neu in Forever)
  "C_SkillInfo.GetNumSkillLines", "C_SkillInfo.GetSkillLineInfo",
  "C_SkillInfo.GetSkillLineInfoByID", "C_SkillInfo.GetSelectedSkill",
  "C_SpellBook.GetClassSkillLineInfo",
  -- Aufträge (Blizzard)
  "C_CraftingOrders.PlaceNewOrder", "C_CraftingOrders.ShouldShowCraftingOrderTab",
  -- Addon-Nachrichten
  "C_ChatInfo.RegisterAddonMessagePrefix", "C_ChatInfo.SendAddonMessage",
  "C_ChatInfo.AreOutgoingAddonChatMessagesRestricted", "C_ChatInfo.IsAddonMessagePrefixRegistered",
  "RegisterAddonMessagePrefix", "SendAddonMessage",
  -- Sonstiges
  "C_Timer.After", "C_Timer.NewTicker", "BackdropTemplateMixin", "Settings.RegisterAddOnCategory",
  "InterfaceOptions_AddCategory", "InCombatLockdown",
}

function D.Api()
  begin("api")
  local missing = {}
  for _, path in ipairs(API_LIST) do
    local t = type(resolve(path))
    add(path .. " = " .. t)
    if t == "nil" then missing[#missing + 1] = path end
  end
  table.insert(current.lines, 1, "MISSING (" .. #missing .. "): " .. table.concat(missing, ", "))
  finish()
end

-- Abschnitt: roster -----------------------------------------------------------

local rosterRetryPending = false

local function requestRoster()
  if type(resolve("C_GuildInfo.GuildRoster")) == "function" then
    pcall(_G.C_GuildInfo.GuildRoster)
  elseif type(_G.GuildRoster) == "function" then
    pcall(_G.GuildRoster)
  end
end

function D.Roster(isRetry)
  begin("roster")
  local _, inGuild = probe("IsInGuild()", "IsInGuild")
  probe("GetGuildInfo('player')", "GetGuildInfo", "player")
  probe("GetGuildRosterShowOffline()", "GetGuildRosterShowOffline")
  local status, counts = probe("GetNumGuildMembers()", "GetNumGuildMembers")
  local total = (status == "OK" and tonumber(counts[1])) or 0

  if inGuild[1] and total == 0 and not isRetry then
    rosterRetryPending = true
    requestRoster()
    add(L.ROSTER_RETRY)
    finish()
    return
  end

  local ranks = {}
  local st, nr = call("GuildControlGetNumRanks")
  if st == "OK" and tonumber(nr[1]) then
    for i = 1, nr[1] do
      local _, rn = call("GuildControlGetRankName", i)
      ranks[#ranks + 1] = i .. "=" .. tostring(rn[1])
    end
    add("ranks: " .. table.concat(ranks, ", "))
  end

  add("--- raw GetGuildRosterInfo(i), all return values ---")
  local limit = math.min(total, ROSTER_LIMIT)
  for i = 1, limit do
    local s, r = call("GetGuildRosterInfo", i)
    if s ~= "OK" then
      add(i .. ": " .. s .. " " .. tostring(r[1]))
      break
    end
    add(i .. ": " .. dumpResults(r))
    -- Für die ersten fünf: Namen genau zerlegen.
    if i <= 5 then
      local name = r[1]
      add("   bytes: " .. nameBytes(name))
      local _, a1 = call("Ambiguate", name, "guild")
      local _, a2 = call("Ambiguate", name, "none")
      add("   Ambiguate guild=" .. dump(a1[1]) .. " none=" .. dump(a2[1]))
      local s3, sp = call("NameUtil.SplitPlayerNameIntoParts", name)
      add("   NameUtil.SplitPlayerNameIntoParts -> " .. s3 .. " " .. dumpResults(sp))
      local s4, rs = call("C_NameUtil.ReplaceSurnameSeparatorWithLinkSeparator", name)
      add("   C_NameUtil.ReplaceSurnameSeparatorWithLinkSeparator -> " .. s4 .. " " .. dumpResults(rs))
    end
  end
  if total > limit then add("... " .. (total - limit) .. " more not stored") end
  -- Die vollständige Liste soll im Fenster stehen, im Chat nur der Anfang.
  finish()
end

-- Abschnitt: prof (Berufe und Rezepte) ---------------------------------------

-- Liest Rezepte aus dem gerade geöffneten Berufsfenster.
-- Rückgabe: Name des Berufs, Liste, Anzahl gelernt, Quelle
local function scanOpenRecipes()
  local profName = "?"
  local s, base = call("C_TradeSkillUI.GetBaseProfessionInfo")
  if s == "OK" and type(base[1]) == "table" then
    profName = tostring(base[1].professionName or base[1].parentProfessionName or "?")
  end
  local s2, line = call("C_TradeSkillUI.GetTradeSkillLine")
  if profName == "?" and s2 == "OK" and line[1] ~= nil then
    profName = tostring(line[2] or line[1])
  end

  local list, learned = {}, 0

  -- Retail-Weg
  local s3, ids = call("C_TradeSkillUI.GetAllRecipeIDs")
  if s3 == "OK" and type(ids[1]) == "table" and #ids[1] > 0 then
    for _, id in ipairs(ids[1]) do
      local _, ri = call("C_TradeSkillUI.GetRecipeInfo", id)
      local info = ri[1]
      local entry = { id = id }
      if type(info) == "table" then
        entry.name = info.name
        entry.learned = info.learned
        entry.categoryID = info.categoryID
        entry.type = info.type
        if info.learned then learned = learned + 1 end
      end
      list[#list + 1] = entry
    end
    return profName, list, learned, "C_TradeSkillUI.GetAllRecipeIDs"
  end

  -- Classic-Weg
  local s4, num = call("GetNumTradeSkills")
  if s4 == "OK" and tonumber(num[1]) and num[1] > 0 then
    local _, tl = call("GetTradeSkillLine")
    if tl[1] then profName = tostring(tl[1]) end
    for i = 1, num[1] do
      local _, ti = call("GetTradeSkillInfo", i)
      local _, link = call("GetTradeSkillRecipeLink", i)
      local entry = { index = i, name = ti[1], type = ti[2], link = link[1] }
      if ti[2] ~= "header" then learned = learned + 1 end
      list[#list + 1] = entry
    end
    return profName, list, learned, "GetNumTradeSkills"
  end

  -- Classic-Craft (Verzauberkunst & Co.)
  local s5, nc = call("GetNumCrafts")
  if s5 == "OK" and tonumber(nc[1]) and nc[1] > 0 then
    local _, cl = call("GetCraftDisplaySkillLine")
    if cl[1] then profName = tostring(cl[1]) end
    for i = 1, nc[1] do
      local _, ci = call("GetCraftInfo", i)
      list[#list + 1] = { index = i, name = ci[1], type = ci[3] }
      if ci[3] ~= "header" then learned = learned + 1 end
    end
    return profName, list, learned, "GetNumCrafts"
  end

  return profName, list, learned, "none"
end

local function storeRecipes(profName, list, learned, source)
  if not GH.db then return end
  GH.db.debug = GH.db.debug or {}
  GH.db.debug.recipes = GH.db.debug.recipes or {}
  GH.db.debug.recipes[profName] = {
    time = date and date("%Y-%m-%d %H:%M:%S") or "?",
    source = source, total = #list, learned = learned, list = list,
  }
end

function D.Prof()
  begin("prof")
  add("--- GetProfessions / GetProfessionInfo ---")
  local s, profs = probe("GetProfessions()", "GetProfessions")
  if s == "OK" then
    for i = 1, profs.n do
      if profs[i] then probe("  GetProfessionInfo(" .. tostring(profs[i]) .. ")", "GetProfessionInfo", profs[i]) end
    end
  end

  add("--- C_SkillInfo ---")
  local s2, n2 = probe("C_SkillInfo.GetNumSkillLines()", "C_SkillInfo.GetNumSkillLines")
  if s2 == "OK" and tonumber(n2[1]) then
    for i = 1, n2[1] do probe("  C_SkillInfo.GetSkillLineInfo(" .. i .. ")", "C_SkillInfo.GetSkillLineInfo", i) end
  end

  add("--- classic GetSkillLineInfo ---")
  local s3, n3 = probe("GetNumSkillLines()", "GetNumSkillLines")
  if s3 == "OK" and tonumber(n3[1]) then
    for i = 1, n3[1] do probe("  GetSkillLineInfo(" .. i .. ")", "GetSkillLineInfo", i) end
  end

  add("--- open profession window ---")
  probe("C_TradeSkillUI.IsTradeSkillReady()", "C_TradeSkillUI.IsTradeSkillReady")
  probe("C_TradeSkillUI.GetBaseProfessionInfo()", "C_TradeSkillUI.GetBaseProfessionInfo")
  probe("C_TradeSkillUI.GetChildProfessionInfo()", "C_TradeSkillUI.GetChildProfessionInfo")
  probe("C_TradeSkillUI.GetChildProfessionInfos()", "C_TradeSkillUI.GetChildProfessionInfos")
  probe("C_TradeSkillUI.GetTradeSkillLine()", "C_TradeSkillUI.GetTradeSkillLine")
  probe("C_TradeSkillUI.GetAllProfessionTradeSkillLines()", "C_TradeSkillUI.GetAllProfessionTradeSkillLines")
  probe("GetTradeSkillLine()", "GetTradeSkillLine")
  probe("GetNumTradeSkills()", "GetNumTradeSkills")
  probe("GetNumCrafts()", "GetNumCrafts")

  local profName, list, learned, source = scanOpenRecipes()
  add(string.format("recipes in open window: %s, %d total, %d learned, source %s",
    profName, #list, learned, source))
  -- Ein paar Rezepte mit allen Rohfeldern, damit wir die Struktur sehen.
  local sampled = 0
  for _, e in ipairs(list) do
    if sampled >= RECIPE_SAMPLE then break end
    if e.id then
      probe("  C_TradeSkillUI.GetRecipeInfo(" .. e.id .. ")", "C_TradeSkillUI.GetRecipeInfo", e.id)
      probe("  C_TradeSkillUI.GetRecipeItemLink(" .. e.id .. ")", "C_TradeSkillUI.GetRecipeItemLink", e.id)
    else
      probe("  GetTradeSkillInfo(" .. e.index .. ")", "GetTradeSkillInfo", e.index)
    end
    sampled = sampled + 1
  end
  if #list > 0 then storeRecipes(profName, list, learned, source) end

  add("--- recipes captured so far (all windows opened) ---")
  local rec = GH.db and GH.db.debug and GH.db.debug.recipes
  if rec then
    for name, r in pairs(rec) do
      add(string.format("%s: %d total, %d learned, %s, %s", name, r.total, r.learned, r.source, r.time))
    end
  end
  finish()
end

-- Automatischer Rezept-Scan beim Öffnen eines Berufsfensters ------------------

local scanScheduled = false
local lastSummary = {}

local function autoScan()
  scanScheduled = false
  local profName, list, learned, source = scanOpenRecipes()
  if #list == 0 then return end
  storeRecipes(profName, list, learned, source)
  local summary = profName .. "/" .. #list .. "/" .. learned
  if lastSummary[profName] ~= summary then
    lastSummary[profName] = summary
    GH.Print(L.RECIPES_CAPTURED:format(profName, #list, learned, source))
  end
end

local function scheduleScan()
  if scanScheduled then return end
  scanScheduled = true
  if type(resolve("C_Timer.After")) == "function" then
    C_Timer.After(0.5, autoScan)
  else
    autoScan()
  end
end

-- Zählt, welche relevanten Events überhaupt feuern.
local function countEvent(event)
  if not GH.db then return end
  GH.db.debug = GH.db.debug or {}
  GH.db.debug.events = GH.db.debug.events or {}
  GH.db.debug.events[event] = (GH.db.debug.events[event] or 0) + 1
end

local TRADE_EVENTS = {
  "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED",
  "TRADE_SKILL_CLOSE", "CRAFT_SHOW", "CRAFT_UPDATE", "CRAFT_CLOSE", "SKILL_LINES_CHANGED",
  "NEW_RECIPE_LEARNED",
}

function GH.OnDBReady()
  local registered, failed = {}, {}
  for _, ev in ipairs(TRADE_EVENTS) do
    local ok = GH.On(ev, function(event)
      countEvent(event)
      if event ~= "TRADE_SKILL_CLOSE" and event ~= "CRAFT_CLOSE" and event ~= "SKILL_LINES_CHANGED" then
        scheduleScan()
      end
    end)
    if ok then registered[#registered + 1] = ev else failed[#failed + 1] = ev end
  end
  GH.db.debug = GH.db.debug or {}
  GH.db.debug.registeredEvents = registered
  GH.db.debug.unknownEvents = failed

  GH.On("GUILD_ROSTER_UPDATE", function(event)
    countEvent(event)
    if rosterRetryPending then
      rosterRetryPending = false
      D.Roster(true)
    end
  end)

  GH.On("CHAT_MSG_ADDON", function(event, prefix, text, channel, sender)
    if prefix ~= GH.PREFIX then return end
    countEvent(event)
    begin("ping-received")
    add("prefix=" .. dump(prefix) .. " text=" .. dump(text) .. " channel=" .. dump(channel))
    add("sender=" .. dump(sender) .. " " .. nameBytes(sender))
    finish(true)
    GH.Print(L.PING_RECEIVED:format(tostring(sender), tostring(channel), tostring(text)))
  end)
end

-- Event-Mitschnitt (alle Events) -------------------------------------------

local watchFrame
local watching = false

function D.Watch()
  if not watchFrame then
    watchFrame = CreateFrame("Frame")
    watchFrame:SetScript("OnEvent", function(_, event, ...)
      local w = GH.db.debug.watch
      local e = w[event]
      if not e then
        -- Nur die erste Nutzlast speichern, sonst wird es riesig.
        local args = pack(...)
        e = { count = 0, first = dumpResults(args):sub(1, 300) }
        w[event] = e
      end
      e.count = e.count + 1
    end)
  end
  if type(watchFrame.RegisterAllEvents) ~= "function" then
    GH.Print(L.WATCH_MISSING)
    return
  end
  if not watching then
    GH.db.debug = GH.db.debug or {}
    GH.db.debug.watch = {}
    watchFrame:RegisterAllEvents()
    watching = true
    GH.Print(L.WATCH_ON)
  else
    watchFrame:UnregisterAllEvents()
    watching = false
    begin("watch")
    local names = {}
    for name in pairs(GH.db.debug.watch) do names[#names + 1] = name end
    table.sort(names)
    -- Interessante Events zuerst
    local pattern = { "TRADE", "CRAFT", "SKILL", "PROFESSION", "RECIPE", "CAMP", "GUILD", "SPELL" }
    for _, name in ipairs(names) do
      for _, p in ipairs(pattern) do
        if name:find(p, 1, true) then
          local e = GH.db.debug.watch[name]
          add("* " .. name .. " x" .. e.count .. " first: " .. e.first)
          break
        end
      end
    end
    add("--- all events ---")
    for _, name in ipairs(names) do
      add(name .. " x" .. GH.db.debug.watch[name].count)
    end
    GH.Print(L.WATCH_OFF:format(#names))
    finish()
  end
end

-- Ping (Addon-Nachricht) ------------------------------------------------------

function D.Ping()
  begin("ping")
  probe("C_ChatInfo.RegisterAddonMessagePrefix", "C_ChatInfo.RegisterAddonMessagePrefix", GH.PREFIX)
  probe("C_ChatInfo.IsAddonMessagePrefixRegistered", "C_ChatInfo.IsAddonMessagePrefixRegistered", GH.PREFIX)
  probe("C_ChatInfo.AreOutgoingAddonChatMessagesRestricted()", "C_ChatInfo.AreOutgoingAddonChatMessagesRestricted")
  probe("InCombatLockdown()", "InCombatLockdown")
  local msg = "PING " .. tostring(time and time() or 0)
  local status, r
  if type(resolve("C_ChatInfo.SendAddonMessage")) == "function" then
    status, r = probe("C_ChatInfo.SendAddonMessage GUILD", "C_ChatInfo.SendAddonMessage", GH.PREFIX, msg, "GUILD")
  else
    status, r = probe("SendAddonMessage GUILD", "SendAddonMessage", GH.PREFIX, msg, "GUILD")
  end
  GH.Print(L.PING_SENT:format(status .. " " .. dumpResults(r)))
  finish()
end

-- Fenster zum Kopieren --------------------------------------------------------

local function collectText()
  local out = {}
  local dbg = GH.db and GH.db.debug or {}
  out[#out + 1] = "GildenHub " .. GH.VERSION .. " debug dump"
  local order = { "info", "api", "roster", "prof", "watch", "ping", "ping-received" }
  local secs = dbg.sections or {}
  for _, name in ipairs(order) do
    local sec = secs[name]
    if sec then
      out[#out + 1] = ""
      out[#out + 1] = "== " .. name .. " (" .. sec.time .. ") =="
      for _, line in ipairs(sec.lines) do out[#out + 1] = line end
    end
  end
  out[#out + 1] = ""
  out[#out + 1] = "== recipes per profession =="
  for prof, r in pairs(dbg.recipes or {}) do
    out[#out + 1] = string.format("# %s: %d total, %d learned, %s, %s", prof, r.total, r.learned, r.source, r.time)
    for _, e in ipairs(r.list) do
      out[#out + 1] = "  " .. dump(e)
    end
  end
  out[#out + 1] = ""
  out[#out + 1] = "== event counts =="
  for ev, n in pairs(dbg.events or {}) do out[#out + 1] = ev .. " x" .. n end
  out[#out + 1] = "unknown events: " .. table.concat(dbg.unknownEvents or {}, ", ")
  return table.concat(out, "\n")
end
D.collectText = collectText

local window
function D.Show()
  if not window then
    window = CreateFrame("Frame", "GildenHubDebugWindow", UIParent)
    window:SetSize(760, 520)
    window:SetPoint("CENTER")
    window:SetFrameStrata("DIALOG")
    window:SetMovable(true)
    window:EnableMouse(true)
    window:RegisterForDrag("LeftButton")
    window:SetScript("OnDragStart", window.StartMoving)
    window:SetScript("OnDragStop", window.StopMovingOrSizing)
    local bg = window:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0, 0, 0, 0.85)
    local title = window:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 10, -8)
    title:SetText(L.WINDOW_TITLE)
    local close = CreateFrame("Button", nil, window, "UIPanelButtonTemplate")
    close:SetSize(90, 22)
    close:SetPoint("TOPRIGHT", -6, -4)
    close:SetText(L.CLOSE)
    close:SetScript("OnClick", function() window:Hide() end)
    local scroll = CreateFrame("ScrollFrame", "GildenHubDebugScroll", window, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 10, -32)
    scroll:SetPoint("BOTTOMRIGHT", -30, 10)
    local edit = CreateFrame("EditBox", nil, scroll)
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:SetFontObject(ChatFontNormal)
    edit:SetWidth(710)
    edit:SetMaxLetters(0)
    edit:SetScript("OnEscapePressed", function() window:Hide() end)
    scroll:SetScrollChild(edit)
    window.edit = edit
  end
  window.edit:SetText(collectText())
  window:Show()
  window.edit:SetFocus()
  window.edit:HighlightText()
end

-- Befehlsverteiler -----------------------------------------------------------

function D.Command(arg)
  arg = arg or ""
  if arg == "" or arg == "all" then
    D.Info(); D.Api(); D.Roster(); D.Prof()
    GH.Print(L.SAVED)
  elseif arg == "info" then D.Info()
  elseif arg == "api" then D.Api()
  elseif arg == "roster" then D.Roster()
  elseif arg == "prof" then D.Prof()
  elseif arg == "watch" then D.Watch()
  elseif arg == "ping" then D.Ping()
  elseif arg == "show" then D.Show()
  elseif arg == "clear" then
    if GH.db then GH.db.debug = nil end
    GH.Print(L.CLEARED)
  else
    GH.Print(L.UNKNOWN)
  end
end
