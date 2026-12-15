-- GildenHub – Model/Reference.lua
-- Referenzliste aller Rezepte je Beruf und „fehlende“ Rezepte (SPEC F3). Reine Logik.
--
-- Quellen werden registriert und zusammengeführt (Vereinigung):
--   * "data": mitgelieferte Liste Data/Recipes.lua (aus LibProfessionDB, MIT).
--   * FromScans (Gesamtliste aus dem Berufsfenster) ist NICHT registriert: im Spiel geprüft,
--     sie enthält Hunderte nie eingeführte Rezepte in normalen Kategorien (Leder 592 statt ~300).
-- Fehlend = Referenz minus Vereinigung aller bekannten Rezepte der Gilde.

local _, GH = ...
GH = GH or {}

local Reference = {}
GH.Reference = Reference

Reference.sources = {}

-- Quelle registrieren. fn() liefert { [Beruf] = { [recipeID] = info|true } }
-- info darf { reqSkill = n, source = "trainer"|"vendor"|... } enthalten.
function Reference.Register(name, fn)
  for i, s in ipairs(Reference.sources) do
    if s.name == name then
      table.remove(Reference.sources, i)
      break
    end
  end
  Reference.sources[#Reference.sources + 1] = { name = name, fn = fn }
end

-- Ist das Rezept laut Cache ein echtes Forever-Rezept? (Retail-Rezepte: Kategorie 0/fehlt)
function Reference.IsForeverRecipe(info)
  return type(info) == "table" and type(info.cat) == "number" and info.cat ~= 0
end

-- Quelle "scan": db.recipeRef[Beruf] = {IDs}, db.recipeInfo[ID] = { cat = ... }
function Reference.FromScans(recipeRef, recipeInfo)
  local out = {}
  for prof, ids in pairs(recipeRef or {}) do
    local set = {}
    for _, id in ipairs(ids) do
      if Reference.IsForeverRecipe(recipeInfo and recipeInfo[id]) then
        set[id] = true
      end
    end
    out[prof] = set
  end
  return out
end

-- Alle registrierten Quellen zusammenführen.
-- Rückgabe: { [Beruf] = { [ID] = info } }, { [Quelle] = Anzahl }
function Reference.Merge()
  local merged, counts = {}, {}
  for _, s in ipairs(Reference.sources) do
    local ok, data = pcall(s.fn)
    local n = 0
    if ok and type(data) == "table" then
      for prof, set in pairs(data) do
        local target = merged[prof]
        if not target then
          target = {}
          merged[prof] = target
        end
        for id, info in pairs(set) do
          if type(id) == "number" then
            local cur = target[id]
            if cur == nil or cur == true then
              target[id] = info
            end
            n = n + 1
          end
        end
      end
    end
    counts[s.name] = ok and n or "Fehler"
  end
  return merged, counts
end

-- Berufsnamen je Skill-Line, falls niemand in der Gilde den Beruf hat (sonst gilt der Name aus dem Spiel)
Reference.NAMES = {
  [129] = { deDE = "Erste Hilfe", enUS = "First Aid" },
  [164] = { deDE = "Schmiedekunst", enUS = "Blacksmithing" },
  [165] = { deDE = "Lederverarbeitung", enUS = "Leatherworking" },
  [171] = { deDE = "Alchemie", enUS = "Alchemy" },
  [182] = { deDE = "Kräuterkunde", enUS = "Herbalism" },
  [185] = { deDE = "Kochkunst", enUS = "Cooking" },
  [186] = { deDE = "Bergbau", enUS = "Mining" },
  [197] = { deDE = "Schneiderei", enUS = "Tailoring" },
  [202] = { deDE = "Ingenieurskunst", enUS = "Engineering" },
  [333] = { deDE = "Verzauberkunst", enUS = "Enchanting" },
  [356] = { deDE = "Angeln", enUS = "Fishing" },
  [393] = { deDE = "Kürschnerei", enUS = "Skinning" },
}

-- Lokaler Name eines Berufs je Skill-Line. Andere Spieler können einen anderssprachigen Client haben
-- (z. B. „Blacksmithing“ statt „Schmiedekunst“), deshalb zählt die Skill-Line, nicht der Name.
-- Reihenfolge: eigener Charakter (Name aus dem Spiel) > NAMES in der Client-Sprache.
function Reference.ProfessionNames(ownChar, lang)
  local out = {}
  for skillLine, n in pairs(Reference.NAMES) do
    out[skillLine] = (lang == "deDE" and n.deDE) or n.enUS
  end
  for name, p in pairs(ownChar and ownChar.professions or {}) do
    if type(p) == "table" and p.skillLine then
      out[p.skillLine] = name
    end
  end
  return out
end

-- Quelle "known": alles, was jemand in der Gilde gelernt hat, ist sicher ein echtes Rezept
function Reference.FromChars(chars)
  local out = {}
  for _, c in pairs(chars or {}) do
    for prof, p in pairs(c.professions or {}) do
      local set = out[prof] or {}
      out[prof] = set
      for _, id in ipairs(p.recipes or {}) do
        set[id] = true
      end
    end
  end
  return out
end

-- Quelle "data" aus Data/Recipes.lua: { [SkillLine] = { [ID] = { Fertigkeit, Gegenstand, Quellen, {Material, Anzahl,...} } } }
-- Rückgabe im Format von Merge: { [Beruf] = { [ID] = { reqSkill, item, source, reagents = {{id, n}} } } }
function Reference.FromData(data, names)
  local out = {}
  for skillLine, set in pairs(data or {}) do
    local prof = names[skillLine] or tostring(skillLine)
    local target = out[prof] or {}
    out[prof] = target
    for id, r in pairs(set) do
      local reagents = {}
      local list = r[4] or {}
      for i = 1, #list - 1, 2 do
        reagents[#reagents + 1] = { list[i], list[i + 1] }
      end
      target[id] = {
        reqSkill = r[1] ~= 0 and r[1] or nil, item = r[2] ~= 0 and r[2] or nil,
        source = r[3], reagents = reagents, skillLine = skillLine,
      }
    end
  end
  return out
end

-- Fehlende Rezepte. reference: { [Beruf] = { [ID] = info } }, catalog: { [ID] = ... } (bekannt)
-- opts.profession: nur dieser Beruf. Rückgabe: Liste { id, prof, reqSkill, source }, nach ID sortiert
function Reference.Missing(reference, catalog, opts)
  opts = opts or {}
  local out = {}
  for prof, set in pairs(reference or {}) do
    if not opts.profession or opts.profession == prof then
      for id, info in pairs(set) do
        if not (catalog and catalog[id]) then
          local i = type(info) == "table" and info or {}
          out[#out + 1] = { id = id, prof = prof, reqSkill = i.reqSkill, source = i.source, item = i.item,
            reagents = i.reagents }
        end
      end
    end
  end
  table.sort(out, function(a, b)
    if a.prof ~= b.prof then
      return a.prof < b.prof
    end
    return a.id < b.id
  end)
  return out
end

-- Kennzahlen je Beruf: { [Beruf] = { total, known, missing } }
function Reference.Summary(reference, catalog)
  local out = {}
  for prof, set in pairs(reference or {}) do
    local total, known = 0, 0
    for id in pairs(set) do
      total = total + 1
      if catalog and catalog[id] then
        known = known + 1
      end
    end
    out[prof] = { total = total, known = known, missing = total - known }
  end
  return out
end

return Reference
