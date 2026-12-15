-- AH-Preise: Quellen, Kosten, Gewinn, Formatierung (Model/Prices.lua)
local function load()
  local GH = {}
  assert(loadfile("GildenHub/Model/Prices.lua"))("GildenHub", GH)
  return GH.Prices
end

describe("Prices", function()
  local P
  before_each(function() P = load() end)

  it("ohne Quelle gibt es keinen Preis und keinen Fehler", function()
    assert.is_nil(P.Get(2318))
    assert.is_nil(P.Get(nil))
    assert.are.same({}, P.Available())
  end)

  it("erste verfügbare Quelle mit Preis gewinnt, Fehler werden geschluckt", function()
    P.Register("kaputt", function() error("boom") end)
    P.Register("aus", function() return 1 end, function() return false end)
    P.Register("leer", function() return nil end)
    P.Register("A", function(id) return id == 1 and 150.4 or nil end)
    P.Register("B", function() return 99 end)
    assert.are.same({ "kaputt", "leer", "A", "B" }, P.Available())
    local price, src = P.Get(1)
    assert.are.equal(150, price)
    assert.are.equal("A", src)
    price, src = P.Get(2)
    assert.are.equal(99, price)
    assert.are.equal("B", src)
  end)

  it("rechnet Materialkosten und Gewinn", function()
    local prices = { [10] = 100, [11] = 250 }
    local get = function(id) return prices[id] end
    local cost, list, missing = P.Cost({ { 10, 6 }, { 11, 2 } }, get)
    assert.are.equal(1100, cost)
    assert.are.equal(0, missing)
    assert.are.same({ itemID = 11, need = 2, unit = 250, total = 500 }, list[2])
    assert.are.equal(900, P.Profit(1000, 2, 1100, 0))
    assert.are.equal(-100, P.Profit(1000, 1, 1100, 0))
    local _
    cost, _, missing = P.Cost({ { 10, 1 }, { 12, 3 } }, get)
    assert.are.equal(100, cost)
    assert.are.equal(1, missing)
    assert.is_nil(P.Profit(1000, 1, cost, missing)) -- unvollständige Kosten: kein Gewinn
    assert.is_nil((P.Cost({ { 12, 1 } }, get)))
  end)

  it("formatiert Geld im WoW-Stil", function()
    assert.are.equal("1|cffffd700g|r 20|cffc7c7cfs|r 5|cffeda55fc|r", P.Format(12005))
    assert.are.equal("3|cffc7c7cfs|r", P.Format(300))
    assert.are.equal("0|cffeda55fc|r", P.Format(0))
    assert.are.equal("-5|cffeda55fc|r", P.Format(-5))
    assert.are.equal("-", P.Format(nil))
  end)
end)
