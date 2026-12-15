-- GildenHub – Model/GuildBank.lua
-- Gildenbank-Übersicht: wer die Bank öffnet, scannt die sichtbaren Fächer; der Stand wird
-- je Fach geteilt (neuerer Scan gewinnt). Reine Logik.
--
-- bank = { tabs = { [Fach] = { name, icon, items = { {itemID, Anzahl}, ... }, at, by } },
--          money = { m = Kupfer, at, by } }

local _, GH = ...
GH = GH or {}

local Bank = {}
GH.GuildBank = Bank

Bank.MAX_TABS = 8
Bank.MAX_ITEMS = 200 -- verschiedene Gegenstände je Fach (98 Plätze, also reichlich)

-- Platzliste { {itemID, Anzahl} | nil, ... } zu Summen je Gegenstand zusammenfassen
function Bank.Aggregate(slots, numSlots)
  local sum, order = {}, {}
  for i = 1, numSlots or #slots do
    local s = slots[i]
    if s and type(s[1]) == "number" and (tonumber(s[2]) or 0) > 0 then
      if not sum[s[1]] then order[#order + 1] = s[1] end
      sum[s[1]] = (sum[s[1]] or 0) + s[2]
    end
  end
  table.sort(order)
  local out = {}
  for i, id in ipairs(order) do out[i] = { id, sum[id] } end
  return out
end

-- Empfangenes Fach prüfen. Rückgabe: bereinigte Fassung oder nil, grund
function Bank.CleanTab(t)
  if type(t) ~= "table" or type(t.at) ~= "number" or t.at <= 0 then
    return nil, "format"
  end
  if type(t.items) ~= "table" or #t.items > Bank.MAX_ITEMS then
    return nil, "items"
  end
  local items = {}
  for _, e in ipairs(t.items) do
    local id, n = tonumber(type(e) == "table" and e[1]), tonumber(type(e) == "table" and e[2])
    if not id or not n or id <= 0 or n <= 0 or id ~= math.floor(id) or n ~= math.floor(n) then
      return nil, "item"
    end
    items[#items + 1] = { id, n }
  end
  local name = type(t.name) == "string" and t.name:sub(1, 40) or ""
  local icon = (type(t.icon) == "number" or type(t.icon) == "string") and t.icon or nil
  if type(icon) == "string" then icon = icon:sub(1, 120) end
  return { name = name, icon = icon, items = items, at = t.at, by = type(t.by) == "string" and t.by or nil,
    m = tonumber(t.m) }
end

-- Fach übernehmen, wenn neuer. index 0 = Gold. Rückgabe: true wenn übernommen
function Bank.Merge(bank, index, incoming)
  index = tonumber(index)
  if not index or index < 0 or index > Bank.MAX_TABS or index ~= math.floor(index) then
    return false
  end
  local clean = Bank.CleanTab(incoming)
  if not clean then
    return false
  end
  bank.tabs = bank.tabs or {}
  local cur = index == 0 and bank.money or bank.tabs[index]
  if cur and (cur.at or 0) >= clean.at then
    return false
  end
  if index == 0 then
    bank.money = { m = clean.m or 0, at = clean.at, by = clean.by, items = {} }
  else
    bank.tabs[index] = clean
  end
  return true
end

-- Gleicher Inhalt? (Name, Gegenstände) – dann muss ein neuer Scan nicht verteilt werden
function Bank.SameContent(a, b)
  if not a or not b or a.name ~= b.name or #a.items ~= #b.items then
    return false
  end
  for i, e in ipairs(a.items) do
    if e[1] ~= b.items[i][1] or e[2] ~= b.items[i][2] then
      return false
    end
  end
  return true
end

-- Summen über alle Fächer: { [itemID] = { count = n, tabs = { [Fach] = n } } }
function Bank.Totals(bank)
  local out = {}
  for index, t in pairs(bank and bank.tabs or {}) do
    for _, e in ipairs(t.items or {}) do
      local entry = out[e[1]]
      if not entry then
        entry = { count = 0, tabs = {} }
        out[e[1]] = entry
      end
      entry.count = entry.count + e[2]
      entry.tabs[index] = (entry.tabs[index] or 0) + e[2]
    end
  end
  return out
end

-- Zeilen für die Liste. nameOf(itemID) -> Name oder nil; query filtert nach Name (klein)
-- Rückgabe: { itemID, name, count, tabs = {Fach = n} } nach Name sortiert
function Bank.Rows(bank, nameOf, query)
  local q = string.lower(query or "")
  local rows = {}
  for id, e in pairs(Bank.Totals(bank)) do
    local name = nameOf(id) or ("#" .. id)
    if q == "" or string.lower(name):find(q, 1, true) then
      rows[#rows + 1] = { itemID = id, name = name, count = e.count, tabs = e.tabs }
    end
  end
  table.sort(rows, function(a, b)
    if a.name ~= b.name then return a.name < b.name end
    return a.itemID < b.itemID
  end)
  return rows
end

-- Abgleichsstände { [Fach] = at } (0 = Gold)
function Bank.Digest(bank)
  local out = {}
  for index, t in pairs(bank and bank.tabs or {}) do
    out[tostring(index)] = t.at
  end
  if bank and bank.money then
    out["0"] = bank.money.at
  end
  return out
end

-- Ältester und neuester Scan, Scanner des neuesten: at_min, at_max, by
function Bank.Age(bank)
  local lo, hi, by
  for _, t in pairs(bank and bank.tabs or {}) do
    if not lo or t.at < lo then lo = t.at end
    if not hi or t.at > hi then hi, by = t.at, t.by end
  end
  return lo, hi, by
end

return Bank
