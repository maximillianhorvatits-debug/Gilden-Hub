-- GildenHub – Model/Sync.lua
-- Sync-Logik (SPEC F5) ohne WoW-API: entscheidet, was gesendet wird.
-- Net/Sync.lua liefert Senden, Zeitgeber und Zufall und ruft Receive auf.
--
-- Nachrichten (Inhalt, kurze Schlüssel):
--   HELLO { o = Absender, p = Protokoll, v = Addon-Version, r = eigene dataRev,
--           k = { [Name] = dataRev } }          -- was der Absender schon kennt
--   PROF  { o = Absender, c = Charakter, v = Addon-Version des Charakters,
--           r = dataRev, f = { Berufe ... } }   -- Schnappschuss (Store:CharSnapshot)
--   REQ   { o = Absender, c = Charakter }      -- bitte Daten von c schicken
--   ORDER { o = Absender, d = Auftrag, x = 1 bei Weiterleitung }  -- Auftrag angelegt/geändert
--   EVENT / SIGNUP / GBANK                    -- weitere Datensätze (Termine, Anmeldungen, Gildenbank),
--                                                über AddRecordKind angemeldet
--   OSUM  { o = Absender, t = Ziel, d = { [Schlüssel] = rev } }    -- Datensatz-Stände (M7)
--   OREQ  { o = Absender, i = { Schlüssel } }                      -- bitte diese Datensätze schicken
--   Schlüssel = Kürzel .. "|" .. ID, z. B. "O|Anna#3" (Auftrag), "E|Anna#1" (Termin).
--   HELLO trägt zusätzlich oh = Prüfsumme aller Datensatz-Stände (Aufträge: nicht abgeschlossen
--   oder in den letzten ORDER_WINDOW Sekunden geändert; andere Arten bestimmen ihr Fenster selbst).
--
-- Regeln:
--   * Jeder Charakter ist für seine Daten maßgeblich; höhere dataRev gewinnt.
--   * Beim Login schickt jeder HELLO. Wer etwas Neueres kennt als im HELLO steht,
--     schickt es nach einer zufälligen Pause. Sieht man vorher, dass ein anderer
--     es schon geschickt hat, entfällt die eigene Nachricht (keine Flut).
--   * Eigene Daten haben Vorrang (kurze Pause), fremde nur als Weiterleitung für
--     Mitglieder, die gerade offline sind (online: längere Pause, der Besitzer
--     antwortet meist selbst).
--   * Selbstheilung: Kennt ein anderer für mich eine höhere dataRev (z. B. nach
--     gelöschten SavedVariables), hebe ich meine an und sende neu.
--   * Aufträge (M7): Weicht oh im HELLO von meiner Prüfsumme ab, schicke ich nach einer
--     Pause OSUM an den Absender (entfällt, wenn ein anderer schneller war). Der Absender
--     vergleicht: Neueres von sich schickt er als ORDER, Fehlendes fordert er mit OREQ an.
--     Weitergeleitete Aufträge (x = 1) prüft Orders.ValidateRemote; höhere rev gewinnt.

local _, GH = ...
GH = GH or {}

local Sync = {}
Sync.__index = Sync
GH.Sync = Sync

Sync.PROTOCOL = 1
Sync.DELAY_OWN = { 1, 3 }            -- eigene Daten nach HELLO/REQ
Sync.DELAY_PUSH = 5                  -- eigene Daten nach Änderung (Scan)
Sync.DELAY_RELAY_OFFLINE = { 3, 12 } -- Daten eines Offline-Mitglieds weiterleiten
Sync.DELAY_RELAY_ONLINE = { 15, 30 } -- Besitzer ist online, er antwortet meist selbst
Sync.DELAY_REQ = { 2, 6 }
Sync.RESEND_GUARD = 20               -- gleichen Stand nicht öfter als alle n Sekunden
Sync.MAX_KNOWN = 1000
Sync.DELAY_OSUM = { 2, 8 }           -- Auftragsstände an jemanden, der sich meldet
Sync.DELAY_ORDER_OWN = { 0.5, 2 }    -- eigene Aufträge nachliefern
Sync.DELAY_ORDER_RELAY = { 2, 6 }    -- angeforderte Aufträge weiterleiten
Sync.ORDER_WINDOW = 30 * 86400       -- abgeschlossene Aufträge so lange mit abgleichen
Sync.MAX_OREQ = 50

local function nameKey(name)
  return GH.NormalizeName and GH.NormalizeName(name) or name
end

-- opts: store, me (Name oder Funktion), version, send(type, body), schedule(key, delay, fn),
--       cancel(key), random(lo, hi), now(), isOnline(name), onChange(name)
function Sync.New(opts)
  local self = setmetatable({}, Sync)
  self.store = opts.store
  self.meFn = type(opts.me) == "function" and opts.me or function() return opts.me end
  self.version = opts.version or "?"
  self.send = opts.send
  self.schedule = opts.schedule
  self.cancel = opts.cancel
  self.random = opts.random or function(lo) return lo end
  self.now = opts.now or function() return 0 end
  self.isOnline = opts.isOnline or function() return false end
  self.onChange = opts.onChange or function() end
  self.onOrder = opts.onOrder or function() return false end
  self.ordersFn = opts.orders -- function() -> Auftragstabelle (optional)
  self.kinds, self.kindByMsg = {}, {}
  if self.ordersFn then
    self:AddRecordKind("O", self:OrderKind())
  end
  self.lastSent = {} -- [Name] = { rev, time }
  self.stats = { sent = {}, received = {}, applied = 0, ignored = 0, errors = 0 }
  return self
end

function Sync:Me()
  local me = self.meFn()
  return me and nameKey(me) or nil
end

-- Vergleichsform eines Schnappschusses: Berufe nach Skill-Line statt Name, weil andere Clients
-- die Berufe in ihrer Sprache benennen (gleicher Inhalt soll als gleich gelten)
local function canonical(f)
  local out = {}
  for name, p in pairs(f or {}) do
    out[p.l and ("#" .. p.l) or name] = { p.s, p.m, p.r, p.i }
  end
  return out
end
Sync.Canonical = canonical

local function count(t, key)
  t[key] = (t[key] or 0) + 1
end

function Sync:Send(msgType, body)
  count(self.stats.sent, msgType)
  self.send(msgType, body)
end

local function between(self, range)
  return self.random(range[1], range[2])
end

----------------------------------------------------------------------
-- Senden
----------------------------------------------------------------------

----------------------------------------------------------------------
-- Auftragsstände (M7)
----------------------------------------------------------------------

local FINAL = { UEBERGEBEN = true, ABGEBROCHEN = true }

-- { [id] = rev } aller Aufträge im Abgleichsfenster
function Sync.OrderDigest(orders, now)
  local out = {}
  for id, o in pairs(orders or {}) do
    if type(o) == "table" and type(o.rev) == "number" then
      if not FINAL[o.status] or (o.updatedAt or 0) >= (now or 0) - Sync.ORDER_WINDOW then
        out[id] = o.rev
      end
    end
  end
  return out
end

-- Prüfsumme eines Auftragsstands (unabhängig von der Reihenfolge)
function Sync.DigestHash(digest)
  local ids = {}
  for id in pairs(digest) do ids[#ids + 1] = id end
  table.sort(ids)
  local parts = {}
  for i, id in ipairs(ids) do parts[i] = id .. "=" .. digest[id] end
  local s = table.concat(parts, ";")
  return GH.Protocol and GH.Protocol.Checksum(s) or s
end

function Sync:Orders()
  return self.ordersFn and self.ordersFn() or nil
end

-- Datensatz-Art anmelden. kind = {
--   msg = Nachrichtentyp, digest(now) -> { [id] = rev }, rev(id) -> rev|nil,
--   payload(id) -> Nachrichteninhalt (ohne o/x), Bearbeiter
--   apply(body, from, relay) -> ok, id, rev   (prüft selbst Form und Urheber) }
function Sync:AddRecordKind(prefix, kind)
  kind.prefix = prefix
  self.kinds[prefix] = kind
  self.kindByMsg[kind.msg] = kind
end

-- Aufträge als Datensatz-Art
function Sync:OrderKind()
  local sync = self
  return {
    msg = "ORDER",
    digest = function(now) return Sync.OrderDigest(sync:Orders(), now) end,
    rev = function(id)
      local o = (sync:Orders() or {})[id]
      return o and o.rev
    end,
    payload = function(id)
      local o = (sync:Orders() or {})[id]
      if o then return { d = o }, o.updatedBy end
    end,
    apply = function(body, from, relay)
      local order = body.d
      if type(order) ~= "table" or type(order.updatedBy) ~= "string" or type(order.id) ~= "string" then
        return nil
      end
      if not relay and nameKey(order.updatedBy) ~= from then
        return nil
      end
      return sync.onOrder(order, from) and true or false, order.id, tonumber(order.rev) or 0
    end,
  }
end

-- Alle Stände: { ["O|id"] = rev, ["E|id"] = rev, ... }
function Sync:Digest()
  local out, t = {}, self.now()
  for prefix, kind in pairs(self.kinds) do
    for id, rev in pairs(kind.digest(t) or {}) do
      out[prefix .. "|" .. id] = rev
    end
  end
  return out
end

function Sync:OrderHash()
  if next(self.kinds) == nil then
    return nil
  end
  return Sync.DigestHash(self:Digest())
end

local function splitKey(key)
  if type(key) ~= "string" then return nil end
  return key:match("^(%a)|(.+)$")
end
Sync.SplitKey = splitKey

-- Datensatz nach Pause senden (auch Weiterleitung); entfällt, wenn ihn vorher jemand anderes schickt
function Sync:ScheduleRecord(key, range)
  local prefix, id = splitKey(key)
  local kind = prefix and self.kinds[prefix]
  if not kind then
    return false
  end
  self.schedule("rec:" .. key, between(self, range), function()
    local body, author = kind.payload(id)
    if body then
      local me = self:Me()
      body.o = me
      body.x = not (author and nameKey(author) == me) and 1 or nil
      self:Send(kind.msg, body)
    end
  end)
  return true
end

-- Abwärtskompatibel (Tests, Net): Auftrag nach Pause senden
function Sync:ScheduleOrder(id, range)
  return self:ScheduleRecord("O|" .. id, range)
end

-- Eigenen Datensatz sofort senden (nach eigener Änderung)
function Sync:SendRecord(prefix, id)
  local kind = self.kinds[prefix]
  local me = self:Me()
  if not (kind and me) then
    return false
  end
  local body = kind.payload(id)
  if not body then
    return false
  end
  body.o = me
  self:Send(kind.msg, body)
  return true
end

function Sync:Hello()
  local me = self:Me()
  if not me then
    return false
  end
  local c = self.store:EnsureChar(me)
  c.hasAddon = true
  c.addonVersion = self.version
  self:Send("HELLO", {
    o = me, p = Sync.PROTOCOL, v = self.version, r = c.dataRev or 0, k = self.store:KnownRevs(),
    oh = self:OrderHash(),
  })
  return true
end

-- Schnappschuss eines Charakters senden (sofort). Rückgabe: true wenn gesendet
function Sync:SendChar(name)
  local me = self:Me()
  local snap = self.store:CharSnapshot(name)
  if not (me and snap) then
    return false
  end
  local last = self.lastSent[name]
  local t = self.now()
  if last and last.rev == snap.r and t - last.time < Sync.RESEND_GUARD then
    return false
  end
  self.lastSent[name] = { rev = snap.r, time = t }
  local c = self.store:GetChar(name)
  self:Send("PROF", { o = me, c = name, v = c and c.addonVersion, r = snap.r, f = snap.f })
  return true
end

-- Charakter nach Pause senden; ein schon geplanter Versand bleibt (früherer Termin gewinnt)
function Sync:ScheduleChar(name, delay)
  self.schedule("prof:" .. name, delay, function()
    self:SendChar(name)
  end)
end

-- Eigene Daten haben sich geändert (Scan)
function Sync:OwnChanged()
  local me = self:Me()
  if me then
    self:ScheduleChar(me, Sync.DELAY_PUSH)
  end
end

----------------------------------------------------------------------
-- Empfangen
----------------------------------------------------------------------

function Sync:Receive(msgType, body)
  count(self.stats.received, msgType)
  if type(body) ~= "table" or type(body.o) ~= "string" then
    self.stats.errors = self.stats.errors + 1
    return false
  end
  local from = nameKey(body.o)
  local me = self:Me()
  if not from or from == me then
    return false -- eigenes Echo
  end
  if msgType == "HELLO" then
    return self:OnHello(from, body)
  elseif msgType == "PROF" then
    return self:OnProf(from, body)
  elseif msgType == "REQ" then
    return self:OnReq(from, body)
  elseif self.kindByMsg[msgType] then
    return self:OnRecord(self.kindByMsg[msgType], from, body)
  elseif msgType == "OSUM" then
    return self:OnOsum(from, body)
  elseif msgType == "OREQ" then
    return self:OnOreq(from, body)
  end
  return false
end

function Sync:OnHello(from, body)
  local me = self:Me()
  local store = self.store
  local c = store:EnsureChar(from)
  if not c then
    return false
  end
  if type(body.v) == "string" then
    c.addonVersion = body.v:sub(1, 20)
  end
  local theirRev = tonumber(body.r) or 0
  -- Absender hat Neueres als ich: anfordern (falls er es nicht ohnehin schickt)
  if not c.hasAddon or theirRev > (c.dataRev or 0) then
    self.schedule("req:" .. from, between(self, Sync.DELAY_REQ), function()
      local now = store:GetChar(from)
      if not now or not now.hasAddon or (now.dataRev or 0) < theirRev then
        self:Send("REQ", { o = me, c = from })
      end
    end)
  end
  c.hasAddon = true

  local known = type(body.k) == "table" and body.k or {}
  local mine = store:KnownRevs()
  -- Selbstheilung
  local theirsOfMe = tonumber(known[me])
  if me and theirsOfMe and theirsOfMe > (mine[me] or 0) then
    mine[me] = store:BumpOwnRev(me, theirsOfMe)
  end
  -- Alles, was der Absender nicht oder älter kennt, nachliefern
  local n = 0
  for name, rev in pairs(mine) do
    if rev > 0 then
      -- Für den Absender selbst zählt seine eigene Revision: ist sie kleiner als unsere
      -- Kopie, hat er seine Daten verloren; er hebt dann seine Revision an (Selbstheilung).
      local theirs = name == from and theirRev or tonumber(known[name]) or -1
      if theirs < rev then
        n = n + 1
        local delay
        if name == me then
          delay = between(self, Sync.DELAY_OWN)
        elseif self.isOnline(name) and name ~= from then
          delay = between(self, Sync.DELAY_RELAY_ONLINE)
        else
          delay = between(self, Sync.DELAY_RELAY_OFFLINE)
        end
        self:ScheduleChar(name, delay)
      end
    end
  end
  -- Aufträge: andere Prüfsumme -> meine Stände an den Absender (einer reicht)
  local mineHash = self:OrderHash()
  if mineHash and type(body.oh) == "string" and body.oh ~= mineHash then
    self.schedule("osum:" .. from, between(self, Sync.DELAY_OSUM), function()
      self:Send("OSUM", { o = me, t = from, d = self:Digest() })
    end)
  end
  self.onChange(from)
  return true, n
end

function Sync:OnProf(_, body)
  local me = self:Me()
  local name = type(body.c) == "string" and nameKey(body.c) or nil
  if not name then
    self.stats.errors = self.stats.errors + 1
    return false
  end
  local rev = tonumber(body.r) or 0
  local store = self.store
  if name == me then
    -- Jemand verbreitet meine Daten: ist sein Stand gleich neu oder neuer, aber anders, korrigieren
    local snap = store:CharSnapshot(me)
    local mine = snap and snap.r or 0
    local differs = rev > mine
    if rev == mine and snap and GH.Protocol then
      local clean = GH.Store.CleanSnapshot(body)
      differs = not clean or GH.Protocol.Serialize(canonical(clean.f)) ~= GH.Protocol.Serialize(canonical(snap.f))
    end
    if differs then
      store:BumpOwnRev(me, rev)
      self.lastSent[me] = nil
      self:ScheduleChar(me, between(self, Sync.DELAY_OWN))
    elseif rev >= mine then
      self.cancel("prof:" .. me) -- jemand hat meinen aktuellen Stand schon verteilt
    end
    return false
  end
  local ok, why = store:ApplyRemoteChar(name, body, { version = body.v })
  -- Hat jemand diesen (oder einen neueren) Stand verteilt, muss ich es nicht mehr
  local c = store:GetChar(name)
  if c and rev >= (c.dataRev or 0) then
    self.cancel("prof:" .. name)
    self.cancel("req:" .. name)
    self.lastSent[name] = { rev = rev, time = self.now() }
  end
  if ok then
    self.stats.applied = self.stats.applied + 1
    self.onChange(name, body)
  else
    self.stats.ignored = self.stats.ignored + 1
    if why ~= "old" then
      self.stats.errors = self.stats.errors + 1
    end
  end
  return ok, why
end

-- Auftrag senden (nach eigener Änderung)
function Sync:SendOrder(order)
  local me = self:Me()
  if me and type(order) == "table" then
    self:Send("ORDER", { o = me, d = order })
    return true
  end
  return false
end

-- Datensatz empfangen. Direkt darf ihn nur senden, wer ihn zuletzt geändert hat (prüft kind.apply);
-- Weiterleitungen (x = 1) prüft die Art selbst (z. B. Orders.ValidateRemote).
function Sync:OnRecord(kind, from, body)
  local ok, id, rev = kind.apply(body, from, body.x ~= nil)
  if ok == nil then
    self.stats.errors = self.stats.errors + 1
    return false
  end
  -- Hat jemand diesen Stand (oder einen neueren) verteilt, muss ich es nicht mehr
  if id then
    local mine = kind.rev(id)
    if not mine or (rev or 0) >= mine then
      self.cancel("rec:" .. kind.prefix .. "|" .. id)
    end
  end
  if ok then
    self.stats.applied = self.stats.applied + 1
  else
    self.stats.ignored = self.stats.ignored + 1
  end
  return ok
end

function Sync:OnOrder(from, body)
  return self:OnRecord(self.kinds.O, from, body)
end

-- Stände eines anderen. Gilt mir: vergleichen, Neueres senden, Fehlendes anfordern.
function Sync:OnOsum(_, body)
  local target = type(body.t) == "string" and nameKey(body.t) or nil
  local theirs = type(body.d) == "table" and body.d or nil
  if not target or not theirs then
    self.stats.errors = self.stats.errors + 1
    return false
  end
  self.cancel("osum:" .. target) -- ein anderer hat schon geantwortet
  local me = self:Me()
  if target ~= me or next(self.kinds) == nil then
    return false
  end
  local mine = self:Digest()
  local want, pushed = {}, 0
  for key, rev in pairs(theirs) do
    local prefix = splitKey(key)
    if prefix and self.kinds[prefix] and type(rev) == "number" and (mine[key] or -1) < rev
        and #want < Sync.MAX_OREQ then
      want[#want + 1] = key
    end
  end
  for key, rev in pairs(mine) do
    local t = tonumber(theirs[key])
    if not t or t < rev then
      pushed = pushed + 1
      self:ScheduleRecord(key, Sync.DELAY_ORDER_OWN)
    end
  end
  if #want > 0 then
    table.sort(want)
    self:Send("OREQ", { o = me, i = want })
  end
  return true, #want, pushed
end

-- Jemand möchte Datensätze: was ich habe, nach Pause weiterleiten
function Sync:OnOreq(_, body)
  if type(body.i) ~= "table" then
    return false
  end
  local n = 0
  for i, key in ipairs(body.i) do
    if i > Sync.MAX_OREQ then break end
    local prefix, id = splitKey(key)
    local kind = prefix and self.kinds[prefix]
    if kind and kind.rev(id) then
      n = n + 1
      self:ScheduleRecord(key, Sync.DELAY_ORDER_RELAY)
    end
  end
  return n > 0, n
end

function Sync:OnReq(_, body)
  local me = self:Me()
  local name = type(body.c) == "string" and nameKey(body.c) or nil
  if not name then
    return false
  end
  -- Ein anderer fragt schon: eigene Anfrage sparen, die Antwort hören alle
  self.cancel("req:" .. name)
  local c = self.store:GetChar(name)
  if not (c and c.hasAddon) then
    return false
  end
  if name == me then
    self.lastSent[me] = nil
    self:ScheduleChar(me, between(self, Sync.DELAY_OWN))
  else
    local delay = self.isOnline(name) and Sync.DELAY_RELAY_ONLINE or Sync.DELAY_RELAY_OFFLINE
    self:ScheduleChar(name, between(self, delay))
  end
  return true
end

return Sync
