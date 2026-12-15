-- GildenHub – Model/Shopping.lua
-- Einkaufsliste: Materialien, die ich für meine laufenden Aufträge selbst stellen muss.
--   * Hersteller: angenommene Aufträge mit materials = "crafter"
--   * Besteller: eigene offene/angenommene Aufträge mit materials = "customer"
-- Ohne WoW-API, damit testbar.
local _, GH = ...
GH = GH or {}

local Shopping = {}
GH.Shopping = Shopping

local function same(a, b)
  if GH.Names and GH.Names.Equal then
    return GH.Names.Equal(a, b)
  end
  return a == b
end

-- Muss ich für diesen Auftrag Material stellen?
function Shopping.Counts(order, me)
  if type(order) ~= "table" or not me then
    return false
  end
  if order.materials == "crafter" then
    return order.status == "ANGENOMMEN" and order.crafter ~= nil and same(order.crafter, me)
  end
  return (order.status == "OFFEN" or order.status == "ANGENOMMEN") and same(order.requester, me)
end

-- orders: Auftragstabelle ; me: eigener Name
-- recipeOf(recipeId) -> reagents { {itemID, n}, ... }, Ertrag je Herstellung (oder nil)
-- bagCount(itemID) -> Anzahl in der Tasche
-- Rückgabe: Liste { itemID, need, have, missing } (fehlend zuerst, dann nach Bedarf),
--           Anzahl berücksichtigter Aufträge, Anzahl Aufträge ohne bekannte Materialien
function Shopping.Build(orders, me, recipeOf, bagCount)
  local need, used, unknown = {}, 0, 0
  for _, o in pairs(orders or {}) do
    if Shopping.Counts(o, me) then
      local reagents, yield = recipeOf(o.recipeId)
      if type(reagents) == "table" and #reagents > 0 then
        used = used + 1
        yield = math.max(1, math.floor(tonumber(yield) or 1))
        local crafts = math.ceil(math.max(1, tonumber(o.quantity) or 1) / yield)
        for _, r in ipairs(reagents) do
          local id, n = r[1], tonumber(r[2]) or 0
          if type(id) == "number" and n > 0 then
            need[id] = (need[id] or 0) + n * crafts
          end
        end
      else
        unknown = unknown + 1
      end
    end
  end
  local list = {}
  for id, n in pairs(need) do
    local have = tonumber(bagCount(id)) or 0
    list[#list + 1] = { itemID = id, need = n, have = have, missing = math.max(0, n - have) }
  end
  table.sort(list, function(a, b)
    if (a.missing > 0) ~= (b.missing > 0) then
      return a.missing > 0
    end
    if a.need ~= b.need then
      return a.need > b.need
    end
    return a.itemID < b.itemID
  end)
  return list, used, unknown
end

-- Kosten der fehlenden Menge. getPrice(itemID) -> Kupfer|nil
-- Rückgabe: Summe (nil, wenn kein Preis bekannt), Anzahl Materialien ohne Preis
function Shopping.Cost(list, getPrice)
  local sum, missingPrice = nil, 0
  for _, e in ipairs(list) do
    if e.missing > 0 then
      local unit = getPrice(e.itemID)
      e.unit = unit
      if unit then
        e.total = unit * e.missing
        sum = (sum or 0) + e.total
      else
        missingPrice = missingPrice + 1
      end
    end
  end
  return sum, missingPrice
end

return Shopping
