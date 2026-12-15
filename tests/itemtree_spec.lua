-- Gegenstandsarten-Baum (Model/ItemTree.lua)
local function load()
  local GH = {}
  assert(loadfile("GildenHub/Model/ItemTree.lua"))("GildenHub", GH)
  return GH.ItemTree
end

describe("ItemTree", function()
  local T, tree
  before_each(function()
    T = load()
    tree = T.Definition()
  end)

  it("enthält keine Rezepte- und Questknoten", function()
    for key in pairs(tree.byKey) do
      assert.is_nil(key:match("^recipe"))
      assert.is_nil(key:match("^quest"))
    end
  end)

  it("ordnet Lederbrustteil unter Rüstung > Leder > Brust ein", function()
    local item = { classID = 4, subclassID = 2, equipLoc = "INVTYPE_CHEST" }
    assert.equals("armor.leather.CHEST", T.Locate(tree, item).key)
    assert.is_true(T.Matches(tree.byKey["armor.leather"], item))
    assert.is_false(T.Matches(tree.byKey["armor.mail"], item))
  end)

  it("Robe zählt als Brust", function()
    local item = { classID = 4, subclassID = 1, equipLoc = "INVTYPE_ROBE" }
    assert.equals("armor.cloth.CHEST", T.Locate(tree, item).key)
  end)

  it("Umhang landet unter Stoff > Rücken", function()
    local item = { classID = 4, subclassID = 1, equipLoc = "INVTYPE_CLOAK" }
    assert.equals("armor.cloth.BACK", T.Locate(tree, item).key)
  end)

  it("Ring landet unter Verschiedenes > Finger", function()
    local item = { classID = 4, subclassID = 0, equipLoc = "INVTYPE_FINGER" }
    local node = T.Locate(tree, item)
    assert.truthy(node.key:match("FINGER$"))
  end)

  it("Waffen nach Unterklasse", function()
    local item = { classID = 2, subclassID = 7, equipLoc = "INVTYPE_WEAPON" }
    assert.equals("weapon.7", T.Locate(tree, item).key)
  end)

  it("unbekannte Unterklasse fällt in Sonstige der Klasse", function()
    local item = { classID = 7, subclassID = 99 }
    assert.equals("tradegoods.other", T.Locate(tree, item).key)
  end)

  it("unbekannte Klasse fällt in den Wurzelknoten Sonstige", function()
    local item = { classID = 42, subclassID = 0 }
    assert.equals("other", T.Locate(tree, item).key)
  end)

  it("ohne Gegenstandsdaten trifft kein Knoten", function()
    assert.is_nil(T.Locate(tree, { name = "x" }))
    assert.is_true(T.Matches(nil, { name = "x" }))
  end)

  it("zählt und zeigt nur den offenen Pfad", function()
    local rows = {
      { classID = 4, subclassID = 2, equipLoc = "INVTYPE_CHEST" },
      { classID = 4, subclassID = 2, equipLoc = "INVTYPE_HAND" },
      { classID = 0, subclassID = 1 },
    }
    local counts = T.Count(tree, rows)
    assert.equals(2, counts["armor"])
    assert.equals(2, counts["armor.leather"])
    assert.equals(1, counts["armor.leather.HAND"])
    local roots = T.Visible(tree, counts, nil)
    for _, n in ipairs(roots) do assert.equals(0, n.depth) end
    local open = T.Visible(tree, counts, "armor.leather")
    local keys = {}
    for _, n in ipairs(open) do keys[n.key] = true end
    assert.is_true(keys["armor.leather"])
    assert.is_true(keys["armor.leather.CHEST"])
    assert.is_nil(keys["armor.mail"]) -- keine Treffer, ausgeblendet
    assert.is_nil(keys["consumable.1"]) -- anderer Zweig bleibt zu
  end)

  it("baut Beschriftungen über die Namensfunktionen", function()
    local names = {
      class = function(c) return "K" .. c end,
      sub = function(c, s) return "U" .. c .. "/" .. s end,
      slot = function(loc) return loc end,
      text = function(k) return "T" .. k end,
    }
    assert.equals("U4/2", T.Label(tree.byKey["armor.leather"], names))
    assert.equals("INVTYPE_HAND", T.Label(tree.byKey["armor.leather.HAND"], names))
  end)
end)
