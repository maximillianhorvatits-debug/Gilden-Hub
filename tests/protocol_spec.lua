local GH = require("helper").load()
local P = GH.Protocol

describe("Serialisierung", function()
  local function roundtrip(v)
    local s = assert(P.Serialize(v))
    local back, err = P.Deserialize(s)
    assert.is_nil(err)
    return back, s
  end

  it("überträgt alle unterstützten Typen", function()
    local v = {
      name = "Jörg Müller", n = 42, neg = -7, f = 0.1, big = 1765000000,
      yes = true, no = false, list = { 3, 1, 2 }, nested = { a = { b = { "x" } } },
      [5] = "numkey", empty = {},
    }
    assert.same(v, (roundtrip(v)))
  end)

  it("escaped Sonderzeichen", function()
    local s = "a;b~c|d\0e\nf~s~~;;"
    assert.equal(s, (roundtrip(s)))
    local _, raw = roundtrip(s)
    assert.is_nil(raw:find("[%z\n|]"))
  end)

  it("ist deterministisch (gleiche Daten -> gleicher String)", function()
    local a = { z = 1, a = 2, m = { y = 1, b = 2 }, [2] = "x", [10] = "y" }
    local b = { [10] = "y", m = { b = 2, y = 1 }, a = 2, [2] = "x", z = 1 }
    assert.equal(P.Serialize(a), P.Serialize(b))
  end)

  it("lehnt nicht unterstützte Werte ab", function()
    assert.is_nil(P.Serialize({ f = function() end }))
    assert.is_nil(P.Serialize(0 / 0))
    assert.is_nil(P.Serialize({ [true] = 1 }))
    local loop = {}; loop.self = loop
    assert.is_nil(P.Serialize(loop))
  end)

  it("wirft nie bei kaputten Eingaben", function()
    local inputs = { "", "X", "N12", "Sabc", "[N1;", "{S", "{T}", "S~z;", "N1;N2;", "Nabc;", "S~", string.rep("[", 50) }
    for _, s in ipairs(inputs) do
      local v, err = P.Deserialize(s)
      assert.is_nil(v, s)
      assert.is_string(err, s)
    end
    assert.is_nil(P.Deserialize(nil))
  end)

  it("übersteht zufälligen Müll", function()
    math.randomseed(1)
    for _ = 1, 500 do
      local t = {}
      for i = 1, math.random(1, 40) do
        t[i] = string.char(math.random(0, 255))
      end
      local ok = pcall(P.Deserialize, table.concat(t))
      assert.is_true(ok)
    end
  end)
end)

describe("Nachrichten", function()
  it("kodiert und dekodiert", function()
    local payload = assert(P.Encode("PROF", { c = "Aria Sturmwind", p = "Schmiedekunst", s = 187, m = 225, r = 5 }))
    assert.equal("PROF:", payload:sub(1, 5))
    local t, body, known = P.Decode(payload)
    assert.equal("PROF", t)
    assert.is_true(known)
    assert.equal(187, body.s)
  end)

  it("liefert unbekannte Typen ohne Fehler zurück", function()
    local t, body, known = P.Decode("NEWTHING:{}")
    assert.equal("NEWTHING", t)
    assert.is_nil(body)
    assert.is_false(known)
  end)

  it("lehnt kaputte Payloads ab", function()
    assert.is_nil(P.Decode("kein typ"))
    assert.is_nil(P.Decode("PROF:{"))
    assert.is_nil(P.Encode("klein", {}))
  end)

  it("baut HELLO mit Protokollversion", function()
    local _, body = P.Decode(P.Hello("0.1.0", "abc", "def"))
    assert.equal(P.VERSION, body.p)
    assert.equal("0.1.0", body.v)
  end)

  it("hat ein gültiges Präfix", function()
    assert.is_true(#P.PREFIX <= 16)
  end)
end)

describe("Prüfsumme", function()
  it("entspricht Adler-32", function()
    assert.equal("11e60398", P.Checksum("Wikipedia"))
    assert.equal("00000001", P.Checksum(""))
  end)
end)

describe("Chunking", function()
  local function bigPayload(n)
    local ids = {}
    for i = 1, n do ids[i] = 10000 + i * 7 end
    return assert(P.Encode("RECIPES", { c = "Jörg Müller", p = "Schmiedekunst", r = ids, rev = 3 }))
  end

  it("schickt kurze Nachrichten in einem Frame", function()
    local frames = P.Split("HELLO:{}", 1)
    assert.same({ "1HELLO:{}" }, frames)
    assert.equal("HELLO:{}", P.Reassembler.New():Receive("A", frames[1], 0))
  end)

  it("hält die 255-Byte-Grenze ein und setzt wieder zusammen", function()
    for _, n in ipairs({ 30, 31, 100, 400, 1500 }) do
      local payload = bigPayload(n)
      local frames = assert(P.Split(payload, 77))
      assert.is_true(#frames > 1)
      local r = P.Reassembler.New()
      local result
      for i, f in ipairs(frames) do
        assert.is_true(#f <= 255, "Frame " .. i .. " zu lang: " .. #f)
        result = r:Receive("Jörg Müller", f, 0)
        if i < #frames then assert.is_nil(result) end
      end
      assert.equal(payload, result)
      assert.equal(0, r:PendingCount())
    end
  end)

  it("akzeptiert genau 255 Byte als Einzelframe", function()
    local payload = string.rep("x", 254)
    assert.equal(1, #P.Split(payload, 1))
    assert.equal(2, #P.Split(payload .. "x", 1))
  end)

  it("zerschneidet keine UTF-8-Zeichen", function()
    local payload = string.rep("ä", 600)
    local frames = assert(P.Split(payload, 3))
    for _, f in ipairs(frames) do
      local data = f:match(":(.*)$")
      assert.is_nil(data:find("^[\128-\191]"))
      assert.is_true(#f <= 255)
    end
    local r = P.Reassembler.New()
    local out
    for _, f in ipairs(frames) do out = r:Receive("A", f, 0) or out end
    assert.equal(payload, out)
  end)

  it("verträgt vertauschte Reihenfolge und Duplikate", function()
    local payload = bigPayload(200)
    local frames = P.Split(payload, 5)
    local r = P.Reassembler.New()
    local out
    for i = #frames, 1, -1 do
      out = r:Receive("A", frames[i], 0) or out
      if i == #frames then r:Receive("A", frames[i], 0) end
    end
    assert.equal(payload, out)
  end)

  it("trennt Absender und Nachrichtennummern", function()
    local p1, p2 = bigPayload(100), bigPayload(150)
    local f1, f2, f3 = P.Split(p1, 1), P.Split(p2, 2), P.Split(p2, 1)
    local r = P.Reassembler.New()
    local got = {}
    local n = math.max(#f1, #f2, #f3)
    for i = 1, n do
      if f1[i] then got.a1 = r:Receive("A", f1[i], 0) or got.a1 end
      if f2[i] then got.a2 = r:Receive("A", f2[i], 0) or got.a2 end
      if f3[i] then got.b1 = r:Receive("B", f3[i], 0) or got.b1 end
    end
    assert.equal(p1, got.a1)
    assert.equal(p2, got.a2)
    assert.equal(p2, got.b1)
  end)

  it("verwirft Nachrichten mit falscher Prüfsumme", function()
    local frames = P.Split(bigPayload(100), 9)
    frames[2] = frames[2]:sub(1, -2) .. (frames[2]:sub(-1) == "1" and "2" or "1")
    local r = P.Reassembler.New()
    local out, why
    for _, f in ipairs(frames) do
      local o, w = r:Receive("A", f, 0)
      out, why = o or out, w or why
    end
    assert.is_nil(out)
    assert.equal("checksum", why)
    assert.equal(1, r.errors)
  end)

  it("verwirft kaputte Header", function()
    local r = P.Reassembler.New()
    for _, f in ipairs({ "", "9abc", "2x,1,2:abc", "2a,3,2,00000000:x", "2a,0,2,00000000:x", "2a,1,999,00000000:x" }) do
      assert.is_nil(r:Receive("A", f, 0))
    end
    assert.equal(6, r.errors)
    assert.equal(0, r:PendingCount())
  end)

  it("räumt unvollständige Nachrichten nach Timeout auf", function()
    local frames = P.Split(bigPayload(100), 4)
    local r = P.Reassembler.New(30)
    r:Receive("A", frames[1], 100)
    assert.equal(1, r:PendingCount())
    assert.equal(0, r:Purge(120))
    assert.equal(1, r:Purge(131))
    assert.equal(0, r:PendingCount())
  end)

  it("lehnt zu große Nachrichten ab", function()
    assert.is_nil(P.Split(string.rep("x", 255 * P.MAX_PARTS), 1))
  end)

  it("Ende-zu-Ende: Auftrag über Protokoll und Merge", function()
    local o = assert(GH.Orders.Create({ requester = "Aria Sturmwind", recipeId = 2661, note = "Danke; 5g | Trinkgeld" },
      GH.Orders.MakeId("Aria Sturmwind", 1), 10))
    local frames = P.Split(assert(P.Encode("ORDER", o)), 1)
    local r = P.Reassembler.New()
    local payload
    for _, f in ipairs(frames) do payload = r:Receive("Aria Sturmwind", f, 0) or payload end
    local t, body = P.Decode(payload)
    assert.equal("ORDER", t)
    local orders = {}
    assert.is_true(GH.Orders.Merge(orders, body))
    assert.same(o, orders[o.id])
  end)
end)
