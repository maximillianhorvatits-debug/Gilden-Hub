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
end)
