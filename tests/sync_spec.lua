-- Sync zwischen mehreren Spielern (Model/Sync.lua) über ein simuliertes Gildennetz.
-- Nachrichten laufen echt durch Protocol: Encode -> Split -> Reassembler -> Decode.
local helper = require("tests.helper")

local function newWorld()
  local world = { clock = 0, timers = {}, players = {}, wire = {} }

  function world.run(untilTime)
    while true do
      table.sort(world.timers, function(a, b) return a.due < b.due end)
      local t = world.timers[1]
      if not t or t.due > untilTime then
        break
      end
      table.remove(world.timers, 1)
      world.clock = t.due
      t.fn()
    end
    world.clock = untilTime
  end

  function world.add(name, opts)
    opts = opts or {}
    local GH = helper.load()
    assert(loadfile("GildenHub/Model/Sync.lua"))("GildenHub", GH)
    local p = { name = name, GH = GH, keys = {}, msgId = 0 }
    p.store = GH.Store.New(opts.db)
    p.reasm = GH.Protocol.Reassembler.New()
    p.changes = 0
    p.orders = {}
    p.sync = GH.Sync.New({
      orders = function() return p.orders end,
      onOrder = function(order) return GH.Orders.Merge(p.orders, order) end,
      store = p.store,
      me = name,
      version = opts.version or "0.5.0",
      send = function(msgType, body)
        local payload = assert(GH.Protocol.Encode(msgType, body))
        p.msgId = p.msgId + 1
        local frames = assert(GH.Protocol.Split(payload, p.msgId))
        world.wire[#world.wire + 1] = { from = name, type = msgType, c = body.c, frames = #frames }
        for _, other in ipairs(world.players) do
          if other.online then
            for _, f in ipairs(frames) do
              local full = other.reasm:Receive(name, f, world.clock)
              if full then
                local mt, b = other.GH.Protocol.Decode(full)
                other.sync:Receive(mt, b)
              end
            end
          end
        end
      end,
      schedule = function(key, delay, fn)
        local due = world.clock + delay
        local existing = p.keys[key]
        if existing and existing.due <= due then
          return
        end
        if existing then existing.dead = true end
        local t
        t = { due = due, fn = function()
          if t.dead then return end
          p.keys[key] = nil
          fn()
        end }
        p.keys[key] = t
        world.timers[#world.timers + 1] = t
      end,
      cancel = function(key)
        if p.keys[key] then
          p.keys[key].dead = true
          p.keys[key] = nil
        end
      end,
      random = function(lo, hi) return lo + (hi - lo) * (opts.rand or 0.5) end,
      now = function() return world.clock end,
      isOnline = function(n)
        for _, o in ipairs(world.players) do
          if o.name == n then return o.online end
        end
        return false
      end,
      onChange = function() p.changes = p.changes + 1 end,
    })
    p.online = true
    world.players[#world.players + 1] = p
    return p
  end

  function world.count(msgType, c)
    local n = 0
    for _, m in ipairs(world.wire) do
      if m.type == msgType and (c == nil or m.c == c) then n = n + 1 end
    end
    return n
  end

  return world
end

local function learn(p, prof, skill, recipes)
  p.store:SetOwnProfession(p.name, prof, { skill = skill, max = 300, skillLine = 165, recipes = recipes })
  p.store:GetChar(p.name).hasAddon = true
end

describe("Sync", function()
  it("zwei Spieler sehen gegenseitig Berufe und Rezepte", function()
    local w = newWorld()
    local anna = w.add("Anna Beispiel")
    local pet = w.add("Pét Nat", { rand = 0.2 })
    learn(anna, "Alchemie", 120, { 2330, 2332 })
    learn(pet, "Lederverarbeitung", 251, { 2149, 2152, 2153 })

    anna.sync:Hello()
    pet.sync:Hello()
    w.run(60)

    local seenByAnna = anna.store:GetChar("Pét Nat")
    assert.is_true(seenByAnna.hasAddon)
    assert.are.same({ 2149, 2152, 2153 }, seenByAnna.professions["Lederverarbeitung"].recipes)
    assert.are.equal(251, seenByAnna.professions["Lederverarbeitung"].skill)
    assert.are.equal("0.5.0", seenByAnna.addonVersion)
    local seenByPet = pet.store:GetChar("Anna Beispiel")
    assert.are.same({ 2330, 2332 }, seenByPet.professions["Alchemie"].recipes)
    assert.is_true(anna.store:Knows("Pét Nat", 2152))
    -- jeder Stand nur einmal gesendet
    assert.are.equal(1, w.count("PROF", "Anna Beispiel"))
    assert.are.equal(1, w.count("PROF", "Pét Nat"))
    assert.is_true(anna.changes > 0)
  end)

  it("Änderung nach einem Scan wird verteilt", function()
    local w = newWorld()
    local anna = w.add("Anna Beispiel")
    local pet = w.add("Pét Nat")
    learn(anna, "Alchemie", 120, { 2330 })
    anna.sync:Hello()
    pet.sync:Hello()
    w.run(60)
    learn(anna, "Alchemie", 125, { 2330, 2332 })
    anna.sync:OwnChanged()
    w.run(120)
    assert.are.same({ 2330, 2332 }, pet.store:GetChar("Anna Beispiel").professions["Alchemie"].recipes)
    assert.are.equal(125, pet.store:GetChar("Anna Beispiel").professions["Alchemie"].skill)
  end)

  it("leitet Daten eines Offline-Mitglieds weiter, nur einer sendet", function()
    local w = newWorld()
    local anna = w.add("Anna Beispiel", { rand = 0.1 })
    local bernd = w.add("Bernd Test", { rand = 0.9 })
    learn(anna, "Alchemie", 120, { 2330, 2332 })
    anna.sync:Hello()
    bernd.sync:Hello()
    w.run(60)
    assert.is_true(bernd.store:Knows("Anna Beispiel", 2332))

    -- Anna geht offline, Carla kommt neu dazu
    anna.online = false
    local carla = w.add("Carla Neu")
    local before = w.count("PROF", "Anna Beispiel")
    carla.sync:Hello()
    w.run(120)
    assert.is_true(carla.store:Knows("Anna Beispiel", 2332))
    assert.are.equal(before + 1, w.count("PROF", "Anna Beispiel"))
  end)

  it("Offline-Spieler bekommt beim nächsten Login alles nach", function()
    local w = newWorld()
    local anna = w.add("Anna Beispiel")
    local pet = w.add("Pét Nat")
    learn(anna, "Alchemie", 120, { 2330 })
    anna.sync:Hello()
    pet.sync:Hello()
    w.run(60)
    pet.online = false
    learn(anna, "Alchemie", 130, { 2330, 2332, 2334 })
    anna.sync:OwnChanged()
    w.run(120)
    assert.are.same({ 2330 }, pet.store:GetChar("Anna Beispiel").professions["Alchemie"].recipes)
    pet.online = true
    pet.sync:Hello()
    w.run(200)
    assert.are.same({ 2330, 2332, 2334 }, pet.store:GetChar("Anna Beispiel").professions["Alchemie"].recipes)
  end)

  it("ältere Stände werden ignoriert, verlernte Berufe verschwinden", function()
    local w = newWorld()
    local anna = w.add("Anna Beispiel")
    local pet = w.add("Pét Nat")
    learn(anna, "Alchemie", 120, { 2330 })
    learn(anna, "Kräuterkunde", 100, {})
    anna.sync:Hello()
    pet.sync:Hello()
    w.run(60)
    assert.is_truthy(pet.store:GetChar("Anna Beispiel").professions["Kräuterkunde"])
    anna.store:RemoveOwnProfession("Anna Beispiel", "Kräuterkunde")
    anna.sync:OwnChanged()
    w.run(120)
    assert.is_nil(pet.store:GetChar("Anna Beispiel").professions["Kräuterkunde"])
    -- alter Stand von jemand anderem: wird nicht übernommen
    local ok, why = pet.sync:Receive("PROF", {
      o = "Bernd Test", c = "Anna Beispiel", r = 1, f = { Alchemie = { s = 1, m = 75, r = 1, i = { 1 } } },
    })
    assert.is_false(ok)
    assert.are.equal("old", why)
    assert.are.same({ 2330 }, pet.store:GetChar("Anna Beispiel").professions["Alchemie"].recipes)
  end)

  it("Selbstheilung: nach gelöschten Daten hebt der Besitzer seine Revision an", function()
    local w = newWorld()
    local anna = w.add("Anna Beispiel")
    local pet = w.add("Pét Nat")
    for i = 1, 5 do learn(anna, "Alchemie", 100 + i, { 2330 }) end
    anna.sync:Hello()
    pet.sync:Hello()
    w.run(60)
    assert.are.equal(5, pet.store:GetChar("Anna Beispiel").dataRev)

    -- Anna löscht ihre SavedVariables und scannt neu: dataRev beginnt wieder bei 1
    anna.store = anna.GH.Store.New(nil)
    anna.sync.store = anna.store
    anna.sync.lastSent = {}
    learn(anna, "Alchemie", 200, { 2330, 2332 })
    anna.sync:Hello()
    w.run(200)
    assert.is_true(anna.store:GetChar("Anna Beispiel").dataRev > 5)
    assert.are.equal(200, pet.store:GetChar("Anna Beispiel").professions["Alchemie"].skill)
  end)

  it("ignoriert eigenes Echo und kaputte Nachrichten", function()
    local w = newWorld()
    local anna = w.add("Anna Beispiel")
    assert.is_false(anna.sync:Receive("HELLO", { o = "Anna Beispiel", r = 99 }))
    assert.is_false(anna.sync:Receive("PROF", { c = "x" }))
    assert.is_false(anna.sync:Receive("PROF", { o = "Bernd Test", c = "Carla", r = 2, f = "kaputt" }))
    assert.is_false(anna.sync:Receive("PROF", { o = "Bernd Test", c = "Carla", r = 2, f = { [1] = {} } }))
    assert.is_nil(anna.store:GetChar("Carla"))
    assert.is_true(anna.sync.stats.errors >= 2)
  end)

  it("REQ: Besitzer antwortet, andere Anfragen entfallen", function()
    local w = newWorld()
    local anna = w.add("Anna Beispiel")
    local pet = w.add("Pét Nat")
    learn(anna, "Alchemie", 120, { 2330 })
    anna.sync:Hello()
    w.run(60)
    -- Pét hat Annas HELLO gesehen und Daten angefordert
    assert.are.equal(1, w.count("REQ", "Anna Beispiel"))
    assert.is_true(pet.store:Knows("Anna Beispiel", 2330))
  end)

  it("gleicher Inhalt mit anderssprachigen Berufsnamen gilt nicht als Abweichung", function()
    local w = newWorld()
    local anna = w.add("Anna Beispiel")
    learn(anna, "Alchemie", 120, { 2330 })
    anna.store:GetChar("Anna Beispiel").professions.Alchemie.skillLine = 171
    local snap = anna.store:CharSnapshot("Anna Beispiel")
    local rev = snap.r
    local f = { Alchemy = snap.f.Alchemie }
    anna.sync:Receive("PROF", { o = "Bernd Test", c = "Anna Beispiel", r = rev, f = f })
    assert.are.equal(rev, anna.store:GetChar("Anna Beispiel").dataRev)
    -- anderer Inhalt bei gleicher rev: Revision anheben
    f.Alchemy = { s = 1, m = 75, l = 171, r = 9, i = {} }
    anna.sync:Receive("PROF", { o = "Bernd Test", c = "Anna Beispiel", r = rev, f = f })
    assert.are.equal(rev + 1, anna.store:GetChar("Anna Beispiel").dataRev)
  end)

  describe("Aufträge (M7)", function()
    local function newOrder(p, requester, crafter, now)
      return assert(p.GH.Orders.Create({ requester = requester, crafter = crafter, recipeId = 2661, quantity = 1 },
        p.GH.Orders.MakeId(requester, 1), now))
    end

    it("Offline-Hersteller bekommt einen neuen Auftrag beim Login nach (nur eine Antwort)", function()
      local w = newWorld()
      local anna = w.add("Anna Beispiel", { rand = 0.1 })
      local bernd = w.add("Bernd Test", { rand = 0.9 })
      local pet = w.add("Pét Nat")
      pet.online = false
      local o = newOrder(anna, "Anna Beispiel", "Pét Nat", 10)
      anna.orders[o.id] = o
      anna.sync:SendOrder(o)
      w.run(20)
      assert.is_truthy(bernd.orders[o.id])
      assert.is_nil(pet.orders[o.id])
      pet.online = true
      pet.sync:Hello()
      w.run(100)
      assert.are.equal("OFFEN", pet.orders[o.id].status)
      assert.are.equal(1, w.count("OSUM"))
      assert.are.equal(1, w.count("OREQ"))
    end)

    it("wer offline war, bekommt auch Neueres von anderen; Neueres von sich verteilt er", function()
      local w = newWorld()
      local anna = w.add("Anna Beispiel")
      local pet = w.add("Pét Nat")
      local o = newOrder(anna, "Anna Beispiel", "Pét Nat", 10)
      anna.orders[o.id] = o
      anna.sync:SendOrder(o)
      w.run(20)
      -- Pét nimmt an, während Anna offline ist
      anna.online = false
      local accepted = assert(pet.GH.Orders.Transition(pet.orders[o.id], "ANGENOMMEN", { actor = "Pét Nat", now = 30 }))
      pet.orders[o.id] = accepted
      pet.sync:SendOrder(accepted)
      w.run(40)
      assert.are.equal("OFFEN", anna.orders[o.id].status)
      anna.online = true
      anna.sync:Hello()
      w.run(100)
      assert.are.equal("ANGENOMMEN", anna.orders[o.id].status)
      assert.are.equal(2, anna.orders[o.id].rev)
    end)

    it("gleicher Stand: keine Auftragsnachrichten; Fälschung per Weiterleitung wird abgelehnt", function()
      local w = newWorld()
      local anna = w.add("Anna Beispiel")
      local pet = w.add("Pét Nat")
      local o = newOrder(anna, "Anna Beispiel", "Pét Nat", 10)
      anna.orders[o.id] = o
      anna.sync:SendOrder(o)
      w.run(20)
      pet.sync:Hello()
      w.run(60)
      assert.are.equal(0, w.count("OSUM"))
      -- Carla ist nicht beteiligt: weitergeleiteter Stand mit ihr als Bearbeiterin zählt nicht
      local forged = assert(anna.GH.Orders.Transition(o, "ABGEBROCHEN", { actor = "Anna Beispiel", now = 50 }))
      forged.updatedBy = "Carla Muster"
      anna.sync:Send("ORDER", { o = "Carla Muster", d = forged, x = 1 })
      w.run(80)
      assert.are.equal("OFFEN", pet.orders[o.id].status)
    end)

    it("Prüfsumme hängt nicht von der Reihenfolge ab, alte abgeschlossene Aufträge fallen heraus", function()
      local GH = helper.load()
      assert(loadfile("GildenHub/Model/Sync.lua"))("GildenHub", GH)
      local S = GH.Sync
      local orders = {
        ["A#1"] = { rev = 2, status = "OFFEN", updatedAt = 0 },
        ["A#2"] = { rev = 5, status = "UEBERGEBEN", updatedAt = 0 },
      }
      local now = S.ORDER_WINDOW + 10
      assert.are.same({ ["A#1"] = 2 }, S.OrderDigest(orders, now))
      assert.are.same({ ["A#1"] = 2, ["A#2"] = 5 }, S.OrderDigest(orders, 100))
      assert.are.equal(S.DigestHash({ a = 1, b = 2 }), S.DigestHash({ b = 2, a = 1 }))
      assert.are_not.equal(S.DigestHash({ a = 1 }), S.DigestHash({ a = 2 }))
    end)
  end)

  it("Termine und Anmeldungen werden über dieselben Stände nachgeholt", function()
    local w = newWorld()
    local function addEvents(p)
      assert(loadfile("GildenHub/Model/Events.lua"))("GildenHub", p.GH)
      local E = p.GH.Events
      p.events, p.signups = {}, {}
      p.sync:AddRecordKind("E", {
        msg = "EVENT",
        digest = function(t) return (E.Digest(p.events, nil, t)) end,
        rev = function(id) return p.events[id] and p.events[id].rev end,
        payload = function(id) local ev = p.events[id] if ev then return { d = ev }, ev.updatedBy end end,
        apply = function(body, from, relay)
          if not relay and body.d.updatedBy ~= from then return nil end
          return E.Merge(p.events, body.d), body.d.id, body.d.rev
        end,
      })
      p.sync:AddRecordKind("S", {
        msg = "SIGNUP",
        digest = function(t) local _, sus = E.Digest(p.events, p.signups, t) return sus end,
        rev = function(key)
          local id, n = key:match("^(.-)|(.+)$")
          return p.signups[id] and p.signups[id][n] and p.signups[id][n].rev
        end,
        payload = function(key)
          local id, n = key:match("^(.-)|(.+)$")
          local r = p.signups[id] and p.signups[id][n]
          if r then return { e = id, c = n, s = r.s, r = r.r, v = r.rev, t = r.at }, n end
        end,
        apply = function(body, from, relay)
          if not relay and body.c ~= from then return nil end
          return E.MergeSignup(p.signups, body.e, body.c, { s = body.s, r = body.r, rev = body.v, at = body.t }),
            body.e .. "|" .. body.c, body.v
        end,
      })
    end
    local anna = w.add("Anna Beispiel")
    local pet = w.add("Pét Nat")
    addEvents(anna)
    addEvents(pet)
    pet.online = false
    local ev = assert(anna.GH.Events.Create({ creator = "Anna Beispiel", title = "MC", at = 5000 }, "Anna Beispiel#1", 1))
    anna.events[ev.id] = ev
    anna.sync:SendRecord("E", ev.id)
    anna.GH.Events.SetSignup(anna.signups, ev.id, "Anna Beispiel", "yes", "tank", 2)
    anna.sync:SendRecord("S", ev.id .. "|Anna Beispiel")
    w.run(10)
    assert.is_nil(pet.events[ev.id])
    pet.online = true
    pet.sync:Hello()
    w.run(100)
    assert.equal("MC", pet.events[ev.id].title)
    assert.equal("tank", pet.signups[ev.id]["Anna Beispiel"].r)
    -- Pét meldet sich an, während Anna offline ist; Anna holt es nach
    anna.online = false
    pet.GH.Events.SetSignup(pet.signups, ev.id, "Pét Nat", "maybe", "heal", 3)
    pet.sync:SendRecord("S", ev.id .. "|Pét Nat")
    w.run(110)
    anna.online = true
    anna.sync:Hello()
    w.run(200)
    assert.equal("maybe", anna.signups[ev.id]["Pét Nat"].s)
  end)
end)
