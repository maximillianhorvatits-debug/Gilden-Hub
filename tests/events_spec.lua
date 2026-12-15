-- Terminplaner (Model/Events.lua)
local helper = require("tests.helper")

describe("Events", function()
  local GH = helper.load()
  assert(loadfile("GildenHub/Model/Events.lua"))("GildenHub", GH)
  local E = GH.Events
  local anna, pet = "Anna Beispiel", "Pét Nat"

  local function newEvent()
    return assert(E.Create({ creator = anna, title = "  Geschmolzener Kern ", at = 1000, kind = "raid", size = 40 },
      E.MakeId(anna, 1), 10))
  end

  it("legt Termine an und prüft Felder", function()
    local ev = newEvent()
    assert.equal("Geschmolzener Kern", ev.title)
    assert.equal("Anna Beispiel#1", ev.id)
    assert.equal(1, ev.rev)
    assert.is_false(ev.cancelled)
    assert.same({ nil, "title" }, { E.Create({ creator = anna, title = " ", at = 1 }, "Anna Beispiel#2", 0) })
    assert.same({ nil, "time" }, { E.Create({ creator = anna, title = "x", at = 1.5 }, "Anna Beispiel#2", 0) })
    assert.same({ nil, "kind" }, { E.Create({ creator = anna, title = "x", at = 1, kind = "party" }, "A#2", 0) })
    assert.same({ nil, "size" }, { E.Create({ creator = anna, title = "x", at = 1, size = 41 }, "A#2", 0) })
  end)

  it("nur Ersteller und Offiziere bearbeiten; Absagen erhöht rev", function()
    local ev = newEvent()
    assert.same({ nil, "permission" }, { E.Edit(ev, { title = "x" }, { actor = pet, now = 20 }) })
    local c = assert(E.Edit(ev, { cancelled = true }, { actor = pet, now = 20, isOfficer = true }))
    assert.is_true(c.cancelled)
    assert.equal(2, c.rev)
    assert.equal(pet, c.updatedBy)
    assert.equal("Geschmolzener Kern", c.title)
    assert.same({ nil, "field" }, { E.Edit(ev, { creator = pet }, { actor = anna }) })
  end)

  it("Merge: gültig und neuer gewinnt, Fremde dürfen nicht ändern", function()
    local events = {}
    local ev = newEvent()
    assert.is_true(E.Merge(events, ev))
    assert.is_false(E.Merge(events, ev)) -- gleicher Stand
    local forged = assert(E.Edit(ev, { title = "Gefälscht" }, { actor = anna, now = 30 }))
    forged.updatedBy = pet
    assert.is_false(E.Merge(events, forged))
    assert.is_true(E.Merge(events, forged, function(n) return n == pet end))
    assert.equal("Gefälscht", events[ev.id].title)
    local wrongId = newEvent()
    wrongId.id = "Pét Nat#1"
    assert.is_false(E.Merge(events, wrongId))
  end)

  it("Anmeldungen: eigene setzen, fremde nur neuer übernehmen, Übersicht nach Rolle", function()
    local signups = {}
    local rec = assert(E.SetSignup(signups, "A#1", pet, "yes", "heal", 5))
    assert.equal(1, rec.rev)
    rec = assert(E.SetSignup(signups, "A#1", pet, "maybe", "heal", 6))
    assert.equal(2, rec.rev)
    assert.is_false(E.MergeSignup(signups, "A#1", pet, { s = "no", rev = 1, at = 9 }))
    assert.is_true(E.MergeSignup(signups, "A#1", anna, { s = "yes", r = "tank", rev = 1, at = 9 }))
    assert.is_true(E.MergeSignup(signups, "A#1", "Bernd Test", { s = "yes", rev = 1, at = 9 }))
    assert.is_false(E.MergeSignup(signups, "A#1", "Carla", { s = "vielleicht", rev = 1 }))
    assert.same({ nil, "role" }, { E.SetSignup(signups, "A#1", pet, "yes", "heiler", 7) })
    local r = E.Roster(signups["A#1"])
    assert.same({ anna }, r.yes.tank)
    assert.same({ "Bernd Test" }, r.yes.none)
    assert.same({ pet }, r.maybe)
    assert.equal(2, r.counts.yes)
    assert.equal(1, r.counts.tank)
  end)

  it("Liste, Abgleichsstände und Aufräumen", function()
    local events, signups = {}, {}
    local ev = newEvent()
    events[ev.id] = ev
    local old = assert(E.Create({ creator = anna, title = "Alt", at = 100 }, "Anna Beispiel#2", 0))
    events[old.id] = old
    E.SetSignup(signups, ev.id, pet, "yes", "dps", 50)
    local now = 100 + E.KEEP_AFTER + 1
    local list = E.Upcoming(events, now)
    assert.equal(1, #list)
    local evs, sus = E.Digest(events, signups, now)
    assert.same({ [ev.id] = 1 }, evs)
    assert.same({ [ev.id .. "|" .. pet] = 1 }, sus)
    assert.equal(1, E.Prune(events, signups, 100 + E.PRUNE_AFTER + 1))
    assert.is_nil(events[old.id])
  end)

  it("liest Datum und Uhrzeit", function()
    local nowT = os.date("*t", os.time({ year = 2026, month = 12, day = 15, hour = 12 }))
    local t = E.ParseDateTime("24.12.2026", "20:00", os.time, nowT, function(x) return os.date("*t", x) end)
    assert.same({ 2026, 12, 24, 20, 0 }, { os.date("*t", t).year, os.date("*t", t).month, os.date("*t", t).day,
      os.date("*t", t).hour, os.date("*t", t).min })
    assert.is_number(E.ParseDateTime("1.1.", "9:30", os.time, nowT))
    assert.is_nil(E.ParseDateTime("31.02.2027", "20:00", os.time, nowT, function(x) return os.date("*t", x) end))
    assert.is_nil(E.ParseDateTime("24.12.2026", "25:00", os.time, nowT))
    assert.is_nil(E.ParseDateTime("morgen", "20:00", os.time, nowT))
  end)
end)
