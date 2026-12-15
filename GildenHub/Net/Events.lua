-- GildenHub – Net/Events.lua
-- Terminplaner-Dienst: verbindet Model/Events.lua mit DB, Sync und Oberfläche.
-- Datensatz-Arten im Sync: "E" (Termin, Nachricht EVENT) und "S" (Anmeldung, Nachricht SIGNUP).
local _, GH = ...
local L = GH.L

local Service = {}
GH.EventService = Service

local E = GH.Events

local function now()
  return type(GetServerTime) == "function" and GetServerTime() or time()
end

local function db()
  GH.db.events = GH.db.events or {}
  GH.db.signups = GH.db.signups or {}
  return GH.db.events, GH.db.signups
end

local function me()
  return GH.OrderService.Me()
end

local function isOfficer(name)
  return GH.OrderService.IsOfficer(name)
end

local function refresh()
  if GH.UI and GH.UI.Refresh then
    GH.UI.Refresh()
  end
end

local function broadcast(prefix, id)
  if GH.Net and GH.Net.engine and type(IsInGuild) == "function" and IsInGuild() then
    GH.Net.engine:SendRecord(prefix, id)
  end
end

function Service.Context()
  local actor = me()
  return { actor = actor, now = now(), isOfficer = actor and isOfficer(actor) or false }
end

function Service.NextId(creator)
  local events = db()
  local max = 0
  local prefix = creator .. "#"
  for id in pairs(events) do
    if id:sub(1, #prefix) == prefix then
      local n = tonumber(id:sub(#prefix + 1))
      if n and n > max then max = n end
    end
  end
  return E.MakeId(creator, max + 1)
end

-- fields: title, at, kind, size, note
function Service.Create(fields)
  local actor = me()
  if not actor then
    return nil, "actor"
  end
  local f = {}
  for k, v in pairs(fields) do f[k] = v end
  f.creator = actor
  local ev, why = E.Create(f, Service.NextId(actor), now())
  if not ev then
    return nil, why
  end
  local events = db()
  events[ev.id] = ev
  broadcast("E", ev.id)
  refresh()
  return ev
end

function Service.Edit(id, changes)
  local events = db()
  local ev = events[id]
  if not ev then
    return nil, "unknown"
  end
  local n, why = E.Edit(ev, changes, Service.Context())
  if not n then
    return nil, why
  end
  events[id] = n
  broadcast("E", id)
  refresh()
  return n
end

function Service.CanEdit(ev)
  return E.CanEdit(ev, Service.Context())
end

-- Eigene Anmeldung: status "yes"|"maybe"|"no", role "tank"|"heal"|"dps"|nil
function Service.SignUp(id, status, role)
  local actor = me()
  local events, signups = db()
  if not actor then
    return nil, "actor"
  end
  if not events[id] then
    return nil, "unknown"
  end
  local rec, why = E.SetSignup(signups, id, actor, status, role, now())
  if not rec then
    return nil, why
  end
  broadcast("S", id .. "|" .. actor)
  refresh()
  return rec
end

function Service.MySignup(id)
  local _, signups = db()
  local actor = me()
  return actor and signups[id] and signups[id][actor] or nil
end

-- Bevorzugte Rolle: letzte eigene Anmeldung, sonst Schaden
function Service.DefaultRole()
  local _, signups = db()
  local actor = me()
  local best, at = "dps", -1
  for _, list in pairs(signups) do
    local rec = actor and list[actor]
    if rec and rec.r and (rec.at or 0) > at then
      best, at = rec.r, rec.at or 0
    end
  end
  return best
end

----------------------------------------------------------------------
-- Sync: Datensatz-Arten
----------------------------------------------------------------------

function Service.EventKind()
  return {
    msg = "EVENT",
    digest = function(t)
      local evs = E.Digest(db(), nil, t)
      return evs
    end,
    rev = function(id)
      local ev = db()[id]
      return ev and ev.rev
    end,
    payload = function(id)
      local ev = db()[id]
      if ev then return { d = ev }, ev.updatedBy end
    end,
    apply = function(body, from, relay)
      local ev = body.d
      if type(ev) ~= "table" or type(ev.id) ~= "string" or type(ev.updatedBy) ~= "string" then
        return nil
      end
      if not relay and GH.NormalizeName(ev.updatedBy) ~= from then
        return nil
      end
      local events = db()
      local before = events[ev.id]
      local ok = E.Merge(events, ev, isOfficer)
      if ok then
        local cur = events[ev.id]
        if not before and not cur.cancelled then
          GH.Print(L.EVENT_NEW_MSG, cur.title, Service.TimeText(cur.at), cur.creator)
        elseif before and cur.cancelled and not before.cancelled then
          GH.Print(L.EVENT_CANCELLED_MSG, cur.title, Service.TimeText(cur.at))
        end
        refresh()
      end
      return ok, ev.id, tonumber(ev.rev) or 0
    end,
  }
end

function Service.SignupKind()
  return {
    msg = "SIGNUP",
    digest = function(t)
      local events, signups = db()
      local _, sus = E.Digest(events, signups, t)
      return sus
    end,
    rev = function(key)
      local _, signups = db()
      local id, name = key:match("^(.-)|(.+)$")
      local rec = id and signups[id] and signups[id][name]
      return rec and rec.rev
    end,
    payload = function(key)
      local _, signups = db()
      local id, name = key:match("^(.-)|(.+)$")
      local rec = id and signups[id] and signups[id][name]
      if rec then
        return { e = id, c = name, s = rec.s, r = rec.r, v = rec.rev, t = rec.at }, name
      end
    end,
    apply = function(body, from, relay)
      local id, char = body.e, type(body.c) == "string" and GH.NormalizeName(body.c) or nil
      if type(id) ~= "string" or not char then
        return nil
      end
      if not relay and char ~= from then
        return nil
      end
      local _, signups = db()
      local ok = E.MergeSignup(signups, id, char, { s = body.s, r = body.r, rev = tonumber(body.v), at = tonumber(body.t) })
      if ok then refresh() end
      return ok, id .. "|" .. char, tonumber(body.v) or 0
    end,
  }
end

----------------------------------------------------------------------
-- Anzeige-Hilfen, Login-Hinweis, Debug
----------------------------------------------------------------------

function Service.TimeText(at)
  if type(date) ~= "function" then
    return tostring(at)
  end
  local day = tonumber(date("%w", at)) or 0
  local names = {}
  for n in string.gmatch(L.WEEKDAYS, "[^,]+") do names[#names + 1] = n end
  return (names[day + 1] or "") .. " " .. date("%d.%m. %H:%M", at)
end

-- Termine in den nächsten 3 Tagen, zu denen ich mich noch nicht gemeldet habe
function Service.Unanswered(t)
  local events, signups = db()
  local actor = me()
  local out = {}
  t = t or now()
  for _, ev in ipairs(E.Upcoming(events, t)) do
    if ev.at >= t and ev.at <= t + 3 * 86400 and not (actor and signups[ev.id] and signups[ev.id][actor]) then
      out[#out + 1] = ev
    end
  end
  return out
end

function Service.LoginNotice()
  local list = Service.Unanswered()
  for i, ev in ipairs(list) do
    if i > 3 then break end
    GH.Print(L.EVENT_UNANSWERED, ev.title, Service.TimeText(ev.at))
  end
  return #list
end

function Service.OnLogin()
  local events, signups = db()
  E.Prune(events, signups, now())
  if GH.Net and GH.Net.engine then
    GH.Net.engine:AddRecordKind("E", Service.EventKind())
    GH.Net.engine:AddRecordKind("S", Service.SignupKind())
  end
end

function Service.DebugReport()
  local events, signups = db()
  GH.Print(L.EVENTS_DEBUG_HEADER)
  local list = E.Upcoming(events, now(), true)
  for _, ev in ipairs(list) do
    local r = E.Roster(signups[ev.id])
    GH.Print("%s: %s, %s, %s, rev %d von %s%s · ja %d (T%d H%d D%d) vielleicht %d nein %d", ev.id, ev.title,
      Service.TimeText(ev.at), ev.kind, ev.rev, tostring(ev.updatedBy), ev.cancelled and " (abgesagt)" or "",
      r.counts.yes, r.counts.tank, r.counts.heal, r.counts.dps, r.counts.maybe, r.counts.no)
  end
  GH.Print("Gesamt %d Termine", #list)
end

return Service
