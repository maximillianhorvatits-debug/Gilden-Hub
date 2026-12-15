-- GildenHub Core: Namespace, Events, Slash-Befehle, Debug.
local ADDON_NAME, GH = ...
_G.GildenHub = GH -- für /dump GildenHub im Spiel

GH.name = ADDON_NAME
GH.Model = GH.Model or {}

local Locale = GH.Model.Locale
local Store = GH.Model.Store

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
local handlers = {}

function GH.RegisterEvent(event, fn)
  handlers[event] = fn
  eventFrame:RegisterEvent(event)
end

function GH.UnregisterEvent(event)
  handlers[event] = nil
  eventFrame:UnregisterEvent(event)
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
  local fn = handlers[event]
  if fn then
    fn(event, ...)
  end
end)

GH.RegisterEvent("ADDON_LOADED", function(_, loadedName)
  if loadedName ~= ADDON_NAME then
    return
  end
  GH.UnregisterEvent("ADDON_LOADED")

  local db, note = Store.Init(_G.GildenHubDB)
  _G.GildenHubDB = db
  GH.db = db
  GH.dbNote = note

  GH.lang = Locale.Resolve(db.config.language, GetLocale())

  if GH.Minimap and GH.Minimap.Init then
    GH.Minimap.Init()
  end
end)

GH.RegisterEvent("PLAYER_LOGIN", function()
  GH.UnregisterEvent("PLAYER_LOGIN")
  GH.Print(L.LOADED, GH.version)
end)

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
  GH.Print("TOC Interface: %s, Addon %s", tostring(GH.GetMetadata("Interface")), GH.version)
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

local function printHelp()
  GH.Print(L.HELP_HEADER)
  GH.Print(L.HELP_TOGGLE)
  GH.Print(L.HELP_DEBUG)
  GH.Print(L.HELP_MINIMAP)
  GH.Print(L.HELP_RESET)
  GH.Print(L.HELP_HELP)
end

local commands = {
  [""] = function() GH.UI.Toggle() end,
  debug = function() GH.DebugReport() end,
  help = printHelp,
  minimap = function() GH.Minimap.Toggle() end,
  reset = function() GH.UI.ResetPosition() end,
}

function GH.HandleSlash(msg)
  local cmd = string.lower(string.match(msg or "", "^%s*(%S*)") or "")
  local fn = commands[cmd]
  if fn then
    fn()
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
