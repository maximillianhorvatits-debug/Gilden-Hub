-- Erzeugt GildenHub/Data/Recipes.lua aus den Forever-Daten von LibProfessionDB (MIT).
-- Aufruf (Lua 5.1, im Repo-Ordner):
--   lua5.1 tools/build_recipes.lua <Pfad zu ProfessionDB/Data/Forever/_core> <Versionstext> > GildenHub/Data/Recipes.lua
-- Die Dateien werden in einer Sandbox geladen: nur Tabellen, keine Spiel-API.
--
-- Aufgenommen wird ein Rezept, wenn es nicht als „nie eingeführt“ markiert ist und
--   * eine bekannte Quelle hat (Lehrer, Händler, Quest, Behälter, Beute) oder automatisch gelernt wird, oder
--   * eine Forever-eigene ID hat (>= 1.000.000). Für diese gibt es meist keine Quellendaten, im Spiel
--     wurden sie aber gelernt (z. B. „Lederstulpen des Schleichers“, Lager-Rezepte).
-- Klassische IDs ohne Quelle bleiben draußen (meist spätere Erweiterungen, nie in Forever).

local dir, version = arg[1], arg[2] or "?"
assert(dir, "Pfad zu Data/Forever/_core fehlt")

local D = { core = {}, sources = {}, hidden = {}, acquire = {}, borrowed = {} }
local lib = {}
function lib:IsGameVersion() return true end
function lib:LoadCore(prof, t)
  D.core[prof] = D.core[prof] or {}
  for k, v in pairs(t) do D.core[prof][k] = v end
end
function lib:LoadSources(t)
  for k, v in pairs(t) do
    local cur = D.sources[k] or {}
    for kk, vv in pairs(v) do cur[kk] = vv end
    D.sources[k] = cur
  end
end
function lib:LoadHiddenRecipes(t) for k in pairs(t) do D.hidden[k] = true end end
function lib:LoadAcquireMethods(t) for k, v in pairs(t) do D.acquire[k] = v end end
function lib:LoadBorrowed(field, _, ids)
  D.borrowed[field] = D.borrowed[field] or {}
  for _, id in ipairs(ids) do D.borrowed[field][id] = true end
end
setmetatable(lib, { __index = function() return function() end end })

local env = { LibStub = function() return lib end, pairs = pairs, ipairs = ipairs }
local files = { "Alchemy", "Blacksmithing", "Cooking", "Enchanting", "Engineering", "Firstaid", "Fishing",
  "Herbalism", "Leatherworking", "Mining", "Skinning", "Tailoring", "HiddenRecipes", "AcquireMethods",
  "Sources", "VendorSources" }
for _, f in ipairs(files) do
  local chunk = assert(loadfile(dir .. "/" .. f .. ".lua"))
  setfenv(chunk, env)
  chunk()
end

-- Quellenarten in fester Reihenfolge: t Lehrer, v Händler, q Quest, c Behälter, d Beute, a automatisch
local KINDS = { "t", "v", "q", "c", "d" }
local function kinds(id)
  local s, out = D.sources[id], ""
  for _, k in ipairs(KINDS) do
    if s and s[k] then out = out .. k end
  end
  if (D.acquire[id] or 0) > 0 then out = out .. "a" end
  return out
end

local profs = {}
for prof in pairs(D.core) do profs[#profs + 1] = prof end
table.sort(profs)

local out = {}
local function w(s) out[#out + 1] = s end
w("-- GildenHub – Data/Recipes.lua")
w("-- Referenzliste aller erlernbaren Forever-Rezepte je Beruf (Skill-Line-ID) für die Ansicht „Fehlend“.")
w("-- AUTOMATISCH ERZEUGT mit tools/build_recipes.lua – nicht von Hand bearbeiten.")
w("-- Quelle: LibProfessionDB " .. version .. " (Data/Forever)")
w("--   https://www.curseforge.com/wow/addons/libprofessiondb")
w("--   MIT License, Copyright (c) 2026 Pimptasty")
w("--   Liste nie eingeführter Rezepte dort abgeleitet aus AllTheThings (MIT).")
w("--   Permission is hereby granted, free of charge, to any person obtaining a copy of this software and")
w("--   associated documentation files (the \"Software\"), to deal in the Software without restriction,")
w("--   including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense,")
w("--   and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so,")
w("--   subject to the following conditions: The above copyright notice and this permission notice shall be")
w("--   included in all copies or substantial portions of the Software.")
w("--   THE SOFTWARE IS PROVIDED \"AS IS\", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED.")
w("--")
w("-- Format: recipes[SkillLine][RezeptID] = { Fertigkeit, hergestellter Gegenstand, Quellen, { Material, Anzahl, ... } }")
w("-- Quellen: t Lehrer, v Händler, q Quest, c Behälter, d Beute, a automatisch. Fast alle Quellen")
w("-- stammen aus Vanilla-Daten und sind für Forever unbestätigt (nur Händler sind eigene Forever-Daten).")
w("")
w("local _, GH = ...")
w("GH = GH or {}")
w("")
w("GH.RecipeData = {")
w(string.format("  version = %q,", version))
w("  recipes = {")
local total = 0
for _, prof in ipairs(profs) do
  local t = D.core[prof]
  local ids = {}
  for id in pairs(t) do
    if not D.hidden[id] and (id >= 1000000 or D.sources[id] or (D.acquire[id] or 0) > 0) then
      ids[#ids + 1] = id
    end
  end
  table.sort(ids)
  w(string.format("    [%d] = {", prof))
  for _, id in ipairs(ids) do
    local r = t[id]
    local reag = {}
    local rids = {}
    for rid in pairs(r.reagents or {}) do rids[#rids + 1] = rid end
    table.sort(rids)
    for _, rid in ipairs(rids) do
      reag[#reag + 1] = rid .. "," .. r.reagents[rid]
    end
    w(string.format("      [%d] = { %d, %d, %q, { %s } },", id, r.requiredSkill or 0, r.craftedItemId or 0,
      kinds(id), table.concat(reag, ",")))
  end
  w("    },")
  total = total + #ids
end
w("  },")
w("}")
w(string.format("-- %d Rezepte", total))
io.write(table.concat(out, "\n"), "\n")
