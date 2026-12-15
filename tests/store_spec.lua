-- Prüft Standardwerte und Migrationen von GildenHubDB.
local function loadStore()
  return assert(loadfile("GildenHub/Model/Store.lua"))("GildenHub", {})
end

describe("Store.Init", function()
  local Store

  before_each(function()
    Store = loadStore()
  end)

  it("legt bei nil eine vollständige DB an", function()
    local db = Store.Init(nil)
    assert.are.equal(Store.DB_VERSION, db.dbVersion)
    assert.are.equal("auto", db.config.language)
    assert.are.equal(2, db.config.officerRankIndex)
    assert.is_false(db.config.minimap.hide)
    assert.are.same({}, db.chars)
    assert.are.same({}, db.orders)
  end)

  it("behält vorhandene Werte und ergänzt fehlende", function()
    local db = Store.Init({
      dbVersion = 1,
      config = { language = "enUS", minimap = { hide = true, minimapPos = 200 } },
      chars = { ["Anna Beispiel"] = { level = 10 } },
    })
    assert.are.equal("enUS", db.config.language)
    assert.is_true(db.config.minimap.hide)
    assert.are.equal(200, db.config.minimap.minimapPos)
    assert.are.equal(2, db.config.officerRankIndex)
    assert.are.equal(10, db.chars["Anna Beispiel"].level)
    assert.are.same({}, db.orders)
  end)

  it("hebt eine DB ohne dbVersion auf die aktuelle Version", function()
    local db = Store.Init({ config = {} })
    assert.are.equal(Store.DB_VERSION, db.dbVersion)
  end)

  it("führt Migrationen der Reihe nach aus", function()
    Store.DB_VERSION = 3
    local calls = {}
    Store.migrations[2] = function(db) calls[#calls + 1] = 2; db.x = 1; return db end
    Store.migrations[3] = function(db) calls[#calls + 1] = 3; db.x = db.x + 1; return db end
    local db = Store.Init({ dbVersion = 1 })
    assert.are.same({ 2, 3 }, calls)
    assert.are.equal(2, db.x)
    assert.are.equal(3, db.dbVersion)
  end)

  it("verwirft Daten einer neueren Version nicht", function()
    local db, note = Store.Init({ dbVersion = 99, chars = { A = { level = 1 } } })
    assert.are.equal("newer", note)
    assert.are.equal(99, db.dbVersion)
    assert.are.equal(1, db.chars.A.level)
    assert.are.equal("auto", db.config.language)
  end)
end)

-- Roster, Berufe, Katalog (lädt alle Model-Dateien)
local GH = require("helper").load()
local Store = GH.Store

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

describe("Store:SetOwnProfession skillLine", function()
  it("speichert die skillLine und zählt Änderungen", function()
    local ns = require("tests.helper").load()
    local store = ns.Store.New(nil)
    assert.is_true(store:SetOwnProfession("Pét Nat", "Alchemie", { skill = 1, max = 75, skillLine = 171 }))
    local p = store:GetChar("Pét Nat").professions["Alchemie"]
    assert.are.equal(171, p.skillLine)
    assert.is_false(store:SetOwnProfession("Pét Nat", "Alchemie", { skill = 1, max = 75, skillLine = 171 }))
  end)
end)

describe("Store:LocalizeProfessions", function()
  it("benennt Berufe anderssprachiger Clients per Skill-Line um", function()
    local ns = require("tests.helper").load()
    local store = ns.Store.New(nil)
    store:ApplyRemoteChar("Amphé Térriné", { r = 3, f = {
      Blacksmithing = { s = 100, m = 150, l = 164, r = 2, i = { 2661 } },
      Unbekannt = { s = 1, m = 75, r = 1, i = {} },
    } })
    local c = store:GetChar("Amphé Térriné")
    c.professions.Schmiedekunst = { skill = 1, max = 75, skillLine = 164, rev = 1, recipes = {} } -- älterer Stand
    assert.are.equal(1, store:LocalizeProfessions({ [164] = "Schmiedekunst" }))
    assert.is_nil(c.professions.Blacksmithing)
    assert.are.equal(100, c.professions.Schmiedekunst.skill) -- höhere rev gewinnt
    assert.is_truthy(c.professions.Unbekannt)
    assert.are.equal(0, store:LocalizeProfessions({ [164] = "Schmiedekunst" }))
  end)
end)

describe("Store Wunschliste", function()

  it("Wunsch an/aus erhöht dataRev und reist im Schnappschuss mit", function()
    local s = Store.New()
    local me = "Aria Sturmwind"
    s:EnsureChar(me)
    assert.is_true(s:ToggleWish(me, 2661))
    assert.is_true(s:IsWished(me, 2661))
    assert.equal(1, s:GetChar(me).dataRev)
    local snap = s:CharSnapshot(me)
    assert.same({ 2661 }, snap.w)
    -- beim anderen ankommen
    local other = Store.New()
    assert.is_true(other:ApplyRemoteChar(me, snap))
    assert.same({ me }, other:WishedBy(2661))
    assert.same({ [2661] = 1 }, other:WishCounts())
    -- wieder weg: neuer Stand ohne w
    assert.is_false(s:ToggleWish(me, 2661))
    snap = s:CharSnapshot(me)
    assert.is_nil(snap.w)
    assert.is_true(other:ApplyRemoteChar(me, snap))
    assert.same({}, other:WishedBy(2661))
  end)

  it("prüft empfangene Wünsche", function()
    assert.is_nil((Store.CleanSnapshot({ r = 1, f = {}, w = "x" })))
    local many = {}
    for i = 1, Store.SYNC_MAX_WISHES + 1 do many[i] = i end
    assert.is_nil((Store.CleanSnapshot({ r = 1, f = {}, w = many })))
    assert.same({ 3, 5 }, Store.CleanSnapshot({ r = 1, f = {}, w = { 5, 3, 3, "y" } }).w)
  end)
end)

describe("Store Twinks", function()
  local function roster(s, names)
    local entries = {}
    for i, n in ipairs(names) do entries[i] = { name = n, rankIndex = 4 } end
    s:UpdateRoster(entries, 0)
  end

  it("kennt eigene Charaktere des Accounts und teilt sie im Schnappschuss", function()
    local s = Store.New()
    roster(s, { "Pét Nat", "Amphé Térriné", "Anna Beispiel" })
    assert.is_true(s:RegisterOwnChar("Pét Nat"))
    assert.same({ "Pét Nat" }, s:OwnChars())
    assert.is_nil(s:CharSnapshot("Pét Nat").a) -- allein: nichts zu teilen
    assert.is_true(s:RegisterOwnChar("Amphé Térriné"))
    assert.same({ "Amphé Térriné", "Pét Nat" }, s:OwnChars())
    assert.equal("Pét Nat", s:MainOf("Amphé Térriné"))
    local snap = s:CharSnapshot("Amphé Térriné")
    assert.same({ "Amphé Térriné", "Pét Nat" }, snap.a)
    assert.equal("Pét Nat", snap.mn)
    assert.is_false(s:RegisterOwnChar("Pét Nat")) -- nichts geändert
    assert.is_true(s:SetMain("Amphé Térriné"))
    assert.equal("Amphé Térriné", s:MainOf("Pét Nat"))
    assert.is_false(s:SetMain("Anna Beispiel"))
  end)

  it("fremde Twinks gelten erst, wenn sich beide nennen", function()
    local s = Store.New()
    local a = { "Bernd Test", "Bernd Zwei" }
    s:ApplyRemoteChar("Bernd Test", { r = 1, f = {}, a = a, mn = "Bernd Test" })
    assert.same({ "Bernd Test" }, s:LinkedChars("Bernd Test"))
    assert.equal("Bernd Zwei", s:MainOf("Bernd Zwei"))
    s:ApplyRemoteChar("Bernd Zwei", { r = 1, f = {}, a = a, mn = "Bernd Test" })
    assert.same({ "Bernd Test", "Bernd Zwei" }, s:LinkedChars("Bernd Zwei"))
    assert.equal("Bernd Test", s:MainOf("Bernd Zwei"))
    -- Fremder behauptet, Twink von Bernd zu sein: Bernd nennt ihn nicht
    s:ApplyRemoteChar("Carla Muster", { r = 1, f = {}, a = { "Carla Muster", "Bernd Test" }, mn = "Bernd Test" })
    assert.equal("Carla Muster", s:MainOf("Carla Muster"))
    assert.same({ "Bernd Test", "Bernd Zwei" }, s:LinkedChars("Bernd Test"))
    assert.is_nil((Store.CleanSnapshot({ r = 1, f = {}, a = "x" })))
  end)
end)
