-- GildenHub – Scan/GuildBank.lua
-- Gildenbank lesen, wenn jemand sie öffnet, und den Stand je Fach mit der Gilde teilen
-- (Sync-Datensatz-Art "B", Nachricht GBANK; neuerer Scan gewinnt).
--
-- APIs (warcraft.wiki.gg, Forever 1.60.1): GetNumGuildBankTabs, GetGuildBankTabInfo(tab)
-- -> name, icon, isViewable, ...; GetGuildBankItemInfo(tab, slot) -> texture, count, ...;
-- GetGuildBankItemLink(tab, slot); QueryGuildBankTab(tab); GetGuildBankMoney();
-- Events GUILDBANKBAGSLOTS_CHANGED, GUILDBANK_UPDATE_MONEY,
-- PLAYER_INTERACTION_MANAGER_FRAME_SHOW (Enum.PlayerInteractionType.GuildBanker).
-- Alles per Feature-Detection: fehlt etwas, bleibt die Übersicht leer statt Fehler.
local _, GH = ...
local L = GH.L

local Service = {}
GH.BankService = Service

local B = GH.GuildBank
local SLOTS = 98 -- MAX_GUILDBANK_SLOTS_PER_TAB
local pending = false
local log = {}
Service.log = log

local function now()
  return type(GetServerTime) == "function" and GetServerTime() or time()
end

local function api(name)
  return type(_G[name]) == "function" and _G[name] or nil
end

local function bank()
  GH.db.guildBank = GH.db.guildBank or { tabs = {} }
  GH.db.guildBank.tabs = GH.db.guildBank.tabs or {}
  return GH.db.guildBank
end

local function note(fmt, ...)
  local line = string.format(fmt, ...)
  log[#log + 1] = line
  if #log > 10 then table.remove(log, 1) end
end

function Service.Available()
  return api("GetNumGuildBankTabs") ~= nil and api("GetGuildBankItemLink") ~= nil
    and api("GetGuildBankItemInfo") ~= nil
end

local function itemIdFromLink(link)
  return link and tonumber(link:match("item:(%d+)")) or nil
end

local function broadcast(index)
  if GH.Net and GH.Net.engine and type(IsInGuild) == "function" and IsInGuild() then
    GH.Net.engine:SendRecord("B", tostring(index))
  end
end

-- Alle sichtbaren Fächer lesen. Ein Fach zählt nur, wenn Daten da sind (Platz belegt) oder es das
-- gerade angezeigte ist; sonst hat der Server es noch nicht geschickt.
function Service.Scan()
  if not Service.Available() then
    return 0
  end
  local me = GH.OrderService.Me()
  local b = bank()
  local current = api("GetCurrentGuildBankTab") and GetCurrentGuildBankTab() or nil
  local changed = 0
  for tab = 1, math.min(GetNumGuildBankTabs() or 0, B.MAX_TABS) do
    local name, icon, viewable = nil, nil, true
    if api("GetGuildBankTabInfo") then
      name, icon, viewable = GetGuildBankTabInfo(tab)
    end
    if viewable then
      local slots, any = {}, false
      for slot = 1, SLOTS do
        local link = GetGuildBankItemLink(tab, slot)
        local id = itemIdFromLink(link)
        if id then
          local _, count = GetGuildBankItemInfo(tab, slot)
          slots[slot] = { id, tonumber(count) or 1 }
          any = true
        end
      end
      if any or tab == current then
        local rec = { name = name or "", icon = icon, items = B.Aggregate(slots, SLOTS), at = now(), by = me }
        local old = b.tabs[tab]
        -- nur bei geändertem Inhalt neu speichern und senden (Stand = letzte Änderung)
        if not B.SameContent(old, rec) then
          b.tabs[tab] = rec
          changed = changed + 1
          broadcast(tab)
        end
      end
    end
  end
  if api("GetGuildBankMoney") then
    local m = GetGuildBankMoney()
    if type(m) == "number" and (not b.money or b.money.m ~= m) then
      b.money = { m = m, at = now(), by = me, items = {} }
      broadcast(0)
    end
  end
  note("Scan: %d Fächer geändert", changed)
  if GH.UI and GH.UI.Refresh then
    GH.UI.Refresh()
  end
  return changed
end

local function scheduleScan()
  if pending then
    return
  end
  pending = true
  local function run()
    pending = false
    Service.Scan()
  end
  if C_Timer and type(C_Timer.After) == "function" then
    C_Timer.After(1, run)
  else
    run()
  end
end

-- Bank geöffnet: alle sichtbaren Fächer beim Server anfragen
local function onOpen()
  note("Gildenbank geöffnet")
  if api("QueryGuildBankTab") and api("GetNumGuildBankTabs") then
    for tab = 1, math.min(GetNumGuildBankTabs() or 0, B.MAX_TABS) do
      QueryGuildBankTab(tab)
    end
  end
  scheduleScan()
end

----------------------------------------------------------------------
-- Sync
----------------------------------------------------------------------

function Service.BankKind()
  return {
    msg = "GBANK",
    digest = function() return B.Digest(bank()) end,
    rev = function(key)
      local b, index = bank(), tonumber(key)
      local rec = index == 0 and b.money or (index and b.tabs[index])
      return rec and rec.at
    end,
    payload = function(key)
      local b, index = bank(), tonumber(key)
      local rec = index == 0 and b.money or (index and b.tabs[index])
      if rec then
        return { t = index, d = { name = rec.name, icon = rec.icon, items = rec.items or {}, at = rec.at, by = rec.by,
          m = rec.m } }, rec.by
      end
    end,
    apply = function(body, from, relay)
      local d = body.d
      if type(d) ~= "table" or type(d.by) ~= "string" then
        return nil
      end
      if not relay and GH.NormalizeName(d.by) ~= from then
        return nil
      end
      local ok = B.Merge(bank(), body.t, d)
      if ok and GH.UI and GH.UI.Refresh then GH.UI.Refresh() end
      return ok, tostring(body.t), tonumber(d.at) or 0
    end,
  }
end

----------------------------------------------------------------------
-- Abfragen für Oberfläche und Tooltip
----------------------------------------------------------------------

-- Anzahl eines Gegenstands in der Gildenbank (letzter bekannter Stand)
function Service.Count(itemID)
  local e = B.Totals(bank())[itemID]
  return e and e.count or 0
end

function Service.TabName(index)
  local t = bank().tabs[index]
  return t and t.name ~= "" and t.name or string.format(L.BANK_TAB, index)
end

function Service.OnLogin()
  if GH.Net and GH.Net.engine then
    GH.Net.engine:AddRecordKind("B", Service.BankKind())
  end
  GH.RegisterEvent("GUILDBANKBAGSLOTS_CHANGED", scheduleScan)
  GH.RegisterEvent("GUILDBANK_UPDATE_MONEY", scheduleScan)
  GH.RegisterEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", function(_, kind)
    local guildBanker = Enum and Enum.PlayerInteractionType and Enum.PlayerInteractionType.GuildBanker
    if guildBanker and kind == guildBanker then
      onOpen()
    end
  end)
end

function Service.DebugReport()
  local b = bank()
  GH.Print(L.BANK_DEBUG_HEADER)
  GH.Print("APIs: %s", Service.Available() and "ok" or "fehlen")
  for index = 1, B.MAX_TABS do
    local t = b.tabs[index]
    if t then
      GH.Print("Fach %d %s: %d Gegenstände, Stand %s von %s", index, t.name or "", #t.items,
        type(date) == "function" and date("%d.%m. %H:%M", t.at) or t.at, tostring(t.by))
    end
  end
  if b.money then
    GH.Print("Gold: %s", GH.PricesScan.Money(b.money.m))
  end
  for _, line in ipairs(log) do
    GH.Print("  %s", line)
  end
end

return Service
