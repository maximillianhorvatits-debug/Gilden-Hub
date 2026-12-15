-- GildenHub Core: Namespace, Events, Slash-Befehle, Debug.
local ADDON_NAME, GH = ...
_G.GildenHub = GH -- für /dump GildenHub im Spiel

GH.name = ADDON_NAME
GH.Model = GH.Model or {}

local Locale = GH.Model.Locale
local Store = GH.Store

GH.lang = Locale.Resolve("auto", GetLocale())
GH.L = Locale.NewProxy(GH.locales, function() return GH.lang end)
local L = GH.L

----------------------------------------------------------------------
-- Hilfsfunktionen
----------------------------------------------------------------------

local CHAT_PREFIX = "|cff33ccffGildenHub|r: "

function GH.Print(fmt, ...)
  local msg = fmt
  if select("#", ...) > 0 then
    msg = string.format(fmt, ...)
  end
  print(CHAT_PREFIX .. tostring(msg))
end

-- Liest ein Feld aus der .toc. C_AddOns.GetAddOnMetadata gibt es in Forever
-- seit 1.60.1; der globale Fallback bleibt für den Fall der Fälle.
function GH.GetMetadata(field)
  if C_AddOns and type(C_AddOns.GetAddOnMetadata) == "function" then
    return C_AddOns.GetAddOnMetadata(ADDON_NAME, field)
  end
  local legacy = _G.GetAddOnMetadata
  if type(legacy) == "function" then
    return legacy(ADDON_NAME, field)
  end
  return nil
end

GH.version = GH.GetMetadata("Version") or "?"

----------------------------------------------------------------------
-- Events
----------------------------------------------------------------------

local eventFrame = CreateFrame("Frame", "GildenHubEventFrame")
GH.eventFrame = eventFrame
local handlers = {} -- event -> Liste von Funktionen

-- Mehrere Module dürfen dasselbe Event abonnieren.
function GH.RegisterEvent(event, fn)
  local list = handlers[event]
  if not list then
    -- Unbekannte Events werfen in neueren Clients einen Fehler; dann nur merken.
    local ok = pcall(eventFrame.RegisterEvent, eventFrame, event)
    if not ok then
      GH.unknownEvents = GH.unknownEvents or {}
      GH.unknownEvents[#GH.unknownEvents + 1] = event
      return false
    end
    list = {}
    handlers[event] = list
  end
  list[#list + 1] = fn
  return true
end

-- Ohne fn werden alle Abonnenten des Events entfernt.
function GH.UnregisterEvent(event, fn)
  local list = handlers[event]
  if not list then
    return
  end
  if fn then
    for i = #list, 1, -1 do
      if list[i] == fn then
        table.remove(list, i)
      end
    end
  end
  if not fn or #list == 0 then
    handlers[event] = nil
    eventFrame:UnregisterEvent(event)
  end
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
  local list = handlers[event]
  if not list then
    return
  end
  -- Kopie, damit sich Handler während des Aufrufs abmelden dürfen
  local copy = { unpack(list) }
  for i = 1, #copy do
    copy[i](event, ...)
  end
end)

local function onAddonLoaded(_, loadedName)
  if loadedName ~= ADDON_NAME then
    return
  end
  GH.UnregisterEvent("ADDON_LOADED", onAddonLoaded)

  local db, note = Store.Init(_G.GildenHubDB)
  _G.GildenHubDB = db
  GH.db = db
  GH.dbNote = note
  GH.store = Store.New(db)

  GH.lang = Locale.Resolve(db.config.language, GetLocale())

  if GH.Minimap and GH.Minimap.Init then
    GH.Minimap.Init()
  end
end
GH.RegisterEvent("ADDON_LOADED", onAddonLoaded)

local function onLogin()
  GH.UnregisterEvent("PLAYER_LOGIN", onLogin)
  GH.Print(L.LOADED, GH.version)
  if GH.Roster and GH.Roster.OnLogin then
    GH.Roster.OnLogin()
  end
  if GH.Professions and GH.Professions.OnLogin then
    GH.Professions.OnLogin()
  end
  if GH.Net and GH.Net.OnLogin then
    GH.Net.OnLogin()
  end
  -- weitere Datensatz-Arten im Sync (nach Net.OnLogin, vor dem ersten HELLO)
  if GH.EventService and GH.EventService.OnLogin then
    GH.EventService.OnLogin()
  end
  if GH.BankService and GH.BankService.OnLogin then
    GH.BankService.OnLogin()
  end
  if GH.OrderService and GH.OrderService.OnLogin then
    GH.OrderService.OnLogin()
  end
  if GH.Items and GH.Items.OnLogin then
    GH.Items.OnLogin()
  end
  if GH.Tooltip and GH.Tooltip.Init then
    GH.Tooltip.Init()
  end
end
GH.RegisterEvent("PLAYER_LOGIN", onLogin)

----------------------------------------------------------------------
-- Debug-Bericht
----------------------------------------------------------------------

-- Spiel-APIs, die spätere Meilensteine brauchen. Hier wird nur geprüft,
-- ob es sie gibt (type), nichts wird aufgerufen.
local API_PROBES = {
  "C_AddOns.GetAddOnMetadata",
  "GetAddOnMetadata",
  -- M1 Roster
  "IsInGuild", "GetGuildInfo", "GetNumGuildMembers", "GetGuildRosterInfo",
  "C_GuildInfo.GuildRoster", "GuildRoster", "C_GuildInfo.GetGuildRankOrder",
  -- M2 Berufe
  "GetProfessions", "GetProfessionInfo",
  "GetNumTradeSkills", "GetTradeSkillInfo", "GetTradeSkillLine",
  "C_TradeSkillUI.GetAllRecipeIDs", "C_TradeSkillUI.GetRecipeInfo",
  "C_TradeSkillUI.GetBaseProfessionInfo", "C_TradeSkillUI.GetChildProfessionInfo",
  "C_TradeSkillUI.IsTradeSkillReady",
  -- M4 Sync
  "C_ChatInfo.RegisterAddonMessagePrefix", "C_ChatInfo.SendAddonMessage",
  "C_ChatInfo.InChatMessagingLockdown", "SendAddonMessage",
  -- Allgemein
  "C_Timer.After", "InCombatLockdown", "GetServerTime", "Ambiguate",
}

local function lookup(path)
  local value = _G
  for part in string.gmatch(path, "[^%.]+") do
    if type(value) ~= "table" then
      return nil
    end
    value = value[part]
  end
  return value
end

local function libVersion(major)
  if not LibStub then
    return "LibStub fehlt"
  end
  local lib, minor = LibStub(major, true)
  if not lib then
    return "nicht geladen"
  end
  return tostring(minor)
end

function GH.DebugReport()
  GH.Print("== %s ==", L.DEBUG_HEADER)

  local version, build, date, toc = GetBuildInfo()
  GH.Print("Client: %s build %s (%s), Interface %s", tostring(version), tostring(build), tostring(date), tostring(toc))
  GH.Print("Addon %s", GH.version)
  GH.Print("GetLocale(): %s, aktiv: %s, Einstellung: %s", tostring(GetLocale()), GH.lang,
    GH.db and tostring(GH.db.config.language) or "?")

  if GH.db then
    GH.Print("DB: dbVersion %s%s", tostring(GH.db.dbVersion), GH.dbNote and (" (" .. GH.dbNote .. ")") or "")
  else
    GH.Print("DB: nicht initialisiert")
  end

  GH.Print("Libs: LibStub %s, CallbackHandler-1.0 %s, LibDataBroker-1.1 %s, LibDBIcon-1.0 %s",
    LibStub and tostring(LibStub.minor) or "fehlt",
    libVersion("CallbackHandler-1.0"), libVersion("LibDataBroker-1.1"), libVersion("LibDBIcon-1.0"))

  if GH.unknownEvents then
    GH.Print("Unbekannte Events: %s", table.concat(GH.unknownEvents, ", "))
  end

  local present, missing = {}, {}
  for _, path in ipairs(API_PROBES) do
    if type(lookup(path)) == "function" then
      present[#present + 1] = path
    else
      missing[#missing + 1] = path
    end
  end
  GH.Print("API vorhanden: %s", table.concat(present, ", "))
  GH.Print("API fehlt: %s", #missing > 0 and table.concat(missing, ", ") or "-")

  local inCombat = type(InCombatLockdown) == "function" and InCombatLockdown() or false
  local inGuild = type(IsInGuild) == "function" and IsInGuild() or false
  GH.Print("Im Kampf: %s, In Gilde: %s", tostring(inCombat), tostring(inGuild))
end

----------------------------------------------------------------------
-- Slash-Befehle
----------------------------------------------------------------------

-- /gh debug alts: eigene Charaktere und verknüpfte Twinks anderer
function GH.DebugAlts()
  local acc = GH.db.account
  local own = {}
  for name in pairs(acc.chars) do own[#own + 1] = name end
  table.sort(own)
  GH.Print(L.ALTS_DEBUG_HEADER)
  GH.Print("Account: %s, Haupt: %s, in der Gilde geteilt: %s", table.concat(own, ", "), tostring(acc.main),
    table.concat(GH.store:OwnChars(), ", "))
  local seen = {}
  for name, c in pairs(GH.db.chars) do
    if c.alts and not seen[name] then
      local group = GH.store:LinkedChars(name)
      for _, n in ipairs(group) do seen[n] = true end
      GH.Print("%s: %s", GH.store:MainOf(name), table.concat(group, ", "))
    end
  end
end

local function printHelp()
  GH.Print(L.HELP_HEADER)
  GH.Print(L.HELP_TOGGLE)
  GH.Print(L.HELP_DEBUG)
  GH.Print(L.HELP_DEBUG_ROSTER)
  GH.Print(L.HELP_DEBUG_PROF)
  GH.Print(L.HELP_DEBUG_ITEMS)
  GH.Print(L.HELP_DEBUG_UI)
  GH.Print(L.HELP_DEBUG_SYNC)
  GH.Print(L.HELP_DEBUG_MISSING)
  GH.Print(L.HELP_DEBUG_PRICES)
  GH.Print(L.HELP_DEBUG_ORDERS)
  GH.Print(L.HELP_SYNC)
  GH.Print(L.HELP_NOTICE)
  GH.Print(L.HELP_MAIN)
  GH.Print(L.HELP_DEBUG_EVENTS)
  GH.Print(L.HELP_DEBUG_BANK)
  GH.Print(L.HELP_MINIMAP)
  GH.Print(L.HELP_RESET)
  GH.Print(L.HELP_HELP)
end

local commands = {
  [""] = function() GH.UI.Toggle() end,
  debug = function(arg)
    if arg == "roster" then
      GH.Roster.DebugReport()
    elseif arg == "prof" then
      GH.Professions.DebugReport()
    elseif arg == "items" then
      GH.UI.panels.recipes.DebugItems()
    elseif arg == "prices" then
      GH.PricesScan.DebugReport()
    elseif arg == "missing" then
      GH.Professions.DebugMissing()
    elseif arg == "sync" then
      GH.Net.DebugReport()
    elseif arg == "orders" then
      GH.OrderService.DebugReport()
    elseif arg == "events" then
      GH.EventService.DebugReport()
    elseif arg == "bank" then
      GH.BankService.DebugReport()
    elseif arg == "alts" then
      GH.DebugAlts()
    elseif arg == "ui" then
      GH.UI.Style.DebugReport()
    else
      GH.DebugReport()
    end
  end,
  help = printHelp,
  minimap = function() GH.Minimap.Toggle() end,
  sync = function()
    GH.Print(GH.Net.HelloNow() and L.SYNC_HELLO_SENT or L.SYNC_UNAVAILABLE)
  end,
  reset = function() GH.UI.ResetPosition() end,
  main = function()
    local me = GH.Professions.OwnName()
    if me and GH.store:SetMain(me) then
      GH.Print(L.MAIN_SET, GH.NormalizeName(me))
      if GH.Net and GH.Net.OwnDataChanged then GH.Net.OwnDataChanged() end
      GH.UI.Refresh()
    else
      GH.Print(L.MAIN_UNKNOWN)
    end
  end,
  notice = function()
    GH.Print(GH.OrderService.ToggleNotice() and L.NOTICE_ON or L.NOTICE_OFF)
  end,
}

function GH.HandleSlash(msg)
  local cmd, arg = string.match(msg or "", "^%s*(%S*)%s*(.-)%s*$")
  cmd, arg = string.lower(cmd or ""), string.lower(arg or "")
  local fn = commands[cmd]
  if fn then
    fn(arg)
  else
    GH.Print(L.UNKNOWN_COMMAND, cmd)
  end
end

SLASH_GILDENHUB1 = "/gh"
SLASH_GILDENHUB2 = "/gildenhub"
SlashCmdList.GILDENHUB = GH.HandleSlash

-- Aufruf aus dem Addon-Fach (AddonCompartmentFunc in der .toc)
function GildenHub_OnAddonCompartmentClick()
  GH.UI.Toggle()
end
