-- Gildenbank-Übersicht (Model/GuildBank.lua)
local helper = require("tests.helper")

describe("GuildBank", function()
  local GH = helper.load()
  assert(loadfile("GildenHub/Model/GuildBank.lua"))("GildenHub", GH)
  local B = GH.GuildBank

  it("fasst Plätze je Gegenstand zusammen", function()
    local slots = { [1] = { 900, 20 }, [5] = { 901, 1 }, [7] = { 900, 5 } }
    assert.same({ { 900, 25 }, { 901, 1 } }, B.Aggregate(slots, 98))
  end)

  it("neuerer Stand gewinnt, kaputte Daten werden abgelehnt", function()
    local bank = { tabs = {} }
    assert.is_true(B.Merge(bank, 1, { name = "Mats", items = { { 900, 25 } }, at = 100, by = "Anna" }))
    assert.is_false(B.Merge(bank, 1, { name = "Mats", items = { { 900, 1 } }, at = 90, by = "Bernd" }))
    assert.is_false(B.Merge(bank, 1, { name = "Mats", items = { { 900, -1 } }, at = 200 }))
    assert.is_false(B.Merge(bank, 9, { items = {}, at = 200 }))
    assert.is_true(B.Merge(bank, 2, { name = "Ausrüstung", items = { { 900, 5 }, { 902, 1 } }, at = 150, by = "Bernd" }))
    assert.is_true(B.Merge(bank, 0, { items = {}, m = 12345, at = 150, by = "Bernd" }))
    assert.equal(12345, bank.money.m)
    local totals = B.Totals(bank)
    assert.same({ count = 30, tabs = { [1] = 25, [2] = 5 } }, totals[900])
    assert.same({ ["1"] = 100, ["2"] = 150, ["0"] = 150 }, B.Digest(bank))
    local lo, hi, by = B.Age(bank)
    assert.same({ 100, 150, "Bernd" }, { lo, hi, by })
    local names = { [900] = "Leichtes Leder", [902] = "Zauberstab" }
    local rows = B.Rows(bank, function(id) return names[id] end, "leder")
    assert.equal(1, #rows)
    assert.equal(30, rows[1].count)
    assert.equal(2, #B.Rows(bank, function(id) return names[id] end))
  end)

  it("erkennt gleichen Inhalt", function()
    local a = { name = "x", items = { { 1, 2 } } }
    assert.is_true(B.SameContent(a, { name = "x", items = { { 1, 2 } } }))
    assert.is_false(B.SameContent(a, { name = "x", items = { { 1, 3 } } }))
    assert.is_false(B.SameContent(nil, a))
  end)
end)
