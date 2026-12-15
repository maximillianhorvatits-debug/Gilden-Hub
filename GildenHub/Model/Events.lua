-- GildenHub – Model/Events.lua
-- Terminplaner: Termine (Raid, Dungeon, PvP, Sonstiges) und Anmeldungen. Reine Logik.
--
-- Termin:     { id = "Ersteller#n", creator, title, at (Serverzeit, Sekunden), kind, note, size,
--               cancelled, rev, updatedAt, updatedBy }
--             Besitzer ist der Ersteller; Offiziere dürfen bearbeiten und absagen.
-- Anmeldung:  signups[Termin-ID][Charakter] = { s = "yes"|"maybe"|"no", r = "tank"|"heal"|"dps",
--               rev, at }. Besitzer ist der Charakter selbst.
-- Konflikt:   höhere rev gewinnt, dann späteres updatedAt/at, dann kleinerer Name (wie Aufträge).

local _, GH = ...
GH = GH or {}

local Events = {}
GH.Events = Events

Events.KINDS = { "raid", "dungeon", "pvp", "other" }
Events.STATUSES = { "yes", "maybe", "no" }
Events.ROLES = { "tank", "heal", "dps" }
Events.MAX_TITLE = 40
Events.MAX_NOTE = 120
Events.MAX_SIZE = 40
Events.KEEP_AFTER = 2 * 86400   -- vergangene Termine so lange abgleichen und anzeigen
Events.PRUNE_AFTER = 14 * 86400 -- danach löschen

local KIND_SET, STATUS_SET, ROLE_SET = {}, {}, {}
for _, k in ipairs(Events.KINDS) do KIND_SET[k] = true end
for _, k in ipairs(Events.STATUSES) do STATUS_SET[k] = true end
for _, k in ipairs(Events.ROLES) do ROLE_SET[k] = true end

local function N(name)
  return GH.NormalizeName(name)
end

local function same(a, b)
  return GH.Names.Equal(a, b)
end

local function cleanText(text, max)
  if type(text) ~= "string" then
    return ""
  end
  text = text:gsub("[%c]", " ")
  if #text > max then
    text = text:sub(1, max):gsub("[\192-\255][\128-\191]*$", "")
  end
  return text
end

local function copy(t)
  local c = {}
  for k, v in pairs(t) do c[k] = v end
  return c
end

local function validTime(t)
  return type(t) == "number" and t > 0 and t == math.floor(t)
end

function Events.MakeId(creator, counter)
  local c = N(creator)
  if not c or type(counter) ~= "number" then
    return nil
  end
  return c .. "#" .. counter
end

-- Felder prüfen (für Create und Edit). Rückgabe: bereinigte Felder oder nil, grund
local function cleanFields(f)
  local title = cleanText(f.title, Events.MAX_TITLE):gsub("^%s+", ""):gsub("%s+$", "")
  if title == "" then
    return nil, "title"
  end
  if not validTime(f.at) then
    return nil, "time"
  end
  local kind = f.kind or "raid"
  if not KIND_SET[kind] then
    return nil, "kind"
  end
  local size = tonumber(f.size) or 0
  if size < 0 or size > Events.MAX_SIZE or size ~= math.floor(size) then
    return nil, "size"
  end
  return { title = title, at = f.at, kind = kind, size = size, note = cleanText(f.note, Events.MAX_NOTE) }
end

-- Neuer Termin. fields: creator, title, at, kind, size, note. Rückgabe: Termin oder nil, grund
function Events.Create(fields, id, now)
  if type(fields) ~= "table" then
    return nil, "invalid"
  end
  local creator = N(fields.creator)
  if not creator then
    return nil, "creator"
  end
  if type(id) ~= "string" or id == "" then
    return nil, "id"
  end
  local f, why = cleanFields(fields)
  if not f then
    return nil, why
  end
  f.id, f.creator, f.cancelled = id, creator, false
  f.rev, f.updatedAt, f.updatedBy = 1, now or 0, creator
  return f
end

function Events.CanEdit(ev, ctx)
  local actor = ctx and N(ctx.actor)
  return actor ~= nil and (same(actor, ev.creator) or ctx.isOfficer == true)
end

-- Bearbeiten oder (changes.cancelled = true) absagen. Rückgabe: neue Tabelle oder nil, grund
function Events.Edit(ev, changes, ctx)
  if not Events.CanEdit(ev, ctx) then
    return nil, "permission"
  end
  local merged = copy(ev)
  for k, v in pairs(changes or {}) do
    if k ~= "title" and k ~= "at" and k ~= "kind" and k ~= "size" and k ~= "note" and k ~= "cancelled" then
      return nil, "field"
    end
    merged[k] = v
  end
  local f, why = cleanFields(merged)
  if not f then
    return nil, why
  end
  local out = copy(ev)
  for k, v in pairs(f) do out[k] = v end
  out.cancelled = merged.cancelled == true
  out.rev = (ev.rev or 0) + 1
  out.updatedAt = ctx.now or ev.updatedAt
  out.updatedBy = N(ctx.actor)
  return out
end

-- Empfangenen Termin prüfen. isOfficer(name) optional.
function Events.ValidateRemote(ev, isOfficer)
  if type(ev) ~= "table" or type(ev.id) ~= "string" or not N(ev.creator) then
    return false, "id"
  end
  local prefix = ev.id:match("^(.*)#%d+$")
  if not prefix or not same(prefix, ev.creator) then
    return false, "id"
  end
  if type(ev.rev) ~= "number" or ev.rev < 1 then
    return false, "rev"
  end
  if not cleanFields(ev) then
    return false, "fields"
  end
  local by = ev.updatedBy
  if by ~= nil and not same(by, ev.creator) and not (isOfficer and isOfficer(by)) then
    return false, "author"
  end
  return true
end

local function wins(a, b, ta, tb, na, nb)
  if not b then
    return true
  end
  if (a.rev or 0) ~= (b.rev or 0) then
    return (a.rev or 0) > (b.rev or 0)
  end
  if (ta or 0) ~= (tb or 0) then
    return (ta or 0) > (tb or 0)
  end
  return GH.Names.Less(na or "", nb or "")
end

-- Termin übernehmen, wenn gültig und neuer. Rückgabe: true wenn übernommen
function Events.Merge(events, incoming, isOfficer)
  if not Events.ValidateRemote(incoming, isOfficer) then
    return false
  end
  local cur = events[incoming.id]
  if cur and not wins(incoming, cur, incoming.updatedAt, cur.updatedAt, incoming.updatedBy, cur.updatedBy) then
    return false
  end
  local clean = copy(incoming)
  local f = cleanFields(incoming)
  for k, v in pairs(f) do clean[k] = v end
  clean.cancelled = incoming.cancelled == true
  events[incoming.id] = clean
  return true
end

----------------------------------------------------------------------
-- Anmeldungen
----------------------------------------------------------------------

function Events.ValidSignup(rec)
  return type(rec) == "table" and STATUS_SET[rec.s] == true and (rec.r == nil or ROLE_SET[rec.r] == true)
    and type(rec.rev) == "number" and rec.rev >= 1
end

-- Eigene Anmeldung setzen. Rückgabe: neuer Datensatz oder nil, grund
function Events.SetSignup(signups, eventId, char, status, role, now)
  if not STATUS_SET[status] then
    return nil, "status"
  end
  if role ~= nil and not ROLE_SET[role] then
    return nil, "role"
  end
  local name = N(char)
  if not name or type(eventId) ~= "string" then
    return nil, "id"
  end
  signups[eventId] = signups[eventId] or {}
  local cur = signups[eventId][name]
  local rec = { s = status, r = role, rev = (cur and cur.rev or 0) + 1, at = now or 0 }
  signups[eventId][name] = rec
  return rec
end

-- Fremde Anmeldung übernehmen, wenn gültig und neuer. Rückgabe: true wenn übernommen
function Events.MergeSignup(signups, eventId, char, rec)
  local name = N(char)
  if not name or type(eventId) ~= "string" or not Events.ValidSignup(rec) then
    return false
  end
  signups[eventId] = signups[eventId] or {}
  local cur = signups[eventId][name]
  if cur and not wins(rec, cur, rec.at, cur.at, name, name) then
    return false
  end
  signups[eventId][name] = { s = rec.s, r = rec.r, rev = rec.rev, at = tonumber(rec.at) or 0 }
  return true
end

-- Zusammenfassung: { yes = { tank = {...}, heal = {...}, dps = {...}, none = {...} }, maybe = {...}, no = {...},
--                    counts = { yes = n, maybe = n, no = n, tank = n, heal = n, dps = n } }
function Events.Roster(list)
  local out = { yes = { tank = {}, heal = {}, dps = {}, none = {} }, maybe = {}, no = {},
    counts = { yes = 0, maybe = 0, no = 0, tank = 0, heal = 0, dps = 0 } }
  local names = {}
  for name in pairs(list or {}) do names[#names + 1] = name end
  table.sort(names, function(a, b) return GH.Names.Less(a, b) end)
  for _, name in ipairs(names) do
    local rec = list[name]
    if rec.s == "yes" then
      local bucket = out.yes[rec.r or "none"]
      bucket[#bucket + 1] = name
      if rec.r then out.counts[rec.r] = out.counts[rec.r] + 1 end
    else
      out[rec.s][#out[rec.s] + 1] = name
    end
    out.counts[rec.s] = out.counts[rec.s] + 1
  end
  return out
end

----------------------------------------------------------------------
-- Listen, Abgleich, Aufräumen
----------------------------------------------------------------------

-- Termine ab (now - KEEP_AFTER), nach Zeit sortiert; abgesagte nur mit includeCancelled
function Events.Upcoming(events, now, includeCancelled)
  local list = {}
  for _, ev in pairs(events or {}) do
    if ev.at >= (now or 0) - Events.KEEP_AFTER and (includeCancelled or not ev.cancelled) then
      list[#list + 1] = ev
    end
  end
  table.sort(list, function(a, b)
    if a.at ~= b.at then return a.at < b.at end
    return a.id < b.id
  end)
  return list
end

-- Abgleichsstände: Termine { [id] = rev } und Anmeldungen { [id .. "|" .. Name] = rev }
function Events.Digest(events, signups, now)
  local evs, sus = {}, {}
  for id, ev in pairs(events or {}) do
    if ev.at >= (now or 0) - Events.KEEP_AFTER then
      evs[id] = ev.rev
      for name, rec in pairs(signups and signups[id] or {}) do
        sus[id .. "|" .. name] = rec.rev
      end
    end
  end
  return evs, sus
end

-- Termine lange nach ihrem Datum löschen (mit Anmeldungen). Rückgabe: Anzahl
function Events.Prune(events, signups, now)
  local n = 0
  for id, ev in pairs(events or {}) do
    if ev.at < (now or 0) - Events.PRUNE_AFTER then
      events[id] = nil
      if signups then signups[id] = nil end
      n = n + 1
    end
  end
  for id in pairs(signups or {}) do
    if not events[id] then
      local stale = true
      for _, rec in pairs(signups[id]) do
        if (rec.at or 0) >= (now or 0) - Events.PRUNE_AFTER then stale = false end
      end
      if stale then signups[id] = nil end
    end
  end
  return n
end

-- Datum "TT.MM.JJJJ" (Jahr optional) und Uhrzeit "HH:MM" in Sekunden umrechnen.
-- toTime(tbl) = Lua time({year, month, day, hour, min}); nowTable = date("*t") für das Standardjahr;
-- toTable(t) = date("*t", t) (optional) erkennt ungültige Tage wie den 31.02.
function Events.ParseDateTime(dateStr, timeStr, toTime, nowTable, toTable)
  local d, m, y = tostring(dateStr or ""):match("^%s*(%d%d?)%.(%d%d?)%.?(%d*)%s*$")
  local hh, mm = tostring(timeStr or ""):match("^%s*(%d%d?)[:%.](%d%d)%s*$")
  d, m, hh, mm = tonumber(d), tonumber(m), tonumber(hh), tonumber(mm)
  if not (d and m and hh and mm) or d < 1 or d > 31 or m < 1 or m > 12 or hh > 23 or mm > 59 then
    return nil
  end
  y = tonumber(y)
  if y and y < 100 then y = 2000 + y end
  y = y or (nowTable and nowTable.year)
  if not y then
    return nil
  end
  local t = toTime({ year = y, month = m, day = d, hour = hh, min = mm, sec = 0 })
  -- ungültige Tage (31.02.) rollen in den Folgemonat: ablehnen
  if t and toTable then
    local back = toTable(t)
    if back.day ~= d or back.month ~= m then
      return nil
    end
  end
  return t
end

return Events
