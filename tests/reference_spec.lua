-- Referenzliste und fehlende Rezepte (Model/Reference.lua)
local function load()
  local GH = {}
  assert(loadfile("GildenHub/Model/Reference.lua"))("GildenHub", GH)
  return GH.Reference
end

describe("Reference", function()
  local R
  before_each(function() R = load() end)

  it("verwirft Retail-Rezepte (Kategorie 0 oder unbekannt)", function()
    local ref = R.FromScans(
      { Leder = { 1, 2, 3, 4 } },
      { [1] = { cat = 10 }, [2] = { cat = 0 }, [3] = {}, [5] = { cat = 11 } })
    assert.are.same({ [1] = true }, ref.Leder)
  end)

  it("führt Quellen zusammen und behält Zusatzinfos", function()
    R.Register("a", function() return { Leder = { [1] = true, [2] = true } } end)
    R.Register("b", function() return { Leder = { [2] = { reqSkill = 50, source = "trainer" } }, Koch = { [9] = true } } end)
    R.Register("kaputt", function() error("x") end)
    local merged, counts = R.Merge()
    assert.are.same({ reqSkill = 50, source = "trainer" }, merged.Leder[2])
    assert.is_true(merged.Leder[1])
    assert.is_true(merged.Koch[9])
    assert.are.equal(2, counts.a)
    assert.are.equal("Fehler", counts.kaputt)
    -- gleiche Quelle erneut registrieren ersetzt sie
    R.Register("a", function() return {} end)
    assert.are.equal(3, #R.sources)
  end)

  it("fehlend = Referenz minus Gildenkatalog", function()
    local ref = { Leder = { [1] = true, [2] = { reqSkill = 50 }, [3] = true }, Koch = { [9] = true } }
    local catalog = { [1] = { "Anna" }, [9] = { "Bernd" } }
    local missing = R.Missing(ref, catalog)
    assert.are.equal(2, #missing)
    assert.are.same({ id = 2, prof = "Leder", reqSkill = 50 }, missing[1])
    assert.are.equal(3, missing[2].id)
    assert.are.equal(0, #R.Missing(ref, catalog, { profession = "Koch" }))
    assert.are.same({ total = 3, known = 1, missing = 2 }, R.Summary(ref, catalog).Leder)
  end)

  it("liest die mitgelieferte Liste und benennt Berufe wie im Spiel", function()
    local names = R.ProfessionNames({ professions = { Lederverarbeitung = { skillLine = 165 } } }, "enUS")
    assert.are.equal("Lederverarbeitung", names[165]) -- Name aus dem Spiel gewinnt
    assert.are.equal("Cooking", names[185])
    local ref = R.FromData({ [165] = { [2149] = { 1, 2302, "ta", { 2318, 2, 2320, 1 } }, [9] = { 0, 0, "", {} } } }, names)
    local e = ref.Lederverarbeitung[2149]
    assert.are.same({ { 2318, 2 }, { 2320, 1 } }, e.reagents)
    assert.are.equal(2302, e.item)
    assert.are.equal("ta", e.source)
    assert.is_nil(ref.Lederverarbeitung[9].reqSkill)
  end)

  it("Berufsnamen: Client-Sprache, eigener Charakter gewinnt, bekannte Rezepte zählen zur Referenz", function()
    local names = R.ProfessionNames(nil, "deDE")
    assert.are.equal("Schmiedekunst", names[164])
    local known = R.FromChars({ A = { professions = { Schmiedekunst = { recipes = { 5, 6 } } } } })
    assert.are.same({ [5] = true, [6] = true }, known.Schmiedekunst)
  end)

  it("mitgelieferte Daten sind gültig", function()
    local GH = {}
    assert(loadfile("GildenHub/Data/Recipes.lua"))("GildenHub", GH)
    local n = 0
    for skillLine, set in pairs(GH.RecipeData.recipes) do
      assert.is_truthy(R.NAMES[skillLine])
      for id, r in pairs(set) do
        n = n + 1
        assert.is_number(id)
        assert.is_number(r[1])
        assert.is_string(r[3])
        assert.are.equal(0, #r[4] % 2)
      end
    end
    assert.is_true(n > 1000)
  end)
end)
