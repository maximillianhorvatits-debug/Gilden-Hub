-- Filter und Sortierung im Rezepte-Tab
local function load()
  local GH = {}
  assert(loadfile("GildenHub/Model/RecipeFilter.lua"))("GildenHub", GH)
  return GH.RecipeFilter
end

local function rows()
  return {
    { id = 1, name = "Heiltrank", prof = "Alchemie", quality = 1, ilvl = 10, reqLevel = 5, classID = 0, crafters = { "A" } },
    { id = 2, name = "Lederwams", prof = "Lederverarbeitung", quality = 2, ilvl = 40, reqLevel = 35, classID = 4,
      crafters = { "A", "B" }, canUse = false },
    { id = 3, name = "Rüstungsset", prof = "Lederverarbeitung", quality = 3, ilvl = 60, reqLevel = 55, classID = 4,
      crafters = { "B" } },
    { id = 4, name = "Unbekannt", prof = "Lederverarbeitung", crafters = { "C" } }, -- Gegenstandsdaten fehlen
    { id = 5, name = "Graue Kerze", prof = "Kochkunst", quality = 0, ilvl = 1, reqLevel = 0, classID = 15, crafters = {} },
  }
end

local function ids(list)
  local out = {}
  for i, r in ipairs(list) do out[i] = r.id end
  return out
end

describe("RecipeFilter", function()
  local RF
  before_each(function() RF = load() end)

  it("zeigt mit Standardfilter alles, nach Namen sortiert", function()
    local f = RF.Defaults()
    assert.is_false(RF.IsActive(f))
    assert.are.same({ 5, 1, 2, 3, 4 }, ids(RF.Apply(rows(), f, 60)))
  end)

  it("filtert nach Beruf und Gegenstandsart", function()
    local f = RF.Defaults()
    f.profession = "Lederverarbeitung"
    assert.are.same({ 2, 3, 4 }, ids(RF.Apply(rows(), f, 60)))
    f.classID = 4
    assert.are.same({ 2, 3 }, ids(RF.Apply(rows(), f, 60)))
  end)

  it("filtert nach Stufenreichweite, unbekannte bleiben sichtbar", function()
    local f = RF.Defaults()
    f.minLevel, f.maxLevel = 10, 50
    assert.is_true(RF.IsActive(f))
    assert.are.same({ 2, 4 }, ids(RF.Apply(rows(), f, 60)))
  end)

  it("Nur nutzbare prüft Stufe und CanUse", function()
    local f = RF.Defaults()
    f.usableOnly = true
    assert.are.same({ 5, 1, 4 }, ids(RF.Apply(rows(), f, 40)))
    assert.are.same({ 5, 1, 3, 4 }, ids(RF.Apply(rows(), f, 60)))
  end)

  it("filtert nach Seltenheit", function()
    local f = RF.Defaults()
    f.qualities[0], f.qualities[1] = false, false
    assert.are.same({ 2, 3, 4 }, ids(RF.Apply(rows(), f, 60)))
  end)

  it("sortiert nach Gegenstandsstufe, unbekannte immer am Ende", function()
    local f = RF.Defaults()
    f.sortKey = "ilvl"
    assert.are.same({ 5, 1, 2, 3, 4 }, ids(RF.Apply(rows(), f, 60)))
    f.descending = true
    assert.are.same({ 3, 2, 1, 5, 4 }, ids(RF.Apply(rows(), f, 60)))
  end)

  it("sortiert nach Stufe, Beruf, Herstellerzahl und Name absteigend", function()
    local f = RF.Defaults()
    f.sortKey = "reqLevel"
    assert.are.same({ 5, 1, 2, 3, 4 }, ids(RF.Apply(rows(), f, 60)))
    f.sortKey = "prof"
    assert.are.same({ 1, 5, 2, 3, 4 }, ids(RF.Apply(rows(), f, 60)))
    f.sortKey = "crafters"
    assert.are.same({ 5, 1, 3, 4, 2 }, ids(RF.Apply(rows(), f, 60)))
    f.sortKey, f.descending = "name", true
    assert.are.same({ 4, 3, 2, 1, 5 }, ids(RF.Apply(rows(), f, 60)))
  end)

  it("liest Stufen aus Textfeldern", function()
    assert.are.equal(12, RF.ParseLevel("12"))
    assert.is_nil(RF.ParseLevel(""))
    assert.is_nil(RF.ParseLevel("abc"))
  end)

  it("listet vorhandene Gegenstandsarten je Beruf", function()
    assert.are.same({ 0, 4, 15 }, RF.Classes(rows()))
    assert.are.same({ 4 }, RF.Classes(rows(), "Lederverarbeitung"))
  end)

  it("prüft Materialien gegen den Tascheninhalt", function()
    local bag = { [900] = 6, [901] = 1 }
    local count = function(id) return bag[id] or 0 end
    local ok, list = RF.Materials({ { 900, 6 }, { 901, 2 } }, count)
    assert.is_false(ok)
    assert.are.same({ itemID = 900, need = 6, have = 6, ok = true }, list[1])
    assert.are.same({ itemID = 901, need = 2, have = 1, ok = false }, list[2])
    assert.is_true((RF.Materials({ { 900, 4 } }, count)))
    local unknown, empty = RF.Materials(nil, count)
    assert.is_nil(unknown)
    assert.are.same({}, empty)
  end)

  it("Material vorhanden zeigt nur Rezepte mit genug Material", function()
    local list = rows()
    list[1].hasMaterials = true
    list[2].hasMaterials = false
    local f = RF.Defaults()
    f.materialsOnly = true
    assert.is_true(RF.IsActive(f))
    assert.are.same({ 1 }, ids(RF.Apply(list, f, 60)))
  end)

  it("filtert fehlende Rezepte nach Fertigkeit und Quelle", function()
    local list = {
      { id = 1, name = "A", reqSkill = 50, source = "t", crafters = {} },
      { id = 2, name = "B", reqSkill = 200, source = "vd", crafters = {} },
      { id = 3, name = "C", source = "", crafters = {} },
      { id = 4, name = "D", crafters = {} }, -- bekanntes Rezept: weder Fertigkeit noch Quelle
    }
    local f = RF.Defaults()
    f.minSkill = 100
    assert.are.same({ 2, 3, 4 }, ids(RF.Apply(list, f, 60)))
    f = RF.Defaults()
    f.sources.v = false
    assert.is_true(RF.IsActive(f))
    assert.are.same({ 1, 2, 3, 4 }, ids(RF.Apply(list, f, 60))) -- B hat noch Beute
    f.sources.d, f.sources.u = false, false
    assert.are.same({ 1, 4 }, ids(RF.Apply(list, f, 60)))
  end)
  it("rechnet Herstellungen und Materialbedarf für eine Auftragsmenge", function()
    assert.are.equal(1, RF.Crafts(1, nil))
    assert.are.equal(3, RF.Crafts(3, 1))
    assert.are.equal(2, RF.Crafts(5, 4))
    assert.are.equal(1, RF.Crafts(nil, 5))
    assert.are.same({ { 900, 12 }, { 901, 3 } }, RF.Scale({ { 900, 4 }, { 901, 1 } }, 3))
    assert.are.same({}, RF.Scale(nil, 2))
  end)
end)
