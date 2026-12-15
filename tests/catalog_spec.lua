-- Berufe- und Rezeptsichten der Gilde
local helper = require("tests.helper")

local function setup()
  local ns = helper.load()
  assert(loadfile("GildenHub/Model/Catalog.lua"))("GildenHub", ns)
  local store = ns.Store.New(nil)
  local chars = store.db.chars
  chars["Anna Beispiel"] = { online = false, hasAddon = true, class = "MAGE", professions = {
    Alchemie = { skill = 300, max = 300, recipes = { 1, 2, 3 } },
  } }
  chars["Bernd Test"] = { online = true, hasAddon = true, professions = {
    Alchemie = { skill = 150, max = 225, recipes = { 2 } },
    Kochkunst = { skill = 80, max = 150, recipes = { 10 } },
  } }
  chars["Carla Weg"] = { inGuild = false, hasAddon = true, professions = {
    Alchemie = { skill = 300, max = 300, recipes = { 4 } },
    Schmiedekunst = { skill = 1, max = 75, recipes = {} },
  } }
  chars["Dora Ohne"] = { online = true, professions = {} }
  local info = {
    [1] = { name = "Heiltrank", item = 101, prof = "Alchemie" },
    [2] = { name = "Manatrank", item = 102, prof = "Alchemie" },
    [3] = { name = "Großer Heiltrank", item = 101, prof = "Alchemie" },
    [10] = { name = "Brot", item = 200, prof = "Kochkunst" },
  }
  return ns.Catalog, store, info
end

describe("Catalog", function()
  it("listet Berufe aktiver Mitglieder", function()
    local C, store = setup()
    assert.are.same({ "Alchemie", "Kochkunst" }, C.Professions(store))
  end)

  it("sortiert Charaktere eines Berufs nach Skill", function()
    local C, store = setup()
    local rows = C.ByProfession(store, "Alchemie")
    assert.are.equal(2, #rows)
    assert.are.equal("Anna Beispiel", rows[1].name)
    assert.are.equal(3, rows[1].recipes)
    assert.are.equal("Bernd Test", rows[2].name)
  end)

  it("baut den Katalog mit Online-Mitgliedern zuerst", function()
    local C, store = setup()
    local cat = C.Build(store)
    assert.are.same({ "Bernd Test", "Anna Beispiel" }, cat[2].crafters)
    assert.is_nil(cat[4]) -- nur von Ausgetretenen
    assert.are.equal("Kochkunst", cat[10].prof)
  end)

  it("sucht nach Rezeptname, Charakter und Beruf", function()
    local C, store, info = setup()
    local function ids(rows)
      local out = {}
      for i, r in ipairs(rows) do out[i] = r.id end
      return out
    end
    assert.are.same({ 3, 1 }, ids(C.Search(store, info, nil, { query = "heil" })))
    assert.are.same({ 10, 2 }, ids(C.Search(store, info, nil, { query = "bernd" })))
    assert.are.same({ 10 }, ids(C.Search(store, info, nil, { profession = "Kochkunst" })))
    assert.are.equal(4, #C.Search(store, info, nil, {}))
  end)

  it("nutzt den Rückfall für unbekannte Namen", function()
    local C, store = setup()
    local rows = C.Search(store, {}, function(id) return id == 2 and "Spruch 2" or nil end, { query = "spruch" })
    assert.are.equal(1, #rows)
    assert.are.equal("#1", C.RecipeName(1, {}, nil))
  end)

  it("findet Hersteller eines Gegenstands", function()
    local C, store, info = setup()
    local idx = C.ItemIndex(info)
    assert.are.same({ "Anna Beispiel" }, C.CraftersForItem(store, idx, 101))
    assert.are.same({ "Bernd Test", "Anna Beispiel" }, C.CraftersForItem(store, idx, 102))
    assert.are.same({}, C.CraftersForItem(store, idx, 999))
  end)
end)
