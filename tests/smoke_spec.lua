-- Lädt alle Dateien aus der .toc in einer Schein-WoW-Umgebung und
-- ruft /gh, /gh debug usw. auf. Findet Tippfehler und Ladefehler,
-- ersetzt aber nicht den Test im Spiel.

local function noopObject()
  local obj = {}
  return setmetatable(obj, {
    __index = function(_, key)
      if key == "IsShown" then
        return function(self) return rawget(self, "_shown") == true end
      elseif key == "Show" then
        return function(self) rawset(self, "_shown", true) end
      elseif key == "Hide" then
        return function(self) rawset(self, "_shown", false) end
      elseif key == "CreateFontString" then
        return function() return noopObject() end
      elseif key == "GetPoint" then
        return function() return "CENTER", nil, "CENTER", 10, 20 end
      elseif key == "SetScript" then
        return function(self, name, fn) rawset(self, "script_" .. name, fn) end
      end
      return function() end
    end,
  })
end

local function tocFiles()
  local files = {}
  for line in io.lines("GildenHub/GildenHub.toc") do
    if line ~= "" and not line:match("^#") then
      files[#files + 1] = "GildenHub/" .. line:gsub("\\", "/")
    end
  end
  return files
end

describe("Addon lädt in Schein-Umgebung", function()
  local printed, eventFrame, saved

  setup(function()
    saved = {}
    printed = {}
    local G = {
      print = function(msg) printed[#printed + 1] = msg end,
      GetLocale = function() return "deDE" end,
      GetBuildInfo = function() return "1.60.1", "12345", "Dec 1 2026", 16001 end,
      CreateFrame = function(_, name)
        local f = noopObject()
        if name == "GildenHubEventFrame" then eventFrame = f end
        return f
      end,
      UIParent = noopObject(),
      Minimap = noopObject(),
      SlashCmdList = {},
      UISpecialFrames = {},
      C_AddOns = { GetAddOnMetadata = function(_, field) return ({ Version = "0.0.1" })[field] end },
      InCombatLockdown = function() return false end,
      IsInGuild = function() return true end,
    }
    for k, v in pairs(G) do
      saved[k] = _G[k] == nil and false or _G[k]
      _G[k] = v
    end
  end)

  teardown(function()
    for k, v in pairs(saved) do
      _G[k] = v or nil
    end
    _G.LibStub, _G.GildenHub, _G.GildenHubDB = nil, nil, nil
  end)

  it("lädt alle Dateien, initialisiert die DB und reagiert auf Befehle", function()
    local ns = {}
    for _, path in ipairs(tocFiles()) do
      if path:find("LibDBIcon") then
        -- LibDBIcon braucht echte Minimap-Frames; hier nur Stub
        local lib = _G.LibStub:NewLibrary("LibDBIcon-1.0", 1)
        lib.Register = function(self, name) self.registered = name end
        lib.Show, lib.Hide = function() end, function() end
      else
        assert(loadfile(path))("GildenHub", ns)
      end
    end

    local onEvent = eventFrame.script_OnEvent
    onEvent(eventFrame, "ADDON_LOADED", "Anderes")
    assert.is_nil(ns.db)
    onEvent(eventFrame, "ADDON_LOADED", "GildenHub")
    onEvent(eventFrame, "PLAYER_LOGIN")
    assert.are.equal(_G.GildenHubDB, ns.db)
    assert.are.equal(1, ns.db.dbVersion)
    assert.are.equal("deDE", ns.lang)
    assert.are.equal("GildenHub", _G.LibStub("LibDBIcon-1.0").registered)
    assert.matches("0.0.1 geladen", printed[#printed])

    local slash = _G.SlashCmdList.GILDENHUB
    assert.are.equal("/gh", _G.SLASH_GILDENHUB1)

    slash("")
    assert.is_true(ns.UI.frame:IsShown())
    slash("  ")
    assert.is_false(ns.UI.frame:IsShown())
    _G.GildenHub_OnAddonCompartmentClick()
    assert.is_true(ns.UI.frame:IsShown())

    local before = #printed
    slash("DEBUG")
    assert.is_true(#printed > before + 5)
    local report = table.concat(printed, "\n", before + 1)
    assert.matches("Interface 16001", report)
    assert.matches("LibDataBroker%-1%.1 %d", report)

    slash("minimap")
    assert.is_true(ns.db.config.minimap.hide)
    slash("minimap")
    assert.is_false(ns.db.config.minimap.hide)

    slash("help")
    slash("reset")
    slash("quatsch")
    assert.matches("Unbekannter Befehl \"quatsch\"", printed[#printed])
  end)
end)
