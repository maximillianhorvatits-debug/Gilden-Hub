-- GildenHub Core: Namespace, SavedVariables, Events, Slash-Befehle.
local ADDON_NAME, GH = ...
_G.GildenHub = GH

GH.VERSION = "0.0.1-debug"
GH.DB_VERSION = 1
GH.PREFIX = "GILDENHUB"

local L = GH.L

function GH.Print(msg)
  local frame = DEFAULT_CHAT_FRAME
  if frame then
    frame:AddMessage("|cff33ccffGildenHub:|r " .. tostring(msg))
  end
end

-- Events ------------------------------------------------------------------
local eventFrame = CreateFrame("Frame", "GildenHubEventFrame")
GH.eventFrame = eventFrame
GH.handlers = {}

-- Registriert ein Event, falls der Client es kennt (unbekannte Events werfen
-- in neueren Clients einen Fehler). Gibt true zurück, wenn es geklappt hat.
function GH.On(event, fn)
  local ok = pcall(eventFrame.RegisterEvent, eventFrame, event)
  if ok then
    GH.handlers[event] = GH.handlers[event] or {}
    table.insert(GH.handlers[event], fn)
  end
  return ok
end

eventFrame:SetScript("OnEvent", function(_, event, ...)
  local list = GH.handlers[event]
  if not list then return end
  for i = 1, #list do
    local ok, err = pcall(list[i], event, ...)
    if not ok then
      GH.Print("Error in " .. event .. ": " .. tostring(err))
    end
  end
end)

GH.On("ADDON_LOADED", function(_, name)
  if name ~= ADDON_NAME then return end
  if type(GildenHubDB) ~= "table" then
    GildenHubDB = { dbVersion = GH.DB_VERSION }
  end
  GildenHubDB.dbVersion = GildenHubDB.dbVersion or GH.DB_VERSION
  GH.db = GildenHubDB
  if GH.OnDBReady then GH.OnDBReady() end
end)

-- Slash-Befehle -----------------------------------------------------------
local function ShowHelp()
  GH.Print(L.HELP_HEADER .. " v" .. GH.VERSION)
  GH.Print(L.HELP_DEBUG)
  GH.Print(L.HELP_SECTIONS)
  GH.Print(L.HELP_WATCH)
  GH.Print(L.HELP_PING)
  GH.Print(L.HELP_SHOW)
  GH.Print(L.HELP_CLEAR)
end

SLASH_GILDENHUB1 = "/gh"
SLASH_GILDENHUB2 = "/gildenhub"
SlashCmdList.GILDENHUB = function(input)
  input = (input or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  local cmd, rest = input:match("^(%S*)%s*(.*)$")
  if cmd == "" or cmd == "help" then
    ShowHelp()
  elseif cmd == "debug" and GH.Debug then
    GH.Debug.Command(rest)
  else
    GH.Print(L.UNKNOWN)
  end
end
