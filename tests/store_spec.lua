local GH = require("helper").load()
local Store = GH.Store

describe("Store.Init", function()
  it("legt eine neue DB mit Standardwerten an", function()
    local db = Store.Init(nil)
    assert.equal(Store.DB_VERSION, db.dbVersion)
    assert.equal(2, db.config.officerRankIndex)
    assert.same({}, db.chars)
    assert.same({}, db.orders)
  end)

  it("ergänzt fehlende Felder, ohne vorhandene zu überschreiben", function()
    local db = Store.Init({ dbVersion = 1, config = { officerRankIndex = 3 }, chars = { X = {} } })
    assert.equal(3, db.config.officerRankIndex)
    assert.equal("auto", db.config.language)
    assert.is_false(db.config.minimap.hide)
    assert.is_table(db.chars.X)
  end)

  it("führt Migrationen der Reihe nach aus", function()
    local calls = {}
    local saved = Store.Migrations
    local savedVersion = Store.DB_VERSION
    Store.Migrations = {
      [2] = function(db) calls[#calls + 1] = 2; db.renamed = db.old; db.old = nil end,
      [3] = function() calls[#calls + 1] = 3 end,
    }
    Store.DB_VERSION = 3
    local db = Store.Init({ dbVersion = 1, old = "x" })
    Store.Migrations, Store.DB_VERSION = saved, savedVersion
    assert.same({ 2, 3 }, calls)
    assert.equal("x", db.renamed)
    assert.equal(3, db.dbVersion)
  end)

  it("fasst eine DB einer neueren Version nicht an", function()
    local db = Store.Init({ dbVersion = 99, chars = { A = { level = 5 } } })
    assert.equal(99, db.dbVersion)
    assert.equal(5, db.chars.A.level)
  end)
end)

describe("Store Roster", function()
  it("übernimmt Roster und markiert Ausgetretene", function()
    local s = Store.New()
    s:UpdateRoster({
      { name = " Aria  Sturmwind", class = "MAGE", level = 38, rankIndex = 4, online = true },
      { name = "Bern Eisen", class = "WARRIOR", level = 60, rankIndex = 1, online = false, lastSeen = 50 },
    }, 1000)
    local a = s:GetChar("Aria Sturmwind")
    assert.equal("MAGE", a.class)
    assert.equal(1000, a.lastSeen)
    assert.equal(50, s:GetChar("Bern Eisen").lastSeen)
    assert.same({ "Aria Sturmwind", "Bern Eisen" }, s:CharNames())

    s:UpdateRoster({ { name = "Bern Eisen", online = true } }, 2000)
    assert.is_false(s:GetChar("Aria Sturmwind").inGuild)
    assert.is_true(s:GetChar("Bern Eisen").inGuild)
    -- online zuerst
    assert.same({ "Bern Eisen", "Aria Sturmwind" }, s:CharNames())
  end)

  it("ignoriert ungültige Namen", function()
    local s = Store.New()
    s:UpdateRoster({ { name = "" }, { name = nil } }, 1)
    assert.same({}, s:CharNames())
  end)
end)

describe("Store Berufe", function()
  local me = "Aria Sturmwind"

  it("speichert Scans kompakt und zählt rev hoch", function()
    local s = Store.New()
    assert.is_true(s:SetOwnProfession(me, "Schmiedekunst", { skill = 150, max = 225, recipes = { 3, 1, 2, 2, "x" } }))
    local p = s:GetChar(me).professions["Schmiedekunst"]
    assert.same({ 1, 2, 3 }, p.recipes)
    assert.equal(1, p.rev)
    assert.equal(1, s:GetChar(me).dataRev)
    -- identischer Scan: keine Änderung
    assert.is_false(s:SetOwnProfession(me, "Schmiedekunst", { skill = 150, max = 225, recipes = { 1, 2, 3 } }))
    assert.equal(1, p.rev)
  end)

  it("lehnt Teil-Scans ab", function()
    local s = Store.New()
    local many = {}
    for i = 1, 100 do many[i] = i end
    s:SetOwnProfession(me, "Alchemie", { skill = 200, max = 225, recipes = many })
    local changed, why = s:SetOwnProfession(me, "Alchemie", { skill = 201, recipes = { 1, 2, 3 } })
    assert.is_false(changed)
    assert.equal("partial", why)
    local p = s:GetChar(me).professions["Alchemie"]
    assert.equal(100, #p.recipes)
    assert.equal(200, p.skill) -- auch der Skill des abgelehnten Scans wird nicht übernommen
  end)

  it("erlaubt kleine Abweichungen und force", function()
    local s = Store.New()
    local many = {}
    for i = 1, 10 do many[i] = i end
    s:SetOwnProfession(me, "Alchemie", { recipes = many })
    assert.is_true(s:SetOwnProfession(me, "Alchemie", { recipes = { 1, 2, 3, 4, 5, 6, 7, 8, 9 } }))
    assert.is_true(s:SetOwnProfession(me, "Alchemie", { recipes = { 1 } }, { force = true }))
  end)

  it("behält Rezepte bei Scans ohne Rezeptliste", function()
    local s = Store.New()
    s:SetOwnProfession(me, "Angeln", { skill = 10, max = 75, recipes = { 5 } })
    assert.is_true(s:SetOwnProfession(me, "Angeln", { skill = 20, max = 75 }))
    assert.same({ 5 }, s:GetChar(me).professions["Angeln"].recipes)
  end)

  it("erlaubt beliebige Berufsnamen (Camp-Rezepte)", function()
    local s = Store.New()
    assert.is_true(s:SetOwnProfession(me, "Kürschnerei", { skill = 1, max = 75, recipes = { 9001 } }))
    assert.is_true(s:Knows(me, 9001))
  end)

  it("übernimmt fremde Daten nur mit höherer rev", function()
    local s = Store.New()
    assert.is_true(s:ApplyRemoteProfession("Bern Eisen", "Schmiedekunst", { skill = 100, max = 150, recipes = { 7 }, rev = 3 }))
    assert.is_false(s:ApplyRemoteProfession("Bern Eisen", "Schmiedekunst", { skill = 1, recipes = {}, rev = 3 }))
    assert.is_false(s:ApplyRemoteProfession("Bern Eisen", "Schmiedekunst", { skill = 1, recipes = {}, rev = 2 }))
    assert.is_true(s:ApplyRemoteProfession("Bern Eisen", "Schmiedekunst", { skill = 110, max = 150, rev = 4 }))
    local p = s:GetChar("Bern Eisen").professions["Schmiedekunst"]
    assert.equal(110, p.skill)
    assert.same({ 7 }, p.recipes) -- PROF ohne Rezepte behält die alten
    assert.is_true(s:GetChar("Bern Eisen").hasAddon)
    assert.is_false(s:ApplyRemoteProfession("Bern Eisen", "Schmiedekunst", { skill = 1 })) -- ohne rev
  end)

  it("baut Katalog und fehlende Rezepte", function()
    local s = Store.New()
    s:UpdateRoster({ { name = "A", online = false }, { name = "B", online = true } }, 1)
    s:SetOwnProfession("A", "X", { recipes = { 1, 2 } })
    s:SetOwnProfession("B", "X", { recipes = { 2, 3 } })
    local cat = s:BuildCatalog()
    assert.same({ "A" }, cat[1])
    assert.same({ "B", "A" }, cat[2]) -- online zuerst
    assert.same({ "B", "A" }, s:WhoKnows(2))
    assert.same({ 4, 5 }, s:MissingRecipes({ 5, 1, 2, 3, 4 }))
  end)

  it("entfernt verlernte Berufe", function()
    local s = Store.New()
    s:SetOwnProfession(me, "X", { recipes = { 1 } })
    local rev = s:GetChar(me).dataRev
    assert.is_true(s:RemoveOwnProfession(me, "X"))
    assert.is_nil(s:GetChar(me).professions.X)
    assert.equal(rev + 1, s:GetChar(me).dataRev)
    assert.is_false(s:RemoveOwnProfession(me, "X"))
  end)
end)
