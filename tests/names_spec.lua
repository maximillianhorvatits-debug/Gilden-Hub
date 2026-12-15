local GH = require("helper").load()
local Names = GH.Names

describe("Names", function()
  it("lässt Vor- und Nachnamen zusammen", function()
    assert.equal("Aria Sturmwind", GH.NormalizeName("Aria Sturmwind"))
  end)

  it("trimmt und fasst Leerzeichen zusammen", function()
    assert.equal("Aria Sturmwind", GH.NormalizeName("  Aria \t  Sturmwind  "))
    assert.equal("Aria Sturmwind", GH.NormalizeName("Aria\194\160Sturmwind"))
  end)

  it("zerlegt keine Bindestriche (kein Name-Realm-Format)", function()
    assert.equal("Jean-Luc Bergmann", GH.NormalizeName("Jean-Luc Bergmann"))
  end)

  it("behält Umlaute und Groß-/Kleinschreibung", function()
    assert.equal("Jörg Müller", GH.NormalizeName("Jörg Müller"))
  end)

  it("liefert nil für ungültige Werte", function()
    assert.is_nil(GH.NormalizeName(nil))
    assert.is_nil(GH.NormalizeName(""))
    assert.is_nil(GH.NormalizeName("   "))
    assert.is_nil(GH.NormalizeName(42))
  end)

  it("vergleicht ohne Groß-/Kleinschreibung", function()
    assert.is_true(Names.Equal("aria sturmwind", " Aria  Sturmwind"))
    assert.is_false(Names.Equal("Aria Sturmwind", "Aria Sturmfels"))
    assert.is_false(Names.Equal(nil, nil))
  end)

  it("sortiert deterministisch", function()
    assert.is_true(Names.Less("Anna B", "Bert A"))
    assert.is_false(Names.Less("Bert A", "Anna B"))
    assert.is_true(Names.Less("Anna", nil))
    assert.is_false(Names.Less(nil, "Anna"))
    -- gleiche Keys: fester Tie-Break über den Originalnamen
    assert.is_true(Names.Less("ANNA", "anna"))
  end)
end)
