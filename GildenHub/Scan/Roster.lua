-- GildenHub – Scan/Roster.lua
-- Liest die Gildenliste aus der Spiel-API und schreibt sie über GH.store ins Model.
-- APIs geprüft auf warcraft.wiki.gg (alle in Forever seit 1.60.1):
--   C_GuildInfo.GuildRoster()  fordert Daten an, wird < 10 s nach dem letzten Aufruf ignoriert
--   GetNumGuildMembers()       -> numTotal, numOnline
--   GetGuildRosterInfo(i)      -> name, rankName, rankIndex, level, classDisplayName, zone,
--                                 publicNote, officerNote, isOnline, status, class, ...
--   GetGuildRosterLastOnline(i)-> years, months, days, hours (jeweils evtl. nil)
--   Event GUILD_ROSTER_UPDATE

local _, GH = ...

local Roster = {}
GH.Roster = Roster

local REQUEST_INTERVAL = 15 -- Sekunden, etwas über der 10-s-Sperre der API
local DEBOUNCE = 1 -- GUILD_ROSTER_UPDATE kommt oft mehrfach hintereinander

local lastRequest = 0
local pending = false
Roster.lastScan = nil -- { time, total, online, stored }

local function now()
  if type(GetServerTime) == "function" then
    return GetServerTime()
  end
  return time()
end

local function inGuild()
  return type(IsInGuild) == "function" and IsInGuild()
end

-- Fordert frische Daten an (gedrosselt). Das Ergebnis kommt per GUILD_ROSTER_UPDATE.
function Roster.Request()
  if not inGuild() then
    return
  end
  local t = now()
  if t - lastRequest < REQUEST_INTERVAL then
    return
  end
  lastRequest = t
  if C_GuildInfo and type(C_GuildInfo.GuildRoster) == "function" then
    C_GuildInfo.GuildRoster()
  end
end

-- Liest alle Einträge aus der API. Gibt entries, guildInfo zurück oder nil, wenn nichts da ist.
function Roster.Read()
  if not inGuild() or type(GetNumGuildMembers) ~= "function" then
    return nil
  end
  local total = GetNumGuildMembers()
  if not total or total == 0 then
    return nil -- Daten noch nicht geladen
  end
  local t = now()
  local entries, ranks = {}, {}
  for i = 1, total do
    local name, rankName, rankIndex, level, _, _, publicNote, _, isOnline, _, class = GetGuildRosterInfo(i)
    if name then
      local e = {
        name = name,
        class = class,
        level = level,
        rankIndex = rankIndex,
        note = publicNote,
        online = isOnline and true or false,
      }
      if not isOnline and type(GetGuildRosterLastOnline) == "function" then
        local y, m, d, h = GetGuildRosterLastOnline(i)
        if y or m or d or h then
          e.lastSeen = t - GH.MemberList.OfflineSeconds(y, m, d, h)
        end
      end
      entries[#entries + 1] = e
      if rankIndex and rankName then
        ranks[rankIndex] = rankName
      end
    end
  end
  local guildName = type(GetGuildInfo) == "function" and GetGuildInfo("player") or nil
  return entries, { name = guildName, ranks = ranks, total = total }
end

function Roster.Scan()
  pending = false
  if not GH.store then
    return
  end
  local entries, info = Roster.Read()
  if not entries or #entries == 0 then
    return
  end
  GH.store:UpdateRoster(entries, now())
  local db = GH.store.db
  db.guild = db.guild or {}
  db.guild.name = info.name or db.guild.name
  db.guild.ranks = info.ranks
  db.guild.updatedAt = now()
  local _, online = GetNumGuildMembers()
  Roster.lastScan = { time = now(), total = info.total, online = online, stored = #entries }
  -- Twinks: eigenen Charakter merken; ändert sich die Liste, die eigenen Daten neu verteilen
  local me = GH.Professions and GH.Professions.OwnName()
  if me and GH.store:GetChar(me) and GH.store:RegisterOwnChar(me) and GH.Net and GH.Net.OwnDataChanged then
    GH.Net.OwnDataChanged()
  end
  if GH.UI and GH.UI.Refresh then
    GH.UI.Refresh()
  end
end

local function onRosterUpdate()
  if pending then
    return
  end
  pending = true
  if C_Timer and type(C_Timer.After) == "function" then
    C_Timer.After(DEBOUNCE, Roster.Scan)
  else
    Roster.Scan()
  end
end

function Roster.OnLogin()
  GH.RegisterEvent("GUILD_ROSTER_UPDATE", onRosterUpdate)
  GH.RegisterEvent("PLAYER_GUILD_UPDATE", function()
    lastRequest = 0
    Roster.Request()
  end)
  Roster.Request()
end

-- Name eines Rangs aus dem Cache (für das UI)
function Roster.RankName(rankIndex)
  local g = GH.db and GH.db.guild
  return g and g.ranks and g.ranks[rankIndex] or (rankIndex and ("#" .. rankIndex)) or "?"
end

-- /gh debug roster: Rohdaten, damit wir sehen, wie Forever Namen liefert
local function describeName(name)
  if type(name) ~= "string" then
    return tostring(name)
  end
  local nonLetters = {}
  for i = 1, #name do
    local b = name:byte(i)
    local isAsciiLetter = (b >= 65 and b <= 90) or (b >= 97 and b <= 122)
    if not isAsciiLetter and b < 128 then
      nonLetters[#nonLetters + 1] = string.format("%d@%d", b, i)
    end
  end
  return string.format('"%s" (%d Bytes, ASCII-Sonderzeichen: %s)', name, #name,
    #nonLetters > 0 and table.concat(nonLetters, " ") or "-")
end

function Roster.DebugReport()
  GH.Print("== Roster ==")
  GH.Print("IsInGuild: %s, GetGuildInfo: %s", tostring(inGuild()),
    tostring(type(GetGuildInfo) == "function" and GetGuildInfo("player") or nil))
  if type(UnitName) == "function" then
    GH.Print("UnitName(player): %s", describeName(UnitName("player")))
  end
  if type(UnitFullName) == "function" then
    local n, realm = UnitFullName("player")
    GH.Print("UnitFullName(player): %s, Realm: %s", describeName(n), describeName(realm))
  end
  if type(GetRealmName) == "function" then
    GH.Print("GetRealmName(): %s", describeName(GetRealmName()))
  end
  if type(GetNumGuildMembers) == "function" then
    local total, online = GetNumGuildMembers()
    GH.Print("GetNumGuildMembers: %s gesamt, %s online", tostring(total), tostring(online))
    for i = 1, math.min(total or 0, 8) do
      local name, rankName, rankIndex, level, classDisplay, zone, _, _, isOnline, status, class = GetGuildRosterInfo(i)
      local y, m, d, h
      if type(GetGuildRosterLastOnline) == "function" then
        y, m, d, h = GetGuildRosterLastOnline(i)
      end
      GH.Print("#%d %s | Rang %s=%s | Lvl %s | %s/%s | online %s status %s | Zone %s | zuletzt %s/%s/%s/%s",
        i, describeName(name), tostring(rankIndex), tostring(rankName), tostring(level),
        tostring(class), tostring(classDisplay), tostring(isOnline), tostring(status), tostring(zone),
        tostring(y), tostring(m), tostring(d), tostring(h))
    end
  end
  local s = Roster.lastScan
  if s then
    GH.Print("Letzter Scan: %d Einträge gespeichert (API %s, online %s)", s.stored, tostring(s.total), tostring(s.online))
  else
    GH.Print("Noch kein Scan seit dem Login")
  end
  if GH.db then
    local total, online = GH.MemberList.Counts(GH.db.chars)
    GH.Print("Gespeichert: %d Mitglieder, %d online", total, online)
  end
end

return Roster
