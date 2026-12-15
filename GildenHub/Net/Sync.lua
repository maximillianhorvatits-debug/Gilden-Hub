-- GildenHub – Net/Sync.lua
-- Dünne Schicht über C_ChatInfo: Präfix registrieren, Nachrichten in Frames zerlegen,
-- gedrosselt über GUILD senden, empfangen, zusammensetzen und an Model/Sync.lua geben.
--
-- APIs (warcraft.wiki.gg, Forever 1.60.1):
--   C_ChatInfo.RegisterAddonMessagePrefix(prefix)
--   C_ChatInfo.SendAddonMessage(prefix, msg, "GUILD") -> Enum.SendAddonMessageResult
--     (0 Success, 3 AddonMessageThrottle, 8 ChannelThrottle, 10 NotInGuild, 11 AddOnMessageLockdown)
--   Drosselung je Präfix: 10 Nachrichten Guthaben, +1 pro Sekunde
--   C_ChatInfo.InChatMessagingLockdown() (12.0): währenddessen nichts senden
--   CHAT_MSG_ADDON: prefix, text, channel, sender, ...
local _, GH = ...
local L = GH.L

local Net = {}
GH.Net = Net

local P = GH.Protocol

Net.TICK = 0.25
Net.BUCKET_MAX = 8          -- etwas unter dem Server-Guthaben von 10
Net.BUCKET_RATE = 1         -- Nachrichten pro Sekunde
Net.HELLO_DELAY = 8         -- nach dem Login, damit Gildenliste und Berufe gelesen sind
Net.BACKOFF = 2             -- Sekunden Pause nach Drosselung

local queue = {}
local tokens = Net.BUCKET_MAX
local lastRefill
local pausedUntil = 0
local msgId = (type(GetServerTime) == "function" and GetServerTime() or 0) % 100000
local timers = {}
local reassembler
local stats = { framesSent = 0, framesReceived = 0, throttled = 0, lockdown = 0, dropped = 0, lastResult = nil }
Net.stats = stats
local recentLog = {}

local function clock()
  return type(GetTime) == "function" and GetTime() or 0
end

local function serverNow()
  return type(GetServerTime) == "function" and GetServerTime() or time()
end

local function log(fmt, ...)
  local stamp = type(date) == "function" and date("%H:%M:%S") or ""
  local line = stamp .. " " .. string.format(fmt, ...)
  recentLog[#recentLog + 1] = line
  if #recentLog > 15 then
    table.remove(recentLog, 1)
  end
end
Net.Log = log

local function chat(name)
  return C_ChatInfo and type(C_ChatInfo[name]) == "function" and C_ChatInfo[name] or nil
end

function Net.Available()
  return chat("SendAddonMessage") ~= nil and chat("RegisterAddonMessagePrefix") ~= nil
end

local function inGuild()
  return type(IsInGuild) == "function" and IsInGuild()
end

local function lockedDown()
  local fn = chat("InChatMessagingLockdown")
  return fn and fn() or false
end

----------------------------------------------------------------------
-- Zeitgeber mit Schlüssel (für Model/Sync: schedule/cancel)
----------------------------------------------------------------------

local function after(delay, fn)
  if C_Timer and type(C_Timer.After) == "function" then
    C_Timer.After(delay, fn)
  end
end

local function schedule(key, delay, fn)
  local due = clock() + delay
  local t = timers[key]
  if t and t.due <= due then
    return -- früherer Termin bleibt
  end
  local token = {}
  timers[key] = { due = due, token = token }
  after(delay, function()
    local cur = timers[key]
    if cur and cur.token == token then
      timers[key] = nil
      fn()
    end
  end)
end

local function cancel(key)
  timers[key] = nil
end

function Net.PendingTimers()
  local n = 0
  for _ in pairs(timers) do n = n + 1 end
  return n
end

----------------------------------------------------------------------
-- Ausgehende Warteschlange mit Drosselung
----------------------------------------------------------------------

local function refill()
  local t = clock()
  if lastRefill then
    tokens = math.min(Net.BUCKET_MAX, tokens + (t - lastRefill) * Net.BUCKET_RATE)
  end
  lastRefill = t
end

local ticking = false
local function tick()
  if #queue == 0 then
    return
  end
  refill()
  local t = clock()
  if t >= pausedUntil and tokens >= 1 then
    if not inGuild() then
      stats.dropped = stats.dropped + #queue
      queue = {}
      return
    end
    if lockedDown() then
      stats.lockdown = stats.lockdown + 1
      pausedUntil = t + Net.BACKOFF
    else
      local frame = table.remove(queue, 1)
      local result = chat("SendAddonMessage")(P.PREFIX, frame, "GUILD")
      stats.lastResult = result
      if result == nil or result == true or result == 0 then
        tokens = tokens - 1
        stats.framesSent = stats.framesSent + 1
      elseif result == 3 or result == 8 or result == 11 then
        -- gedrosselt oder gesperrt: später nochmal
        table.insert(queue, 1, frame)
        tokens = 0
        pausedUntil = t + Net.BACKOFF
        if result == 11 then
          stats.lockdown = stats.lockdown + 1
        else
          stats.throttled = stats.throttled + 1
        end
      else
        stats.dropped = stats.dropped + 1
        log("Senden fehlgeschlagen (Code %s)", tostring(result))
        if result == 10 then
          stats.dropped = stats.dropped + #queue
          queue = {}
        end
      end
    end
  end
end

-- Ein Ticker arbeitet die Warteschlange ab, solange sie nicht leer ist
local ticker
local function kick()
  if ticker or ticking then
    return
  end
  if C_Timer and type(C_Timer.NewTicker) == "function" then
    ticker = C_Timer.NewTicker(Net.TICK, function()
      tick()
      if #queue == 0 and ticker then
        ticker:Cancel()
        ticker = nil
      end
    end)
  else
    -- ohne Ticker (Testumgebung): sofort so viel senden, wie das Guthaben erlaubt
    ticking = true
    local before
    repeat
      before = #queue
      tick()
    until #queue == 0 or #queue == before
    ticking = false
  end
end

-- Nachricht codieren, zerlegen und einreihen
function Net.Send(msgType, body)
  if not Net.Available() or not inGuild() then
    return false
  end
  local payload, err = P.Encode(msgType, body)
  if not payload then
    log("Codieren fehlgeschlagen: %s", tostring(err))
    return false
  end
  msgId = msgId + 1
  local frames, serr = P.Split(payload, msgId)
  if not frames then
    log("Zerlegen fehlgeschlagen: %s", tostring(serr))
    return false
  end
  for _, f in ipairs(frames) do
    queue[#queue + 1] = f
  end
  log("-> %s (%d Byte, %d Teile)", msgType, #payload, #frames)
  kick()
  return true
end

function Net.QueueLength()
  return #queue
end

----------------------------------------------------------------------
-- Empfang
----------------------------------------------------------------------

local function onAddonMessage(_, prefix, text, channel, sender)
  if prefix ~= P.PREFIX or channel ~= "GUILD" then
    return
  end
  stats.framesReceived = stats.framesReceived + 1
  stats.lastSender = sender
  reassembler:Purge(serverNow()) -- unvollständige alte Nachrichten verwerfen
  local payload, err = reassembler:Receive(sender or "?", text, serverNow())
  if not payload then
    if err then
      log("Frame von %s verworfen: %s", tostring(sender), err)
    end
    return
  end
  local msgType, body, known = P.Decode(payload)
  if not msgType then
    log("Nachricht von %s unlesbar: %s", tostring(sender), tostring(body))
    return
  end
  if not known then
    return -- neuerer Client, unbekannter Typ: still ignorieren
  end
  local who = type(body) == "table" and body.o or "?"
  log("<- %s von %s%s", msgType, tostring(who), body and body.c and (" über " .. tostring(body.c)) or "")
  local ok, res = pcall(Net.engine.Receive, Net.engine, msgType, body)
  if not ok then
    log("Fehler bei %s: %s", msgType, tostring(res))
  end
end

----------------------------------------------------------------------
-- Start
----------------------------------------------------------------------

local function isOnline(name)
  local c = GH.store and GH.store:GetChar(name)
  return c and c.online or false
end

local refreshPending = false
local function onChange(name, body)
  if body and body.w and GH.Tooltip and GH.Tooltip.Invalidate then
    GH.Tooltip.Invalidate() -- Wunschliste eines anderen geändert
  end
  -- Rezeptnamen und Gegenstände fremder Rezepte nachladen, Ansicht auffrischen
  if body and type(body.f) == "table" and GH.Professions and GH.Professions.CacheRemoteRecipes then
    for profName, p in pairs(body.f) do
      if type(p) == "table" and type(p.i) == "table" then
        GH.Professions.CacheRemoteRecipes(profName, GH.Store.CleanIds(p.i))
      end
    end
  end
  if name and body then
    -- Berufsnamen eines anderssprachigen Clients auf unsere übertragen (per Skill-Line)
    if GH.Professions and GH.Professions.Localize then
      GH.Professions.Localize(GH.NormalizeName(name))
    end
    log("Daten von %s übernommen", name)
  end
  if refreshPending then
    return
  end
  refreshPending = true
  after(1, function()
    refreshPending = false
    if GH.UI and GH.UI.Refresh then
      GH.UI.Refresh()
    end
  end)
end

function Net.OnLogin()
  reassembler = P.Reassembler.New()
  Net.engine = GH.Sync.New({
    store = GH.store,
    me = function() return GH.Professions and GH.Professions.OwnName() end,
    version = GH.version,
    send = Net.Send,
    schedule = schedule,
    cancel = cancel,
    random = function(lo, hi) return lo + math.random() * (hi - lo) end,
    now = serverNow,
    isOnline = isOnline,
    onChange = onChange,
    onOrder = function(order) return GH.OrderService.OnRemote(order) end,
    orders = function() return GH.db and GH.db.orders end,
  })
  if not Net.Available() then
    log("C_ChatInfo fehlt, kein Sync")
    return
  end
  local registered = chat("RegisterAddonMessagePrefix")(P.PREFIX)
  log("Präfix %s registriert: %s", P.PREFIX, tostring(registered))
  GH.RegisterEvent("CHAT_MSG_ADDON", onAddonMessage)
  after(Net.HELLO_DELAY, function()
    if inGuild() then
      Net.engine:Hello()
    end
  end)
end

-- Vom Berufe-Scan aufgerufen, wenn sich eigene Daten geändert haben
function Net.OwnDataChanged()
  if Net.engine and inGuild() then
    Net.engine:OwnChanged()
  end
end

----------------------------------------------------------------------
-- /gh debug sync
----------------------------------------------------------------------

local function fmtCounts(t)
  local keys = {}
  for k in pairs(t or {}) do keys[#keys + 1] = k end
  table.sort(keys)
  local out = {}
  for _, k in ipairs(keys) do out[#out + 1] = k .. "=" .. t[k] end
  return #out > 0 and table.concat(out, ", ") or "-"
end

function Net.DebugReport()
  GH.Print(L.SYNC_DEBUG_HEADER)
  GH.Print("API: %s, in Gilde: %s, Sperre: %s", tostring(Net.Available()), tostring(inGuild() and true or false),
    tostring(lockedDown()))
  local e = Net.engine
  if e then
    local me = e:Me()
    local c = me and GH.store:GetChar(me)
    GH.Print("Ich: %s, dataRev %s", tostring(me), tostring(c and c.dataRev))
    GH.Print("Gesendet: %s", fmtCounts(e.stats.sent))
    GH.Print("Empfangen: %s, übernommen %d, ignoriert %d, Fehler %d", fmtCounts(e.stats.received),
      e.stats.applied, e.stats.ignored, e.stats.errors)
  end
  GH.Print("Frames: %d gesendet, %d empfangen, Warteschlange %d, geplant %d", stats.framesSent, stats.framesReceived,
    #queue, Net.PendingTimers())
  GH.Print("Gedrosselt %d, Sperre %d, verworfen %d, letzter Code %s, offene Teile %d", stats.throttled,
    stats.lockdown, stats.dropped, tostring(stats.lastResult), reassembler and reassembler:PendingCount() or 0)
  GH.Print("Letzter Absender (roh): %s", tostring(stats.lastSender))
  local list = {}
  for key, ch in pairs(GH.store.db.chars) do
    if ch.hasAddon then
      local n = 0
      for _ in pairs(ch.professions or {}) do n = n + 1 end
      list[#list + 1] = string.format("%s (rev %d, %s, %d Berufe)", key, ch.dataRev or 0, ch.addonVersion or "?", n)
    end
  end
  table.sort(list)
  GH.Print("Mit Addon: %s", #list > 0 and table.concat(list, "; ") or "-")
  for _, line in ipairs(recentLog) do
    GH.Print("  %s", line)
  end
end

-- Manuell: HELLO sofort senden (/gh sync)
function Net.HelloNow()
  if Net.engine and inGuild() then
    Net.engine.lastSent = {}
    Net.engine:Hello()
    return true
  end
  return false
end
