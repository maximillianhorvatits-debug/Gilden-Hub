-- GildenHub – Model/Prices.lua
-- Auktionshauspreise: erweiterbare Schnittstelle für Preisquellen und Kostenrechnung. Reine Logik.
-- Die eigentlichen Quellen (Auctionator, Auctioneer, TSM, …) meldet Scan/Prices.lua an.
--
--   Prices.Register(name, fn, available)   fn(itemID) -> Kupfer oder nil ; available() -> bool
--   Prices.Get(itemID)                     -> Kupfer, Quellenname   (erste Quelle mit Preis gewinnt)
--   Prices.Cost(reagents, getPrice)        -> Summe, Liste, fehlende Preise
--   Prices.Format(kupfer)                  -> "1g 20s 5c" (Ersatz, wenn GetCoinTextureString fehlt)

local _, GH = ...
GH = GH or {}

local Prices = {}
GH.Prices = Prices

Prices.providers = {}

function Prices.Register(name, fn, available)
  for i, p in ipairs(Prices.providers) do
    if p.name == name then
      table.remove(Prices.providers, i)
      break
    end
  end
  Prices.providers[#Prices.providers + 1] = { name = name, fn = fn, available = available or function() return true end }
end

-- Angemeldete Quellen, die gerade nutzbar sind (Addon geladen)
function Prices.Available()
  local out = {}
  for _, p in ipairs(Prices.providers) do
    local ok, yes = pcall(p.available)
    if ok and yes then
      out[#out + 1] = p.name
    end
  end
  return out
end

-- Preis eines Gegenstands in Kupfer. Fehler einer Quelle werden geschluckt (fremde Addons).
function Prices.Get(itemID)
  if type(itemID) ~= "number" then
    return nil
  end
  for _, p in ipairs(Prices.providers) do
    local okA, avail = pcall(p.available)
    if okA and avail then
      local ok, price = pcall(p.fn, itemID)
      price = ok and tonumber(price) or nil
      if price and price > 0 then
        return math.floor(price + 0.5), p.name
      end
    end
  end
  return nil
end

-- Materialkosten. reagents: { {itemID, Anzahl}, ... } ; getPrice(itemID) -> Kupfer|nil
-- Rückgabe: Summe der bekannten Preise (nil, wenn keiner bekannt), Liste { itemID, need, unit, total },
--           Anzahl Materialien ohne Preis
function Prices.Cost(reagents, getPrice)
  local sum, list, missing = 0, {}, 0
  local any = false
  for _, r in ipairs(reagents or {}) do
    local need = tonumber(r[2]) or 0
    local unit = getPrice(r[1])
    local total = unit and unit * need or nil
    if total then
      sum = sum + total
      any = true
    else
      missing = missing + 1
    end
    list[#list + 1] = { itemID = r[1], need = need, unit = unit, total = total }
  end
  return any and sum or nil, list, missing
end

-- Gewinn = AH-Preis des Ergebnisses × Menge − Materialkosten (nur wenn alles bekannt ist)
function Prices.Profit(itemPrice, qty, cost, missing)
  if not itemPrice or not cost or (missing or 0) > 0 then
    return nil
  end
  return itemPrice * (qty or 1) - cost
end

-- Ersatz-Formatierung im WoW-Stil (Gold gelb, Silber grau, Kupfer braun)
function Prices.Format(copper)
  if not copper then
    return "-"
  end
  local neg = copper < 0
  copper = math.abs(math.floor(copper + 0.5))
  local g = math.floor(copper / 10000)
  local s = math.floor(copper / 100) % 100
  local c = copper % 100
  local parts = {}
  if g > 0 then parts[#parts + 1] = string.format("%d|cffffd700g|r", g) end
  if s > 0 then parts[#parts + 1] = string.format("%d|cffc7c7cfs|r", s) end
  if c > 0 or #parts == 0 then parts[#parts + 1] = string.format("%d|cffeda55fc|r", c) end
  return (neg and "-" or "") .. table.concat(parts, " ")
end

return Prices
