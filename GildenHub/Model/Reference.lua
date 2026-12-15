-- GildenHub – Model/Reference.lua
-- Referenzliste aller Rezepte je Beruf und „fehlende“ Rezepte (SPEC F3). Reine Logik.
--
-- Quellen werden registriert und zusammengeführt (Vereinigung):
--   * "scan": Gesamtliste aus dem Berufsfenster (GetAllRecipeIDs, gelernt + ungelernt).
--     Enthält in Forever auch Retail-Rezepte; die haben categoryID 0 bzw. keine Kategorie
--     und werden verworfen. Deckt nur Berufe ab, deren Fenster jemand geöffnet hat.
--   * später weitere (z. B. eine mitgelieferte Datenbank).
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
          out[#out + 1] = { id = id, prof = prof, reqSkill = i.reqSkill, source = i.source }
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
