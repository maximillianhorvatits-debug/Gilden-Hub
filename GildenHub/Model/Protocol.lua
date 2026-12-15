-- GildenHub – Model/Protocol.lua
-- Nachrichtenformat, Serialisierung und Chunking. Reine Logik.
-- Senden (Queue, Throttle, SendAddonMessage) macht Net/Sync.lua.
--
-- Ebenen:
--   1. Serialize/Deserialize: Lua-Werte <-> String (nur druckbare Zeichen + UTF-8)
--   2. Encode/Decode:         Typ + Inhalt <-> Payload "TYP:<serialisiert>"
--   3. Split/Reassembler:     Payload <-> Frames von höchstens 255 Byte
--
-- Frame-Formate:
--   "1" .. payload                                  (passt in eine Nachricht)
--   "2" .. id .. "," .. i .. "," .. n .. "," .. crc .. ":" .. teil
--        id  = Nachrichtennummer des Absenders (Basis 36)
--        i/n = Teilnummer / Anzahl Teile (Basis 10)
--        crc = Adler-32 der gesamten Payload (8 Hex-Zeichen)

local _, GH = ...
GH = GH or {}

local Protocol = {}
GH.Protocol = Protocol

Protocol.PREFIX = "GILDENHUB" -- max. 16 Zeichen
Protocol.VERSION = 1
Protocol.MAX_FRAME = 255
Protocol.MAX_PARTS = 200 -- Schutz vor Speicherfluten
Protocol.REASSEMBLY_TIMEOUT = 60 -- Sekunden

Protocol.Types = {
  HELLO = true,
  REQ = true,
  PROF = true,
  RECIPES = true,
  ORDER = true,
  ORDER_ACK = true,
  OSUM = true, -- Auftragsstände (M7)
  OREQ = true, -- Datensätze anfordern (M7)
  EVENT = true, -- Termin
  SIGNUP = true, -- Anmeldung zu einem Termin
  GBANK = true, -- Gildenbank-Fach
}

-- ---------------------------------------------------------------------------
-- Prüfsumme (Adler-32, ohne Bit-Operationen, Lua 5.1)
-- ---------------------------------------------------------------------------

function Protocol.Checksum(s)
  local a, b = 1, 0
  for i = 1, #s do
    a = (a + s:byte(i)) % 65521
    b = (b + a) % 65521
  end
  return string.format("%08x", b * 65536 + a)
end

-- ---------------------------------------------------------------------------
-- Serialisierung
-- Token:  T / F            boolean
--         N<zahl>;         number
--         S<text>;         string ("~" escaped)
--         [ werte ]        Array 1..n ohne Lücken
--         { schlüssel wert ... }  sonstige Tabellen
-- Escape: ~~ = ~, ~s = ;, ~p = |, ~@..~_ = Steuerzeichen 0..31
-- ---------------------------------------------------------------------------

local function escape(s)
  return (s:gsub("[%z\1-\31~;|]", function(c)
    if c == "~" then
      return "~~"
    elseif c == ";" then
      return "~s"
    elseif c == "|" then
      return "~p"
    end
    return "~" .. string.char(64 + c:byte()) -- 0..31 -> '@'..'_'
  end))
end

local function unescape(s)
  local bad = false
  local out = s:gsub("~(.)", function(c)
    if c == "~" then
      return "~"
    elseif c == "s" then
      return ";"
    elseif c == "p" then
      return "|"
    end
    local b = c:byte() - 64
    if b >= 0 and b <= 31 then
      return string.char(b)
    end
    bad = true
    return ""
  end)
  if bad or out:find("~$") then
    return nil
  end
  return out
end

local function isArray(t)
  local n = #t
  local count = 0
  for k in pairs(t) do
    if type(k) ~= "number" or k < 1 or k > n or k ~= math.floor(k) then
      return false
    end
    count = count + 1
  end
  return count == n
end

local function formatNumber(n)
  if n ~= n or n == math.huge or n == -math.huge then
    error("cannot serialize non-finite number")
  end
  if n == math.floor(n) and math.abs(n) < 2 ^ 53 then
    return string.format("%d", n)
  end
  return string.format("%.17g", n)
end

local function ser(v, out, depth)
  if depth > 20 then
    error("nesting too deep")
  end
  local t = type(v)
  if t == "boolean" then
    out[#out + 1] = v and "T" or "F"
  elseif t == "number" then
    out[#out + 1] = "N" .. formatNumber(v) .. ";"
  elseif t == "string" then
    out[#out + 1] = "S" .. escape(v) .. ";"
  elseif t == "table" then
    if isArray(v) then
      out[#out + 1] = "["
      for i = 1, #v do
        ser(v[i], out, depth + 1)
      end
      out[#out + 1] = "]"
    else
      -- Schlüssel sortieren, damit gleiche Daten gleiche Strings (und Hashes) ergeben
      local keys = {}
      for k in pairs(v) do
        local kt = type(k)
        if kt ~= "string" and kt ~= "number" then
          error("unsupported key type " .. kt)
        end
        keys[#keys + 1] = k
      end
      table.sort(keys, function(a, b)
        local ta, tb = type(a), type(b)
        if ta ~= tb then
          return ta == "number"
        end
        return a < b
      end)
      out[#out + 1] = "{"
      for _, k in ipairs(keys) do
        ser(k, out, depth + 1)
        ser(v[k], out, depth + 1)
      end
      out[#out + 1] = "}"
    end
  else
    error("unsupported type " .. t)
  end
end

-- Gibt string zurück oder nil, fehler
function Protocol.Serialize(v)
  local out = {}
  local ok, err = pcall(ser, v, out, 0)
  if not ok then
    return nil, err
  end
  return table.concat(out)
end

local function deser(s, pos, depth)
  if depth > 20 then
    error("nesting too deep")
  end
  local c = s:sub(pos, pos)
  if c == "T" then
    return true, pos + 1
  elseif c == "F" then
    return false, pos + 1
  elseif c == "N" then
    local e = s:find(";", pos + 1, true)
    if not e then
      error("unterminated number")
    end
    local raw = s:sub(pos + 1, e - 1)
    if not raw:match("^%-?[%d%.eE%+%-]+$") then
      error("bad number")
    end
    local n = tonumber(raw)
    if not n then
      error("bad number")
    end
    return n, e + 1
  elseif c == "S" then
    local e = s:find(";", pos + 1, true)
    if not e then
      error("unterminated string")
    end
    local str = unescape(s:sub(pos + 1, e - 1))
    if not str then
      error("bad escape")
    end
    return str, e + 1
  elseif c == "[" then
    local t, i = {}, 0
    pos = pos + 1
    while s:sub(pos, pos) ~= "]" do
      if pos > #s then
        error("unterminated array")
      end
      local v
      v, pos = deser(s, pos, depth + 1)
      i = i + 1
      t[i] = v
    end
    return t, pos + 1
  elseif c == "{" then
    local t = {}
    pos = pos + 1
    while s:sub(pos, pos) ~= "}" do
      if pos > #s then
        error("unterminated table")
      end
      local k, v
      k, pos = deser(s, pos, depth + 1)
      if type(k) ~= "string" and type(k) ~= "number" then
        error("bad key")
      end
      v, pos = deser(s, pos, depth + 1)
      t[k] = v
    end
    return t, pos + 1
  end
  error("unexpected token at " .. pos)
end

-- Gibt wert zurück oder nil, fehler. Wirft nie (Eingaben kommen von anderen Spielern).
function Protocol.Deserialize(s)
  if type(s) ~= "string" or s == "" then
    return nil, "empty"
  end
  local ok, v, pos = pcall(deser, s, 1, 0)
  if not ok then
    return nil, v
  end
  if pos ~= #s + 1 then
    return nil, "trailing data"
  end
  return v
end

-- ---------------------------------------------------------------------------
-- Nachrichten
-- ---------------------------------------------------------------------------

function Protocol.Encode(msgType, body)
  if type(msgType) ~= "string" or not msgType:match("^[A-Z_]+$") then
    return nil, "type"
  end
  local s, err = Protocol.Serialize(body == nil and {} or body)
  if not s then
    return nil, err
  end
  return msgType .. ":" .. s
end

-- Rückgabe: typ, inhalt, bekannt  oder  nil, fehler
-- Unbekannte Typen (neuere Clients) werden mit bekannt=false geliefert,
-- damit der Aufrufer sie sauber ignorieren kann.
function Protocol.Decode(payload)
  if type(payload) ~= "string" then
    return nil, "payload"
  end
  local msgType, rest = payload:match("^([A-Z_]+):(.*)$")
  if not msgType then
    return nil, "format"
  end
  if not Protocol.Types[msgType] then
    return msgType, nil, false
  end
  local body, err = Protocol.Deserialize(rest)
  if body == nil then
    return nil, err
  end
  return msgType, body, true
end

-- Bequeme Konstruktoren für die Nachrichtentypen aus SPEC F5.
function Protocol.Hello(addonVersion, dataHash, ordersHash)
  return Protocol.Encode("HELLO", { p = Protocol.VERSION, v = addonVersion, d = dataHash, o = ordersHash })
end

-- ---------------------------------------------------------------------------
-- Chunking
-- ---------------------------------------------------------------------------

local function toBase36(n)
  local digits = "0123456789abcdefghijklmnopqrstuvwxyz"
  if n == 0 then
    return "0"
  end
  local s = ""
  while n > 0 do
    local d = n % 36
    s = digits:sub(d + 1, d + 1) .. s
    n = (n - d) / 36
  end
  return s
end
Protocol.ToBase36 = toBase36

local function isContinuation(byte)
  return byte and byte >= 128 and byte < 192
end

-- Zerlegt payload in Frames <= maxFrame Byte. msgId: ganze Zahl >= 0, vom
-- Absender hochgezählt. UTF-8-Zeichen werden nie zerschnitten.
-- Rückgabe: Liste von Frames oder nil, fehler
function Protocol.Split(payload, msgId, maxFrame)
  maxFrame = maxFrame or Protocol.MAX_FRAME
  if type(payload) ~= "string" then
    return nil, "payload"
  end
  if #payload + 1 <= maxFrame then
    return { "1" .. payload }
  end
  local id = toBase36(msgId or 0)
  local crc = Protocol.Checksum(payload)
  -- Die Headerlänge hängt von der Stellenzahl der Teileanzahl ab:
  -- mit 1, 2, 3 Stellen versuchen, bis die Teile hineinpassen.
  for digits = 1, 3 do
    local header = #("2" .. id .. "," .. crc .. ":") + 2 * digits + 2
    local room = maxFrame - header
    if room < 8 then
      return nil, "frame too small"
    end
    local parts, pos = {}, 1
    while pos <= #payload do
      local e = math.min(pos + room - 1, #payload)
      -- nicht mitten in einem UTF-8-Zeichen schneiden
      while e < #payload and e > pos and isContinuation(payload:byte(e + 1)) do
        e = e - 1
      end
      parts[#parts + 1] = payload:sub(pos, e)
      pos = e + 1
    end
    local n = #parts
    if n > Protocol.MAX_PARTS then
      return nil, "too large"
    end
    if #tostring(n) <= digits then
      local frames = {}
      for i, part in ipairs(parts) do
        frames[i] = "2" .. id .. "," .. i .. "," .. n .. "," .. crc .. ":" .. part
      end
      return frames
    end
  end
  return nil, "too large"
end

-- Wiederzusammensetzung beim Empfänger.
local Reassembler = {}
Reassembler.__index = Reassembler
Protocol.Reassembler = Reassembler

function Reassembler.New(timeout)
  return setmetatable({ pending = {}, timeout = timeout or Protocol.REASSEMBLY_TIMEOUT, errors = 0 }, Reassembler)
end

-- Verarbeitet einen Frame. Gibt die vollständige Payload zurück, sobald alle
-- Teile da sind, sonst nil (und bei Fehlern nil, grund).
function Reassembler:Receive(sender, frame, now)
  now = now or 0
  if type(frame) ~= "string" or frame == "" then
    self.errors = self.errors + 1
    return nil, "empty"
  end
  local kind = frame:sub(1, 1)
  if kind == "1" then
    return frame:sub(2)
  end
  if kind ~= "2" then
    self.errors = self.errors + 1
    return nil, "kind"
  end
  local id, i, n, crc, data = frame:match("^2([0-9a-z]+),(%d+),(%d+),(%x%x%x%x%x%x%x%x):(.*)$")
  i, n = tonumber(i), tonumber(n)
  if not id or not i or not n or n < 1 or i < 1 or i > n or n > Protocol.MAX_PARTS then
    self.errors = self.errors + 1
    return nil, "header"
  end
  local key = tostring(GH.NormalizeName(sender) or sender) .. "\0" .. id
  local entry = self.pending[key]
  if entry and (entry.n ~= n or entry.crc ~= crc) then
    -- gleiche ID, andere Nachricht (Absender hat neu gestartet): neu beginnen
    entry = nil
  end
  if not entry then
    entry = { n = n, crc = crc, parts = {}, have = 0 }
    self.pending[key] = entry
  end
  entry.last = now
  if not entry.parts[i] then
    entry.parts[i] = data
    entry.have = entry.have + 1
  end
  if entry.have < n then
    return nil
  end
  self.pending[key] = nil
  local payload = table.concat(entry.parts, "", 1, n)
  if Protocol.Checksum(payload) ~= crc then
    self.errors = self.errors + 1
    return nil, "checksum"
  end
  return payload
end

-- Unvollständige Nachrichten verwerfen, deren letzter Teil zu alt ist.
-- Gibt die Anzahl verworfener Nachrichten zurück.
function Reassembler:Purge(now)
  local dropped = 0
  for key, entry in pairs(self.pending) do
    if now - (entry.last or 0) > self.timeout then
      self.pending[key] = nil
      dropped = dropped + 1
    end
  end
  return dropped
end

function Reassembler:PendingCount()
  local c = 0
  for _ in pairs(self.pending) do
    c = c + 1
  end
  return c
end

return Protocol
