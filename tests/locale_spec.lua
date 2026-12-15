-- Prüft Sprachauswahl und Vollständigkeit der Locale-Tabellen.
local function loadAddonFile(path, GH)
  local chunk = assert(loadfile(path))
  return chunk("GildenHub", GH)
end

describe("Locale", function()
  local GH, Locale

  before_each(function()
    GH = {}
    loadAddonFile("GildenHub/Locales/enUS.lua", GH)
    loadAddonFile("GildenHub/Locales/deDE.lua", GH)
    Locale = loadAddonFile("GildenHub/Model/Locale.lua", GH)
  end)

  it("nimmt Deutsch bei deutschem Client und auto", function()
    assert.are.equal("deDE", Locale.Resolve("auto", "deDE"))
  end)

  it("nimmt Englisch bei anderem Client und auto", function()
    assert.are.equal("enUS", Locale.Resolve("auto", "frFR"))
    assert.are.equal("enUS", Locale.Resolve(nil, "enUS"))
  end)

  it("respektiert eine feste Einstellung", function()
    assert.are.equal("enUS", Locale.Resolve("enUS", "deDE"))
    assert.are.equal("deDE", Locale.Resolve("deDE", "enUS"))
  end)

  it("deDE hat jeden Schlüssel aus enUS und keine zusätzlichen", function()
    for key in pairs(GH.locales.enUS) do
      assert.is_string(GH.locales.deDE[key], "fehlt in deDE: " .. key)
    end
    for key in pairs(GH.locales.deDE) do
      assert.is_string(GH.locales.enUS[key], "nur in deDE: " .. key)
    end
  end)

  it("Proxy folgt der aktiven Sprache und fällt auf enUS und Schlüssel zurück", function()
    local lang = "deDE"
    local L = Locale.NewProxy({ enUS = { A = "a", B = "b" }, deDE = { A = "ä" } }, function() return lang end)
    assert.are.equal("ä", L.A)
    assert.are.equal("b", L.B)
    assert.are.equal("MISSING", L.MISSING)
    lang = "enUS"
    assert.are.equal("a", L.A)
  end)

  it("Proxy ist schreibgeschützt", function()
    local L = Locale.NewProxy({ enUS = {} }, function() return "enUS" end)
    assert.has_error(function() L.X = 1 end)
  end)
end)
