-- GildenHub – Model/MemberList.lua
-- Zeilen für den Mitglieder-Tab: filtern und sortieren. Reine Logik, kein WoW-API-Zugriff.

local _, GH = ...
GH = GH or {}

local MemberList = {}
GH.MemberList = MemberList

MemberList.SORT_KEYS = { "name", "class", "level", "rank", "lastSeen" }

-- Kleinbuchstaben für die Suche (byteweise, wie GH.Names.Key)
local function lower(s)
  return type(s) == "string" and s:lower() or ""
end

-- Zeitpunkt für die Sortierung "zuletzt online": online zählt als jetzt.
local function seenValue(row, now)
  if row.online then
    return now
  end
  return row.lastSeen or 0
end

local function nameLess(a, b)
  if GH.Names and GH.Names.Less then
    return GH.Names.Less(a.name, b.name)
  end
  return a.name < b.name
end

local comparators = {
  name = function() return nil end, -- nur Namensvergleich (unten)
  class = function(a, b)
    local ca, cb = a.class or "", b.class or ""
    if ca ~= cb then return ca < cb end
  end,
  level = function(a, b)
    local la, lb = a.level or 0, b.level or 0
    if la ~= lb then return la < lb end
  end,
  rank = function(a, b)
    -- Rang 0 ist der Gildenmeister, also "höchster" Rang zuerst bei aufsteigender Sortierung
    local ra, rb = a.rankIndex or 99, b.rankIndex or 99
    if ra ~= rb then return ra < rb end
  end,
  lastSeen = function(a, b, now)
    -- aufsteigend = zuletzt gesehen zuerst (online oben)
    local sa, sb = seenValue(a, now), seenValue(b, now)
    if sa ~= sb then return sa > sb end
  end,
}

-- chars: GildenHubDB.chars (Schlüssel = normalisierter Name)
-- opts: { search, class, rankIndex, onlineOnly, addonOnly, includeFormer,
--         sortKey, descending, now }
-- Rückgabe: Liste von Zeilen { name, class, level, rankIndex, note, online, lastSeen, hasAddon, inGuild }
function MemberList.Build(chars, opts)
  opts = opts or {}
  local now = opts.now or 0
  local search = lower(opts.search)
  local rows = {}
  for name, c in pairs(chars or {}) do
    local keep = true
    if c.inGuild == false and not opts.includeFormer then
      keep = false
    end
    if keep and search ~= "" and not lower(name):find(search, 1, true) then
      keep = false
    end
    if keep and opts.class and c.class ~= opts.class then
      keep = false
    end
    if keep and opts.rankIndex and c.rankIndex ~= opts.rankIndex then
      keep = false
    end
    if keep and opts.onlineOnly and not c.online then
      keep = false
    end
    if keep and opts.addonOnly and not c.hasAddon then
      keep = false
    end
    if keep then
      rows[#rows + 1] = {
        name = name,
        class = c.class,
        level = c.level,
        rankIndex = c.rankIndex,
        note = c.note,
        online = c.online and true or false,
        lastSeen = c.lastSeen,
        hasAddon = c.hasAddon and true or false,
        inGuild = c.inGuild ~= false,
      }
    end
  end

  local sortKey = comparators[opts.sortKey] and opts.sortKey or "name"
  local cmp = comparators[sortKey]
  local desc = opts.descending and true or false
  table.sort(rows, function(a, b)
    local r = cmp(a, b, now) -- true/false wenn verschieden, nil bei Gleichstand
    if r ~= nil then
      if desc then
        return not r
      end
      return r
    end
    -- Gleichstand: nach Namen, damit die Reihenfolge stabil ist
    if desc and sortKey == "name" then
      return nameLess(b, a)
    end
    return nameLess(a, b)
  end)
  return rows
end

-- Werte, nach denen man filtern kann (für die Umschalter im UI), sortiert.
function MemberList.Distinct(chars, field)
  local seen, out = {}, {}
  for _, c in pairs(chars or {}) do
    local v = c[field]
    if v ~= nil and c.inGuild ~= false and not seen[v] then
      seen[v] = true
      out[#out + 1] = v
    end
  end
  table.sort(out)
  return out
end

-- Zahlen für die Statuszeile
function MemberList.Counts(chars)
  local total, online, addon = 0, 0, 0
  for _, c in pairs(chars or {}) do
    if c.inGuild ~= false then
      total = total + 1
      if c.online then online = online + 1 end
      if c.hasAddon then addon = addon + 1 end
    end
  end
  return total, online, addon
end

-- Zeit seit lastSeen grob einteilen: "online", "hours", "days", "months", "never"
function MemberList.Age(row, now)
  if row.online then
    return "online", 0
  end
  if not row.lastSeen or row.lastSeen <= 0 then
    return "never", 0
  end
  local diff = math.max(0, (now or 0) - row.lastSeen)
  local hours = math.floor(diff / 3600)
  if hours < 24 then
    return "hours", hours
  end
  local days = math.floor(hours / 24)
  if days < 60 then
    return "days", days
  end
  return "months", math.floor(days / 30)
end

-- Rohwerte aus GetGuildRosterLastOnline in Sekunden umrechnen (grob: 1 Jahr = 365 Tage, 1 Monat = 30 Tage)
function MemberList.OfflineSeconds(years, months, days, hours)
  local d = (years or 0) * 365 + (months or 0) * 30 + (days or 0)
  return d * 86400 + (hours or 0) * 3600
end

return MemberList
