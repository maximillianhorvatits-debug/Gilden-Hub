-- GildenHub – Scan/Items.lua
-- Gegenstandsdaten (Qualität, Gegenstandsstufe, benötigte Stufe, Art) für Rezepte-Tab und Tooltip.
-- APIs geprüft auf warcraft.wiki.gg (alle Forever 1.60.1):
--   C_Item.GetItemInfo(id)        -> name, link, quality, itemLevel, minLevel, type, subType, stack,
--                                    equipLoc, texture, sellPrice, classID, subclassID, ... ; nil wenn nicht im Cache
--   C_Item.GetItemInfoInstant(id) -> itemID, type, subType, equipLoc, icon, classID, subClassID (sofort)
--   C_Item.RequestLoadItemDataByID(id) -> Event ITEM_DATA_LOAD_RESULT(itemID, success)
--   C_Item.GetItemClassInfo(classID) -> lokalisierter Name der Gegenstandsart
--   C_PlayerInfo.CanUseItem(itemID)  -> boolean
-- Die wichtigsten Werte werden in GildenHubDB.itemCache gemerkt, damit Filter nach /reload sofort greifen.

local _, GH = ...

local Items = {}
GH.Items = Items

local session = {} -- itemID -> { link } (nur für diese Sitzung)
local requested = {}
local refreshPending = false

local function api(name)
  return C_Item and type(C_Item[name]) == "function" and C_Item[name] or nil
end

local function persistent()
  if not GH.db then
    return {}
  end
  GH.db.itemCache = GH.db.itemCache or {}
  return GH.db.itemCache
end

local function scheduleRefresh()
  if refreshPending then
    return
  end
  refreshPending = true
  local run = function()
    refreshPending = false
    if GH.UI and GH.UI.Refresh then
      GH.UI.Refresh()
    end
  end
  if C_Timer and type(C_Timer.After) == "function" then
    C_Timer.After(0.3, run)
  else
    run()
  end
end

-- Liest die Daten aus dem Client. true, wenn vollständig.
local function load(itemID)
  local getInfo = api("GetItemInfo")
  if not getInfo then
    return false
  end
  local name, link, quality, ilvl, minLevel, _, _, _, equipLoc, texture, _, classID, subclassID = getInfo(itemID)
  if not name then
    return false
  end
  persistent()[itemID] = {
    n = name, q = quality, il = ilvl, rl = minLevel, c = classID, sc = subclassID, i = texture,
    e = equipLoc ~= "" and equipLoc or nil,
  }
  session[itemID] = { link = link }
  return true
end

-- Liefert eine Tabelle { name, link, quality, ilvl, reqLevel, classID, subclassID, icon, loading }
-- Fehlende Daten werden beim Server angefragt; danach wird das UI neu gezeichnet.
function Items.Get(itemID)
  if not itemID then
    return nil
  end
  if not session[itemID] and not load(itemID) and not requested[itemID] then
    requested[itemID] = true
    local req = api("RequestLoadItemDataByID")
    if req then
      req(itemID)
    end
  end
  local p = persistent()[itemID]
  local out = { loading = p == nil }
  if p then
    out.name, out.quality, out.ilvl, out.reqLevel = p.n, p.q, p.il, p.rl
    out.classID, out.subclassID, out.icon, out.equipLoc = p.c, p.sc, p.i, p.e
  end
  if not p or out.equipLoc == nil then
    local instant = api("GetItemInfoInstant")
    if instant then
      local _, _, _, equipLoc, icon, classID, subclassID = instant(itemID)
      out.icon = out.icon or icon
      out.classID = out.classID or classID
      out.subclassID = out.subclassID or subclassID
      out.equipLoc = equipLoc ~= "" and equipLoc or nil
    end
  end
  out.link = session[itemID] and session[itemID].link
  return out
end

function Items.SubClassName(classID, subID)
  local fn = api("GetItemSubClassInfo")
  return fn and classID and subID and fn(classID, subID) or nil
end

function Items.ClassName(classID)
  local fn = api("GetItemClassInfo")
  return fn and classID and fn(classID) or ("#" .. tostring(classID))
end

-- nil = unbekannt (API fehlt), sonst true/false
function Items.CanUse(itemID)
  if C_PlayerInfo and type(C_PlayerInfo.CanUseItem) == "function" then
    return C_PlayerInfo.CanUseItem(itemID)
  end
  return nil
end

function Items.QualityColor(quality)
  local fn = api("GetItemQualityColor")
  if fn and quality then
    local r, g, b = fn(quality)
    if r then
      return r, g, b
    end
  end
  return 1, 1, 1
end

-- Anzahl in den Taschen (ohne Bank). C_Item.GetItemCount (Forever 1.60.1), sonst GetItemCount
function Items.BagCount(itemID)
  local fn = api("GetItemCount") or (type(GetItemCount) == "function" and GetItemCount or nil)
  if not fn or not itemID then
    return 0
  end
  local ok, n = pcall(fn, itemID, false)
  return ok and tonumber(n) or 0
end

function Items.OnLogin()
  -- Tascheninhalt geändert: „Vorhanden / Benötigt“ und Filter „Material vorhanden“ auffrischen
  GH.RegisterEvent("BAG_UPDATE_DELAYED", function()
    if GH.UI and GH.UI.activeTab == "recipes" then
      scheduleRefresh()
    end
    -- offener Auftragsdialog: Materialzeilen neu zählen
    local orders = GH.UI and GH.UI.panels and GH.UI.panels.orders
    if orders and orders.OnBagUpdate then
      orders.OnBagUpdate()
    end
  end)
  GH.RegisterEvent("ITEM_DATA_LOAD_RESULT", function(_, itemID, success)
    if success and requested[itemID] then
      requested[itemID] = nil
      if load(itemID) then
        scheduleRefresh()
      end
    end
  end)
end

return Items
