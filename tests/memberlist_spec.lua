-- Filter und Sortierung für den Mitglieder-Tab
local function load()
  local GH = {}
  assert(loadfile("GildenHub/Model/Names.lua"))("GildenHub", GH)
  assert(loadfile("GildenHub/Model/MemberList.lua"))("GildenHub", GH)
  return GH.MemberList
end

local NOW = 1800000000

local function chars()
  return {
    ["Anna Beispiel"] = { class = "MAGE", level = 60, rankIndex = 0, online = true, lastSeen = NOW, hasAddon = true },
    ["Bernd von Testhausen"] = { class = "WARRIOR", level = 42, rankIndex = 1, online = false, lastSeen = NOW - 7200 },
    ["Carla Muster"] = { class = "PRIEST", level = 12, rankIndex = 4, online = false, lastSeen = NOW - 86400 * 3 },
    ["dora Klein"] = { class = "MAGE", level = 42, rankIndex = 4, online = false },
    ["Ehemalig Weg"] = { class = "MAGE", level = 60, rankIndex = 4, inGuild = false },
  }
end

local function names(rows)
  local out = {}
  for i, r in ipairs(rows) do out[i] = r.name end
  return out
end

describe("MemberList.Build", function()
  local ML
  before_each(function() ML = load() end)

  it("sortiert nach Namen ohne Groß-/Kleinschreibung und blendet Ehemalige aus", function()
    assert.are.same({ "Anna Beispiel", "Bernd von Testhausen", "Carla Muster", "dora Klein" },
      names(ML.Build(chars(), { now = NOW })))
  end)

  it("zeigt Ehemalige auf Wunsch", function()
    assert.are.equal(5, #ML.Build(chars(), { now = NOW, includeFormer = true }))
  end)

  it("sortiert absteigend nach Namen", function()
    assert.are.same({ "dora Klein", "Carla Muster", "Bernd von Testhausen", "Anna Beispiel" },
      names(ML.Build(chars(), { now = NOW, descending = true })))
  end)

  it("sortiert nach Stufe mit Namen als Gleichstandsregel", function()
    assert.are.same({ "Carla Muster", "Bernd von Testhausen", "dora Klein", "Anna Beispiel" },
      names(ML.Build(chars(), { now = NOW, sortKey = "level" })))
    assert.are.same({ "Anna Beispiel", "Bernd von Testhausen", "dora Klein", "Carla Muster" },
      names(ML.Build(chars(), { now = NOW, sortKey = "level", descending = true })))
  end)

  it("sortiert nach zuletzt online: online zuerst, unbekannt zuletzt", function()
    assert.are.same({ "Anna Beispiel", "Bernd von Testhausen", "Carla Muster", "dora Klein" },
      names(ML.Build(chars(), { now = NOW, sortKey = "lastSeen" })))
  end)

  it("sortiert nach Rang, Gildenmeister zuerst", function()
    assert.are.same({ "Anna Beispiel", "Bernd von Testhausen", "Carla Muster", "dora Klein" },
      names(ML.Build(chars(), { now = NOW, sortKey = "rank" })))
  end)

  it("filtert nach Suche, Klasse, Rang, online und Addon", function()
    assert.are.same({ "Bernd von Testhausen" }, names(ML.Build(chars(), { search = "VON t" })))
    assert.are.same({ "Anna Beispiel", "dora Klein" }, names(ML.Build(chars(), { class = "MAGE" })))
    assert.are.same({ "Carla Muster", "dora Klein" }, names(ML.Build(chars(), { rankIndex = 4 })))
    assert.are.same({ "Anna Beispiel" }, names(ML.Build(chars(), { onlineOnly = true })))
    assert.are.same({ "Anna Beispiel" }, names(ML.Build(chars(), { addonOnly = true })))
    assert.are.same({}, names(ML.Build(chars(), { search = "zzz" })))
  end)

  it("ignoriert unbekannte Sortierschlüssel", function()
    assert.are.equal(4, #ML.Build(chars(), { sortKey = "quatsch" }))
  end)

  it("kommt mit leeren Daten klar", function()
    assert.are.same({}, ML.Build(nil))
    assert.are.same({}, ML.Build({}))
  end)
end)

describe("MemberList Hilfsfunktionen", function()
  local ML
  before_each(function() ML = load() end)

  it("Distinct liefert sortierte Werte aktiver Mitglieder", function()
    assert.are.same({ "MAGE", "PRIEST", "WARRIOR" }, ML.Distinct(chars(), "class"))
    assert.are.same({ 0, 1, 4 }, ML.Distinct(chars(), "rankIndex"))
  end)

  it("Counts zählt Mitglieder, online und Addon-Nutzer", function()
    local total, online, addon = ML.Counts(chars())
    assert.are.same({ 4, 1, 1 }, { total, online, addon })
  end)

  it("Age teilt Zeit in Stufen ein", function()
    assert.are.same({ "online", 0 }, { ML.Age({ online = true }, NOW) })
    assert.are.same({ "never", 0 }, { ML.Age({}, NOW) })
    assert.are.same({ "hours", 2 }, { ML.Age({ lastSeen = NOW - 7200 }, NOW) })
    assert.are.same({ "days", 3 }, { ML.Age({ lastSeen = NOW - 86400 * 3 }, NOW) })
    assert.are.same({ "months", 4 }, { ML.Age({ lastSeen = NOW - 86400 * 120 }, NOW) })
    assert.are.same({ "hours", 0 }, { ML.Age({ lastSeen = NOW + 50 }, NOW) })
  end)

  it("OfflineSeconds rechnet GetGuildRosterLastOnline um", function()
    assert.are.equal(3 * 86400 + 5 * 3600, ML.OfflineSeconds(0, 0, 3, 5))
    assert.are.equal((365 + 60) * 86400, ML.OfflineSeconds(1, 2, nil, nil))
    assert.are.equal(0, ML.OfflineSeconds())
  end)
end)
