-- GildenHub – Scan/Prices.lua
-- Preisquellen für Model/Prices.lua. GildenHub scannt das Auktionshaus nicht selbst, sondern
-- liest Preise aus installierten Preis-Addons (Reihenfolge = Vorrang). Alles per Feature-Detection,
-- fehlt ein Addon, wird die Quelle übersprungen.
--   Auctionator:  Auctionator.API.v1.GetAuctionPriceByItemID(callerID, itemID)  (auf Forever verfügbar)
--   Auctioneer:   AucAdvanced.API.GetMarketValue(itemLink)                       (Forever-Ausgabe)
--   TSM:          TSM_API.GetCustomPriceValue("DBMarket"/"DBMinBuyout", "i:<id>") (falls es erscheint)
-- Weitere Quellen: GH.Prices.Register(name, fn, available) aufrufen.
local _, GH = ...
local L = GH.L

local PricesScan = {}
GH.PricesScan = PricesScan

local CALLER = "GildenHub"
local P = GH.Prices

local function auctionator()
  local api = type(Auctionator) == "table" and Auctionator.API and Auctionator.API.v1
  return api and type(api.GetAuctionPriceByItemID) == "function" and api or nil
end

P.Register("Auctionator", function(itemID)
  return auctionator().GetAuctionPriceByItemID(CALLER, itemID)
end, function() return auctionator() ~= nil end)

local function auctioneer()
  local api = type(AucAdvanced) == "table" and AucAdvanced.API
  return api and type(api.GetMarketValue) == "function" and api or nil
end

P.Register("Auctioneer", function(itemID)
  local link = GH.Items.Get(itemID).link or ("item:" .. itemID)
  return (auctioneer().GetMarketValue(link))
end, function() return auctioneer() ~= nil end)

local function tsm()
  return type(TSM_API) == "table" and type(TSM_API.GetCustomPriceValue) == "function" and TSM_API or nil
end

P.Register("TSM", function(itemID)
  local api = tsm()
  local item = "i:" .. itemID
  return api.GetCustomPriceValue("DBMarket", item) or api.GetCustomPriceValue("DBMinBuyout", item)
end, function() return tsm() ~= nil end)

-- Geldbetrag im WoW-Stil: GetCoinTextureString (Münz-Symbole), sonst eigene Formatierung
function PricesScan.Money(copper)
  if not copper then
    return L.NO_AH_PRICE
  end
  if copper >= 0 and type(GetCoinTextureString) == "function" then
    local ok, text = pcall(GetCoinTextureString, copper)
    if ok and text then
      return text
    end
  end
  return P.Format(copper)
end

-- Kosten und Gewinn eines Rezepts. row: { reagents, item, qty }
-- Rückgabe: { cost, missing, list, itemPrice, itemSource, profit }
function PricesScan.ForRecipe(row)
  local sources = {}
  local get = function(id)
    local price, src = P.Get(id)
    if src then sources[src] = true end
    return price
  end
  local cost, list, missing = P.Cost(row.reagents, get)
  local itemPrice = row.item and get(row.item) or nil
  local names = {}
  for s in pairs(sources) do names[#names + 1] = s end
  table.sort(names)
  return {
    cost = cost, list = list, missing = missing, itemPrice = itemPrice, qty = row.qty or 1,
    profit = P.Profit(itemPrice, row.qty or 1, cost, missing), sources = table.concat(names, ", "),
  }
end

-- /gh debug prices
function PricesScan.DebugReport()
  GH.Print(L.PRICES_DEBUG_HEADER)
  local names = {}
  for _, p in ipairs(P.providers) do names[#names + 1] = p.name end
  GH.Print("Angemeldet: %s", table.concat(names, ", "))
  local avail = P.Available()
  GH.Print("Verfügbar: %s", #avail > 0 and table.concat(avail, ", ") or L.NO_PRICE_SOURCE)
  for _, id in ipairs({ 2318, 2319, 4234, 2589 }) do -- Leichtes/Mittleres/Schweres Leder, Leinenstoff
    local price, src = P.Get(id)
    GH.Print("Item %d (%s): %s %s", id, tostring(GH.Items.Get(id).name), P.Format(price), src or "")
  end
end

return PricesScan
