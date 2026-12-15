local GH = require("helper").load()
local Orders = GH.Orders
local S = Orders.Status

local REQ, CRAFT, OTHER, OFFI = "Aria Sturmwind", "Bern Eisen", "Cora Fels", "Dorn Hammer"

local function ctx(actor, extra)
  local c = { actor = actor, now = 100 }
  for k, v in pairs(extra or {}) do c[k] = v end
  return c
end

local function newOrder(fields)
  local f = { requester = REQ, recipeId = 2661, quantity = 2 }
  for k, v in pairs(fields or {}) do f[k] = v end
  return assert(Orders.Create(f, Orders.MakeId(REQ, 1), 10))
end

describe("Orders.Create", function()
  it("legt einen offenen Auftrag an", function()
    local o = newOrder({ note = "mit +5 Stärke" })
    assert.equal("Aria Sturmwind#1", o.id)
    assert.equal(S.OPEN, o.status)
    assert.equal(1, o.rev)
    assert.equal("customer", o.materials)
    assert.is_nil(o.crafter)
    assert.equal("mit +5 Stärke", o.note)
  end)

  it("validiert Eingaben", function()
    local id = "Aria Sturmwind#1"
    assert.is_nil(Orders.Create({ recipeId = 1 }, id))
    assert.is_nil(Orders.Create({ requester = REQ }, id))
    assert.is_nil(Orders.Create({ requester = REQ, recipeId = 1, quantity = 0 }, id))
    assert.is_nil(Orders.Create({ requester = REQ, recipeId = 1, quantity = 1.5 }, id))
    assert.is_nil(Orders.Create({ requester = REQ, recipeId = 1, materials = "bank" }, id))
    local _, why = Orders.Create({ requester = REQ, crafter = " aria sturmwind", recipeId = 1 }, id)
    assert.equal("self", why)
  end)

  it("kürzt lange Notizen UTF-8-sicher", function()
    local o = newOrder({ note = string.rep("a", Orders.MAX_NOTE - 1) .. "ä\nmehr" })
    assert.equal(Orders.MAX_NOTE - 1, #o.note)
  end)
end)

describe("Statusmaschine", function()
  it("durchläuft den Normalablauf", function()
    local o = newOrder()
    o = assert(Orders.Transition(o, S.ACCEPTED, ctx(CRAFT)))
    assert.equal(CRAFT, o.crafter) -- offener Auftrag: Annehmender wird Hersteller
    assert.equal(2, o.rev)
    assert.equal(100, o.updatedAt)
    assert.equal(CRAFT, o.updatedBy)
    o = assert(Orders.Transition(o, S.CRAFTED, ctx(CRAFT)))
    o = assert(Orders.Transition(o, S.DELIVERED, ctx(REQ)))
    assert.equal(S.DELIVERED, o.status)
    assert.equal(4, o.rev)
  end)

  it("verändert das Original nicht", function()
    local o = newOrder()
    Orders.Transition(o, S.ACCEPTED, ctx(CRAFT))
    assert.equal(S.OPEN, o.status)
    assert.equal(1, o.rev)
  end)

  it("verbietet Sprünge und Rückschritte", function()
    local o = newOrder({ crafter = CRAFT })
    assert.equal("order", select(2, Orders.Transition(o, S.CRAFTED, ctx(CRAFT))))
    assert.equal("order", select(2, Orders.Transition(o, S.DELIVERED, ctx(REQ))))
    o = Orders.Transition(o, S.ACCEPTED, ctx(CRAFT))
    assert.equal("order", select(2, Orders.Transition(o, S.ACCEPTED, ctx(CRAFT))))
    assert.equal("status", select(2, Orders.Transition(o, "IRGENDWAS", ctx(CRAFT))))
  end)

  it("prüft Rollen", function()
    local o = newOrder({ crafter = CRAFT })
    assert.equal("permission", select(2, Orders.Transition(o, S.ACCEPTED, ctx(OTHER))))
    assert.equal("self", select(2, Orders.Transition(newOrder(), S.ACCEPTED, ctx(REQ))))
    o = Orders.Transition(o, S.ACCEPTED, ctx(CRAFT))
    assert.equal("permission", select(2, Orders.Transition(o, S.CRAFTED, ctx(REQ))))
    o = Orders.Transition(o, S.CRAFTED, ctx(CRAFT))
    assert.equal("permission", select(2, Orders.Transition(o, S.DELIVERED, ctx(CRAFT))))
    assert.is_nil(Orders.Transition(o, S.ACCEPTED, {}))
  end)

  it("Hersteller muss das Rezept kennen", function()
    local knows = function(actor, id) return actor == CRAFT and id == 2661 end
    local o = newOrder()
    assert.equal("recipe", select(2, Orders.Transition(o, S.ACCEPTED, ctx(OTHER, { knowsRecipe = knows }))))
    assert.truthy(Orders.Transition(o, S.ACCEPTED, ctx(CRAFT, { knowsRecipe = knows })))
  end)

  it("regelt Abbrüche", function()
    local o = newOrder({ crafter = CRAFT })
    assert.truthy(Orders.Transition(o, S.CANCELLED, ctx(REQ)))
    assert.truthy(Orders.Transition(o, S.CANCELLED, ctx(CRAFT)))
    assert.truthy(Orders.Transition(o, S.CANCELLED, ctx(OFFI, { isOfficer = true })))
    assert.is_nil(Orders.Transition(o, S.CANCELLED, ctx(OTHER)))
    -- Hersteller nur bis ANGENOMMEN
    o = Orders.Transition(Orders.Transition(o, S.ACCEPTED, ctx(CRAFT)), S.CRAFTED, ctx(CRAFT))
    assert.equal("permission", select(2, Orders.Transition(o, S.CANCELLED, ctx(CRAFT))))
    assert.truthy(Orders.Transition(o, S.CANCELLED, ctx(REQ)))
    -- Endzustände sind endgültig
    local c = Orders.Transition(o, S.CANCELLED, ctx(REQ))
    assert.equal("final", select(2, Orders.Transition(c, S.CANCELLED, ctx(REQ))))
  end)

  it("nennt den nächsten Schritt für den Button", function()
    local o = newOrder({ crafter = CRAFT })
    assert.equal(S.ACCEPTED, Orders.NextStatusFor(o, ctx(CRAFT)))
    assert.is_nil(Orders.NextStatusFor(o, ctx(REQ)))
    o = Orders.Transition(Orders.Transition(o, S.ACCEPTED, ctx(CRAFT)), S.CRAFTED, ctx(CRAFT))
    assert.equal(S.DELIVERED, Orders.NextStatusFor(o, ctx(REQ)))
    assert.is_nil(Orders.NextStatusFor(o, ctx(CRAFT)))
  end)
end)

describe("Bearbeiten und Neuzuweisen", function()
  it("Besteller bearbeitet nur solange OFFEN", function()
    local o = newOrder()
    local e = assert(Orders.Edit(o, { quantity = 5, note = "eilig", crafter = CRAFT }, ctx(REQ)))
    assert.equal(5, e.quantity)
    assert.equal(CRAFT, e.crafter)
    assert.equal(2, e.rev)
    assert.equal("permission", select(2, Orders.Edit(o, { quantity = 5 }, ctx(CRAFT))))
    assert.equal("field", select(2, Orders.Edit(o, { status = S.DELIVERED }, ctx(REQ))))
    assert.equal("quantity", select(2, Orders.Edit(o, { quantity = -1 }, ctx(REQ))))
    assert.is_nil(assert(Orders.Edit(e, { crafter = "" }, ctx(REQ))).crafter)
    local a = Orders.Transition(e, S.ACCEPTED, ctx(CRAFT))
    assert.equal("status", select(2, Orders.Edit(a, { quantity = 1 }, ctx(REQ))))
  end)

  it("Offizier weist neu zu, Auftrag fällt auf OFFEN zurück", function()
    local o = Orders.Transition(newOrder({ crafter = CRAFT }), S.ACCEPTED, ctx(CRAFT))
    assert.equal("permission", select(2, Orders.Reassign(o, OTHER, ctx(REQ))))
    local r = assert(Orders.Reassign(o, OTHER, ctx(OFFI, { isOfficer = true })))
    assert.equal(OTHER, r.crafter)
    assert.equal(S.OPEN, r.status)
    assert.equal(OFFI, r.updatedBy)
    local open = assert(Orders.Reassign(o, nil, ctx(OFFI, { isOfficer = true })))
    assert.is_nil(open.crafter)
  end)
end)

describe("Konfliktregel und Merge", function()
  local function v(rev, at, by)
    return { rev = rev, updatedAt = at, updatedBy = by }
  end

  it("höhere rev, dann späteres updatedAt, dann kleinerer Name", function()
    assert.is_true(Orders.Wins(v(3, 1, "Z"), v(2, 9, "A")))
    assert.is_false(Orders.Wins(v(2, 9, "A"), v(3, 1, "Z")))
    assert.is_true(Orders.Wins(v(2, 5, "Z"), v(2, 4, "A")))
    assert.is_true(Orders.Wins(v(2, 5, "Anna"), v(2, 5, "Bert")))
    assert.is_false(Orders.Wins(v(2, 5, "Bert"), v(2, 5, "Anna")))
    assert.is_false(Orders.Wins(v(2, 5, "Anna"), v(2, 5, "Anna")))
    assert.is_true(Orders.Wins(v(1, 1, "A"), nil))
  end)

  it("ist unabhängig von der Empfangsreihenfolge", function()
    local base = newOrder({ crafter = CRAFT })
    local x = Orders.Transition(base, S.ACCEPTED, ctx(CRAFT))
    local y = Orders.Transition(base, S.CANCELLED, ctx(REQ))
    local t1, t2 = {}, {}
    Orders.Merge(t1, base); Orders.Merge(t1, x); Orders.Merge(t1, y)
    Orders.Merge(t2, y); Orders.Merge(t2, base); Orders.Merge(t2, x)
    assert.same(t1[base.id], t2[base.id])
    -- gleiche rev und Zeit: "Aria" < "Bern" -> Abbruch des Bestellers gewinnt
    assert.equal(S.CANCELLED, t1[base.id].status)
  end)

  it("lehnt gefälschte oder kaputte Aufträge ab", function()
    local o = newOrder({ crafter = CRAFT })
    local t = {}
    local fake = Orders.Transition(o, S.ACCEPTED, ctx(CRAFT))
    fake.updatedBy = OTHER
    assert.is_false(Orders.Merge(t, fake))
    assert.is_true(Orders.Merge(t, fake, function(n) return n == OTHER end)) -- Offizier darf
    local wrongId = newOrder()
    wrongId.id = "Cora Fels#1"
    assert.is_false(Orders.Merge({}, wrongId))
    local badStatus = newOrder(); badStatus.status = "FERTIG"
    assert.is_false(Orders.Merge({}, badStatus))
    assert.is_false(Orders.Merge({}, "kein auftrag"))
  end)
end)

describe("Ansichten", function()
  it("gruppiert Herstellungsaufträge nach Besteller", function()
    local t = {}
    local function add(req, n, crafter, created)
      local o = assert(Orders.Create({ requester = req, crafter = crafter, recipeId = 1 }, Orders.MakeId(req, n), created))
      t[o.id] = o
      return o
    end
    add("Zed", 1, CRAFT, 5)
    add(REQ, 1, CRAFT, 3)
    add(REQ, 2, CRAFT, 1)
    add(REQ, 3, OTHER, 1)
    add(OTHER, 1, nil, 2)
    local done = add(REQ, 4, CRAFT, 0)
    t[done.id].status = S.DELIVERED

    local groups = Orders.CraftingFor(t, CRAFT)
    assert.equal(2, #groups)
    assert.equal(REQ, groups[1].requester)
    assert.same({ REQ .. "#2", REQ .. "#1" }, groups[1].ids)
    assert.same({ "Zed#1" }, groups[2].ids)

    assert.same({ REQ .. "#4", REQ .. "#2", REQ .. "#3", REQ .. "#1" }, Orders.RequestedBy(t, REQ))
    assert.same({ OTHER .. "#1" }, Orders.OpenFor(t, CRAFT))
    assert.same({}, Orders.OpenFor(t, CRAFT, function() return false end))
    assert.same({}, Orders.OpenFor(t, OTHER))
  end)
end)
