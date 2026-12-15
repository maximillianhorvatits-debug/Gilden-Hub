-- Einkaufsliste für laufende Aufträge (Model/Shopping.lua)
local helper = require("tests.helper")

describe("Shopping", function()
  local GH = helper.load()
  assert(loadfile("GildenHub/Model/Shopping.lua"))("GildenHub", GH)
  local Sh = GH.Shopping
  local me = "Pét Nat"
  local recipes = {
    [1] = { { { 900, 4 }, { 901, 1 } }, 1 },
    [2] = { { { 900, 2 } }, 5 }, -- 5 Stück je Herstellung
  }
  local function recipeOf(id)
    local r = recipes[id]
    if r then return r[1], r[2] end
  end
  local bag = { [900] = 5 }
  local function count(id) return bag[id] or 0 end

  it("zählt nur Aufträge, für die ich Material stelle", function()
    local orders = {
      a = { requester = "Anna", crafter = me, recipeId = 1, quantity = 2, materials = "crafter", status = "ANGENOMMEN" },
      b = { requester = "Anna", crafter = me, recipeId = 1, quantity = 9, materials = "customer", status = "ANGENOMMEN" },
      c = { requester = me, crafter = "Bernd", recipeId = 2, quantity = 6, materials = "customer", status = "OFFEN" },
      d = { requester = me, recipeId = 1, quantity = 9, materials = "customer", status = "UEBERGEBEN" },
      e = { requester = "Anna", crafter = me, recipeId = 1, quantity = 9, materials = "crafter", status = "OFFEN" },
      f = { requester = me, recipeId = 99, quantity = 1, materials = "customer", status = "OFFEN" },
    }
    local list, used, unknown = Sh.Build(orders, me, recipeOf, count)
    assert.equal(2, used)
    assert.equal(1, unknown)
    -- 900: 2x4 (a) + 2 Herstellungen x2 (c, 6 Stück bei Ertrag 5) = 12, 5 vorhanden
    assert.same({ itemID = 900, need = 12, have = 5, missing = 7 }, list[1])
    assert.same({ itemID = 901, need = 2, have = 0, missing = 2 }, list[2])
    local sum, noPrice = Sh.Cost(list, function(id) return id == 900 and 10 or nil end)
    assert.equal(70, sum)
    assert.equal(1, noPrice)
  end)

  it("vorhandenes Material kommt ans Ende", function()
    bag[901] = 50
    local orders = {
      a = { requester = "Anna", crafter = me, recipeId = 1, quantity = 1, materials = "crafter", status = "ANGENOMMEN" },
    }
    local list = Sh.Build(orders, me, recipeOf, count)
    assert.equal(0, list[2].missing)
    assert.equal(901, list[2].itemID)
  end)
end)
