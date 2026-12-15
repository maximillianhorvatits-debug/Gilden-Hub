-- Rauchtest: lädt den Debug-Build mit einer nachgebauten WoW-Umgebung und
-- ruft alle /gh debug-Befehle auf. Aufruf: lua5.1 tests/smoke_debug.lua <retail|classic|empty>
local mode = arg[1] or "retail"
local printed = {}

local function newFrame()
  local f = { scripts = {}, events = {} }
  local mt = { __index = function(_, k)
    if k == "RegisterEvent" then
      return function(self, ev)
        if ev:find("^CRAFT_") and mode == "retail" then error("unknown event " .. ev) end
        self.events[ev] = true
      end
    elseif k == "RegisterAllEvents" then
      return function(self) self.all = true end
    elseif k == "SetScript" then
      return function(self, n, fn) self.scripts[n] = fn end
    elseif k == "CreateTexture" or k == "CreateFontString" then
      return function() return newFrame() end
    elseif k == "SetText" then
      return function(self, t) self.text = t end
    end
    return function() end
  end }
  return setmetatable(f, mt)
end

local frames = {}
CreateFrame = function(_, name) local f = newFrame(); frames[#frames + 1] = f; if name then _G[name] = f end; return f end
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) printed[#printed + 1] = m end }
GetLocale = function() return "deDE" end
SlashCmdList = {}
UIParent = {}
C_Timer = { After = function(_, fn) fn() end }

UnitName = function() return "Max Mustermann" end
GetBuildInfo = function() return "1.60.1", "71139", "Nov 24 2026", 16001 end
IsInGuild = function() return mode ~= "empty" end
GetNumGuildMembers = function() return mode == "empty" and 0 or 3, 1 end
GetGuildRosterInfo = function(i) return "Vorname" .. i .. " Nachname", "Offizier", 1, 60, "Krieger", "", "note", "", i == 1, 0, "WARRIOR" end
Ambiguate = function(n) return n end
GetProfessions = function() return 1, nil, 3 end
GetProfessionInfo = function(i) return "Beruf" .. i, 0, 100, 300 end

if mode == "retail" then
  C_TradeSkillUI = {
    GetBaseProfessionInfo = function() return { professionName = "Angeln" } end,
    GetAllRecipeIDs = function() return { 101, 102, 103 } end,
    GetRecipeInfo = function(id) return { name = "Rezept" .. id, learned = id ~= 103, categoryID = 7 } end,
  }
  C_SkillInfo = { GetNumSkillLines = function() return 2 end, GetSkillLineInfo = function(i) return { name = "S" .. i } end }
  C_ChatInfo = { RegisterAddonMessagePrefix = function() return true end, SendAddonMessage = function() return 0 end }
elseif mode == "classic" then
  GetNumTradeSkills = function() return 3 end
  GetTradeSkillLine = function() return "Kürschnerei", 50, 75 end
  GetTradeSkillInfo = function(i) return "R" .. i, i == 1 and "header" or "easy", 0 end
  SendAddonMessage = function() error("boom") end
end

local GH = {}
local function load(file)
  local chunk = assert(loadfile("GildenHub/" .. file))
  chunk("GildenHub", GH)
end
for _, f in ipairs({ "Locales/enUS.lua", "Locales/deDE.lua", "Core.lua", "Debug.lua" }) do load(f) end

local ev = GildenHubEventFrame
ev.scripts.OnEvent(ev, "ADDON_LOADED", "GildenHub")
assert(GH.db, "db not ready")

local cmd = SlashCmdList.GILDENHUB
for _, c in ipairs({ "", "debug", "debug info", "debug api", "debug roster", "debug prof",
                     "debug watch", "debug watch", "debug ping", "debug show", "xyz" }) do
  cmd(c)
end
ev.scripts.OnEvent(ev, "TRADE_SKILL_SHOW")
ev.scripts.OnEvent(ev, "GUILD_ROSTER_UPDATE")
ev.scripts.OnEvent(ev, "CHAT_MSG_ADDON", "GILDENHUB", "PING 1", "GUILD", "Max Mustermann")

for _, m in ipairs(printed) do
  assert(not m:find("^|cff33ccffGildenHub:|r Error in"), m)
end
local text = GH.Debug.collectText()
assert(text:find("== info"), "info missing")
if mode == "retail" then assert(text:find("Angeln: 3 total, 2 learned"), "recipes missing") end
if mode == "classic" then assert(text:find("Kürschnerei: 3 total, 2 learned"), "classic recipes missing") end
if mode ~= "empty" then assert(text:find("INTERFACE NUMBER = 16001"), "interface missing") end
cmd("debug clear")
print(mode .. ": OK, " .. #printed .. " chat lines, dump " .. #text .. " bytes")
if os.getenv("SHOW") then print(text) end
