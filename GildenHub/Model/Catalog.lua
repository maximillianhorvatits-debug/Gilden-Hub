-- GildenHub – Model/Catalog.lua
-- Sichten auf Berufe und Rezepte der Gilde: Berufsliste, Rangliste je Beruf,
-- Suche "Wer kann X?" und "Herstellbar von" für Gegenstände. Reine Logik, kein WoW-API-Zugriff.
--
-- recipeInfo: Tabelle recipeId -> { name = "...", item = itemId, prof = "Beruf" } (aus dem Scan-Cache)
-- nameOf(id): optionaler Rückfall für Rezeptnamen (im Spiel C_Spell.GetSpellName)

local _, GH = ...
GH = GH or {}

local Catalog = {}
GH.Catalog = Catalog

local function active(c)
  return c.inGuild ~= false
end

local function lower(s)
  return type(s) == "string" and s:lower() or ""
end

-- Alle Berufsnamen, die aktive Mitglieder haben, alphabetisch.
function Catalog.Professions(store)
  local seen, out = {}, {}
  for _, c in pairs(store.db.chars) do
    if active(c) then
      for name in pairs(c.professions or {}) do
        if not seen[name] then
          seen[name] = true
          out[#out + 1] = name
        end
      end
    end
  end
  table.sort(out)
  return out
end

-- Charaktere mit diesem Beruf, nach Skill absteigend, dann online, dann Name.
function Catalog.ByProfession(store, profName)
  local rows = {}
  for name, c in pairs(store.db.chars) do
    local p = active(c) and c.professions and c.professions[profName]
    if p then
      rows[#rows + 1] = {
        name = name,
        skill = p.skill or 0,
        max = p.max or 0,
        recipes = #(p.recipes or {}),
        online = c.online and true or false,
        hasAddon = c.hasAddon and true or false,
        class = c.class,
      }
    end
  end
  table.sort(rows, function(a, b)
    if a.skill ~= b.skill then
      return a.skill > b.skill
    end
    if a.online ~= b.online then
      return a.online
    end
    return GH.Names.Less(a.name, b.name)
  end)
  return rows
end

-- recipeId -> { prof = Beruf, crafters = {Namen, online zuerst} } für aktive Mitglieder
function Catalog.Build(store)
  local out = {}
  local names = store:CharNames(active) -- online zuerst, dann alphabetisch
  for _, key in ipairs(names) do
    local c = store.db.chars[key]
    for prof, p in pairs(c.professions or {}) do
      for _, id in ipairs(p.recipes or {}) do
        local e = out[id]
        if not e then
          e = { prof = prof, crafters = {} }
          out[id] = e
        end
        local list = e.crafters
        if list[#list] ~= key then
          list[#list + 1] = key
        end
      end
    end
  end
  return out
end

local function recipeName(id, recipeInfo, nameOf)
  local info = recipeInfo and recipeInfo[id]
  if info and info.name then
    return info.name
  end
  if nameOf then
    local n = nameOf(id)
    if n then
      return n
    end
  end
  return "#" .. tostring(id)
end
Catalog.RecipeName = recipeName

-- Suche "Wer kann X?".
-- opts: { query = Text (Rezeptname oder Charaktername), profession = Beruf oder nil }
-- Rückgabe: Liste { id, name, prof, crafters = {...} } nach Rezeptname sortiert.
function Catalog.Search(store, recipeInfo, nameOf, opts)
  opts = opts or {}
  local q = lower(opts.query)
  local catalog = Catalog.Build(store)
  local rows = {}
  for id, e in pairs(catalog) do
    if not opts.profession or e.prof == opts.profession then
      local name = recipeName(id, recipeInfo, nameOf)
      local keep = q == "" or lower(name):find(q, 1, true) ~= nil
      if not keep then
        for _, who in ipairs(e.crafters) do
          if lower(who):find(q, 1, true) then
            keep = true
            break
          end
        end
      end
      if keep then
        rows[#rows + 1] = { id = id, name = name, prof = e.prof, crafters = e.crafters }
      end
    end
  end
  table.sort(rows, function(a, b)
    if a.name ~= b.name then
      return a.name < b.name
    end
    return a.id < b.id
  end)
  return rows
end

-- Wer kann den Gegenstand itemId herstellen? Namen ohne Doppelte, online zuerst.
-- itemIndex: optional vorberechnet (Catalog.ItemIndex), damit Tooltips schnell sind.
function Catalog.ItemIndex(recipeInfo)
  local index = {}
  for id, info in pairs(recipeInfo or {}) do
    if info.item then
      local list = index[info.item]
      if not list then
        list = {}
        index[info.item] = list
      end
      list[#list + 1] = id
    end
  end
  return index
end

function Catalog.CraftersForItem(store, itemIndex, itemId, catalog)
  local recipes = itemIndex[itemId]
  if not recipes then
    return {}
  end
  catalog = catalog or Catalog.Build(store)
  local seen, out = {}, {}
  -- Reihenfolge aus CharNames (online zuerst) beibehalten
  for _, key in ipairs(store:CharNames(active)) do
    for _, rid in ipairs(recipes) do
      local e = catalog[rid]
      if e and not seen[key] then
        for _, who in ipairs(e.crafters) do
          if who == key then
            seen[key] = true
            out[#out + 1] = key
            break
          end
        end
      end
    end
  end
  return out
end

return Catalog
