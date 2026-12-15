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
