-- GildenHub – Model/RecipeFilter.lua
-- Filter und Sortierung für den Rezepte-Tab (angelehnt an das Auktionshaus). Reine Logik, kein WoW-API-Zugriff.
--
-- Eine Zeile: { id, name, prof, crafters, item, quality, ilvl, reqLevel, classID, canUse }
-- Unbekannte Werte (Gegenstandsdaten noch nicht geladen) fallen nie aus einem Filter heraus,
-- damit nichts verschwindet, nur weil der Client noch lädt.

local _, GH = ...
GH = GH or {}

local RecipeFilter = {}
GH.RecipeFilter = RecipeFilter

RecipeFilter.QUALITIES = { 0, 1, 2, 3, 4, 5 } -- Schlecht, Verbreitet, Selten, Rar, Episch, Legendär

-- Quellen fehlender Rezepte: t Lehrer, v Händler, q Quest, c Behälter, d Beute, a automatisch, u unbekannt
RecipeFilter.SOURCES = { "t", "v", "q", "c", "d", "a", "u" }

function RecipeFilter.Defaults()
  local q = {}
  for _, v in ipairs(RecipeFilter.QUALITIES) do
    q[v] = true
  end
  local src = {}
  for _, k in ipairs(RecipeFilter.SOURCES) do
    src[k] = true
  end
  return {
    minLevel = nil, maxLevel = nil, usableOnly = false, materialsOnly = false, qualities = q, sources = src,
    minSkill = nil, maxSkill = nil,
    profession = nil, classID = nil, sortKey = "name", descending = false,
  }
end

-- Ist der Filter vom Standard abweichend? (für die Anzeige am Filter-Knopf)
function RecipeFilter.IsActive(f)
  if f.minLevel or f.maxLevel or f.usableOnly or f.materialsOnly or f.minSkill or f.maxSkill then
    return true
  end
  for _, k in ipairs(RecipeFilter.SOURCES) do
    if f.sources and f.sources[k] == false then
      return true
    end
  end
  for _, v in ipairs(RecipeFilter.QUALITIES) do
    if not f.qualities[v] then
      return true
    end
  end
  return false
end

-- Materialbedarf gegen den Tascheninhalt prüfen.
-- reagents: { {itemID, Anzahl}, ... } ; count(itemID) -> Anzahl in der Tasche
-- Rückgabe: genug (true/false, nil wenn Materialien unbekannt), Liste { itemID, need, have, ok }
function RecipeFilter.Materials(reagents, count)
  if type(reagents) ~= "table" or #reagents == 0 then
    return nil, {}
  end
  local all, list = true, {}
  for _, r in ipairs(reagents) do
    local need = tonumber(r[2]) or 0
    local have = tonumber(count(r[1])) or 0
    local ok = have >= need
    if not ok then all = false end
    list[#list + 1] = { itemID = r[1], need = need, have = have, ok = ok }
  end
  return all, list
end

-- Wie oft muss das Rezept laufen, um `quantity` Stück zu bekommen? (Ertrag je Herstellung = yield)
function RecipeFilter.Crafts(quantity, yield)
  quantity = math.max(1, math.floor(tonumber(quantity) or 1))
  yield = math.max(1, math.floor(tonumber(yield) or 1))
  return math.ceil(quantity / yield)
end

-- Materialliste für `crafts` Herstellungen: { {itemID, Anzahl * crafts}, ... }
function RecipeFilter.Scale(reagents, crafts)
  local out = {}
  for i, r in ipairs(type(reagents) == "table" and reagents or {}) do
    out[i] = { r[1], (tonumber(r[2]) or 0) * (crafts or 1) }
  end
  return out
end

-- Text aus einem Zahlenfeld in eine Zahl oder nil umwandeln
function RecipeFilter.ParseLevel(text)
  local n = tonumber(text)
  if not n or n < 0 then
    return nil
  end
  return math.floor(n)
end

-- f: Filter (siehe Defaults) ; playerLevel: Stufe des Charakters
function RecipeFilter.Matches(row, f, playerLevel)
  if f.profession and row.prof ~= f.profession then
    return false
  end
  if f.classID and row.classID ~= f.classID then
    return false
  end
  -- Knoten aus dem Gegenstandsarten-Baum (Model/ItemTree.lua)
  if f.treeNode and not (GH.ItemTree and GH.ItemTree.Matches(f.treeNode, row)) then
    return false
  end
  local lvl = row.reqLevel
  if lvl then
    if f.minLevel and lvl < f.minLevel then
      return false
    end
    if f.maxLevel and lvl > f.maxLevel then
      return false
    end
  end
  if f.usableOnly then
    if lvl and playerLevel and lvl > playerLevel then
      return false
    end
    if row.canUse == false then
      return false
    end
  end
  -- Fehlende Rezepte: benötigte Fertigkeit und Quelle (bekannte Rezepte haben beides nicht)
  if row.reqSkill then
    if f.minSkill and row.reqSkill < f.minSkill then
      return false
    end
    if f.maxSkill and row.reqSkill > f.maxSkill then
      return false
    end
  end
  if row.source ~= nil and f.sources then
    local any = false
    if row.source == "" then
      any = f.sources.u ~= false
    else
      for i = 1, #row.source do
        if f.sources[row.source:sub(i, i)] ~= false then
          any = true
          break
        end
      end
    end
    if not any then
      return false
    end
  end
  -- „Material vorhanden“: nur Rezepte, deren Materialien für einmal Herstellen in der Tasche sind
  if f.materialsOnly and row.hasMaterials ~= true then
    return false
  end
  if row.quality ~= nil and f.qualities and f.qualities[row.quality] == false then
    return false
  end
  return true
end

local function cmpNumber(a, b)
  -- unbekannte Werte immer ans Ende
  if a == nil and b == nil then return nil end
  if a == nil then return false, true end
  if b == nil then return true, true end
  if a ~= b then return a < b end
  return nil
end

local keys = {
  reqLevel = function(a, b) return cmpNumber(a.reqLevel, b.reqLevel) end,
  ilvl = function(a, b) return cmpNumber(a.ilvl, b.ilvl) end,
  prof = function(a, b)
    if a.prof ~= b.prof then return (a.prof or "") < (b.prof or "") end
  end,
  crafters = function(a, b)
    local na, nb = #(a.crafters or {}), #(b.crafters or {})
    if na ~= nb then return na < nb end
  end,
  name = function() return nil end,
}
RecipeFilter.SORT_KEYS = { "name", "reqLevel", "ilvl", "prof", "crafters" }

function RecipeFilter.Sort(rows, sortKey, descending)
  local cmp = keys[sortKey] or keys.name
  table.sort(rows, function(a, b)
    local r, fixed = cmp(a, b)
    if r ~= nil then
      if descending and not fixed then
        return not r
      end
      return r
    end
    local na, nb = a.name or "", b.name or ""
    if na ~= nb then
      if descending and (sortKey == "name" or not keys[sortKey]) then
        return na > nb
      end
      return na < nb
    end
    return (a.id or 0) < (b.id or 0)
  end)
  return rows
end

-- Filtern + sortieren in einem Schritt
function RecipeFilter.Apply(rows, f, playerLevel)
  local out = {}
  for _, row in ipairs(rows) do
    if RecipeFilter.Matches(row, f, playerLevel) then
      out[#out + 1] = row
    end
  end
  return RecipeFilter.Sort(out, f.sortKey, f.descending)
end

-- Gegenstandsarten (classID), die in den Zeilen vorkommen, sortiert
function RecipeFilter.Classes(rows, profession)
  local seen, out = {}, {}
  for _, row in ipairs(rows) do
    if row.classID and not seen[row.classID] and (not profession or row.prof == profession) then
      seen[row.classID] = true
      out[#out + 1] = row.classID
    end
  end
  table.sort(out)
  return out
end

return RecipeFilter
