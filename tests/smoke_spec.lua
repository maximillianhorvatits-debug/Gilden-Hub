-- Lädt alle Dateien aus der .toc in einer Schein-WoW-Umgebung und
-- ruft /gh, /gh debug usw. auf. Findet Tippfehler und Ladefehler,
-- ersetzt aber nicht den Test im Spiel.

local noopObject

-- Methoden, die im Schein-Frame etwas zurückgeben müssen
local special = {
  IsShown = function(self) return rawget(self, "_shown") == true end,
  Show = function(self)
    rawset(self, "_shown", true)
    local fn = rawget(self, "script_OnShow")
    if fn then fn(self) end
  end,
  Hide = function(self) rawset(self, "_shown", false) end,
  SetText = function(self, text) rawset(self, "_text", text) end,
  GetText = function(self) return rawget(self, "_text") end,
  GetChecked = function(self) return rawget(self, "_checked") end,
  SetChecked = function(self, v) rawset(self, "_checked", v) end,
  GetPoint = function() return "CENTER", nil, "CENTER", 10, 20 end,
  GetFrameLevel = function() return 1 end,
  SetScript = function(self, name, fn) rawset(self, "script_" .. name, fn) end,
  GetScript = function(self, name) return rawget(self, "script_" .. name) end,
}

noopObject = function()
  return setmetatable({}, {
    __index = function(self, key)
      if special[key] then
        return special[key]
      end
      -- Echte Frames haben nur großgeschriebene Methoden; eigene Felder sind sonst nil
      if not key:match("^%u") then
        return nil
      end
      -- Get.../Create... liefern ein weiteres Schein-Objekt (z. B. GetFontString, CreateTexture)
      if key:match("^Get") or key:match("^Create") then
        return function()
          local child = rawget(self, "_child_" .. key)
          if not child then
            child = noopObject()
            rawset(self, "_child_" .. key, child)
          end
          return child
        end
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
      GetServerTime = function() return 1800000000 end,
      time = os.time,
      date = os.date,
      C_Timer = { After = function(_, fn) fn() end },
      C_GuildInfo = { GuildRoster = function() _G._rosterRequests = (_G._rosterRequests or 0) + 1 end },
      GetGuildInfo = function() return "Die Testgilde" end,
      GetNumGuildMembers = function() return 4, 2 end,
      GetGuildRosterInfo = function(i)
        local r = ({
          { "Anna Beispiel", "Gildenmeister", 0, 60, "Magierin", "Sturmwind", "Alchemie 300", "", true, 0, "MAGE" },
          { "Bernd von Testhausen", "Offizier", 1, 42, "Krieger", "", "", "", false, 0, "WARRIOR" },
          { "Pét Nat", "Offizier", 1, 57, "Jäger", "Orgrimmar", "", "", true, 0, "HUNTER" },
          { "Carla Muster", "Mitglied", 4, 12, "Priesterin", "", "", "", false, 0, "PRIEST" },
        })[i]
        return unpack(r)
      end,
      GetGuildRosterLastOnline = function(i)
        if i == 2 then return 0, 0, 3, 5 end
        return nil
      end,
      C_ClassColor = { GetClassColor = function() return { r = 1, g = 0.5, b = 0 } end },
      GameTooltip = noopObject(),
      UnitFullName = function() return "Pét", "Nat" end,
      UnitName = function() return "Pét" end,
      GetRealmName = function() return "" end,
      GetProfessions = function() return 1, 2, nil, 4, nil end,
      GetProfessionInfo = function(i)
        if i == 1 then return "Alchemie", 1, 120, 150, 1, 0, 171 end
        if i == 2 then return "Kräuterkunde", 1, 130, 150, 1, 0, 182 end
        if i == 4 then return "Angeln", 1, 40, 75, 1, 0, 356 end
      end,
      C_TradeSkillUI = {
        IsTradeSkillReady = function() return _G._tsOpen == true end,
        IsTradeSkillLinked = function() return _G._tsLinked == true end,
        GetBaseProfessionInfo = function()
          return { professionID = 171, professionName = "Alchemie", skillLevel = 125, maxSkillLevel = 150 }
        end,
        GetAllRecipeIDs = function()
          local ids = {}
          for i = 1, (_G._tsCount or 10) do ids[i] = 2000 + i end
          return ids
        end,
        GetRecipeInfo = function(id)
          return { recipeID = id, name = "R" .. id, learned = id % 2 == 0, categoryID = id % 5 == 0 and 0 or 10 }
        end,
        GetRecipeSchematic = function(id)
          return { recipeID = id, outputItemID = 5000 + id, quantityMin = 1, reagentSlotSchematics = {
            { reagentType = 1, quantityRequired = 4, reagents = { { itemID = 900 } } },
            { reagentType = 0, quantityRequired = 1, reagents = { { itemID = 901 } } }, -- optional, wird ignoriert
          } }
        end,
      },
      C_Spell = { GetSpellName = function(id) return "Spell" .. id end },
      C_ChatInfo = {
        RegisterAddonMessagePrefix = function(prefix) _G._prefix = prefix return true end,
        SendAddonMessage = function(prefix, msg, channel)
          _G._addonSent = _G._addonSent or {}
          table.insert(_G._addonSent, { prefix = prefix, msg = msg, channel = channel })
          return 0
        end,
        InChatMessagingLockdown = function() return false end,
      },
      C_Item = {
        GetItemInfo = function(id)
          if id == 900 then return "Leichtes Leder", "link900", 1, 5, 0, "", "", 20, "", 111, 0, 7, 6 end
          if id >= 7000 then return "Item" .. id, "link" .. id, 2, 20, 15, "", "", 1, "", 222, 0, 4, 2 end
          return nil
        end,
        GetItemInfoInstant = function(id) return id, "", "", "", 333, 15, 0 end,
        RequestLoadItemDataByID = function() _G._itemRequests = (_G._itemRequests or 0) + 1 end,
        GetItemClassInfo = function(c) return "Klasse" .. c end,
        GetItemQualityColor = function() return 0.1, 0.2, 0.3 end,
        GetItemCount = function(id) return id == 900 and (_G._bag900 or 0) or 0 end,
      },
      C_PlayerInfo = { CanUseItem = function() return true end },
      UnitLevel = function() return 57 end,
      Enum = { TooltipDataType = { Item = 0 } },
      TooltipDataProcessor = {
        AddTooltipPostCall = function(_, fn) _G._tooltipFn = fn end,
      },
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
    _G.LibStub, _G.GildenHub, _G.GildenHubDB, _G._rosterRequests = nil, nil, nil, nil
    _G._tsOpen, _G._tsLinked, _G._tsCount, _G._tooltipFn, _G._itemRequests = nil, nil, nil, nil, nil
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

    -- M1: Roster-Scan nach GUILD_ROSTER_UPDATE
    assert.is_true((_G._rosterRequests or 0) >= 1)
    onEvent(eventFrame, "GUILD_ROSTER_UPDATE")
    local chars = ns.db.chars
    assert.is_truthy(chars["Bernd von Testhausen"])
    assert.are.equal("WARRIOR", chars["Bernd von Testhausen"].class)
    assert.are.equal(1800000000 - (3 * 86400 + 5 * 3600), chars["Bernd von Testhausen"].lastSeen)
    assert.is_true(chars["Anna Beispiel"].online)
    assert.are.equal("Die Testgilde", ns.db.guild.name)
    assert.are.equal("Offizier", ns.db.guild.ranks[1])

    -- Mitglieder-Tab zeigt die Zeilen
    local rows = ns.UI.panels.members
    assert.are.equal("members", ns.UI.activeTab)
    assert.are.equal("4 Mitglieder, 2 online · 1 von 4 nutzen GildenHub", ns.UI.frame.status:GetText())
    rows.state.sortKey = "lastSeen"
    rows.Refresh()
    local firstRow = ns.UI.frame.contents.members -- Inhalte sind gebaut
    assert.is_true(firstRow.created)

    -- /gh debug roster
    before = #printed
    slash("debug roster")
    report = table.concat(printed, "\n", before + 1)
    assert.matches('"Bernd von Testhausen"', report)
    assert.matches("Gespeichert: 4 Mitglieder, 2 online", report)

    -- M2: Berufe beim Login gespeichert, eigener Name aus UnitFullName
    local me = chars["Pét Nat"]
    assert.is_truthy(me)
    assert.is_true(me.hasAddon)
    assert.are.equal(120, me.professions["Alchemie"].skill)
    assert.are.equal(171, me.professions["Alchemie"].skillLine)
    assert.are.equal(40, me.professions["Angeln"].skill)
    assert.are.same({}, me.professions["Alchemie"].recipes)

    -- Fenster nicht bereit: nichts passiert
    onEvent(eventFrame, "TRADE_SKILL_SHOW")
    assert.are.same({}, me.professions["Alchemie"].recipes)

    -- Fenster offen: 10 Rezepte, 5 gelernt
    _G._tsOpen = true
    onEvent(eventFrame, "TRADE_SKILL_LIST_UPDATE")
    assert.are.same({ 2002, 2004, 2006, 2008, 2010 }, me.professions["Alchemie"].recipes)
    assert.are.equal(125, me.professions["Alchemie"].skill)
    assert.are.equal(10, #ns.db.recipeRef["Alchemie"])
    assert.matches("Rezepte gespeichert: Alchemie, 5 von 10 gelernt", printed[#printed])

    -- Teil-Scan (nur 2 Rezepte) wird abgelehnt
    _G._tsCount = 4
    onEvent(eventFrame, "TRADE_SKILL_LIST_UPDATE")
    assert.are.equal(5, #me.professions["Alchemie"].recipes)
    assert.are.equal("partial", ns.Professions.lastRecipeScan.result)

    -- Fremdes (verlinktes) Fenster wird nicht gespeichert
    _G._tsCount, _G._tsLinked = 20, true
    onEvent(eventFrame, "TRADE_SKILL_LIST_UPDATE")
    assert.are.equal(5, #me.professions["Alchemie"].recipes)
    _G._tsLinked = false

    before = #printed
    slash("debug prof")
    report = table.concat(printed, "\n", before + 1)
    assert.matches("Eigener Name: Pét Nat", report)
    assert.matches("GetAllRecipeIDs: 20 gesamt, 10 gelernt", report)
    assert.matches("Gespeichert: Alchemie", report)

    -- M3: Namens-Cache, Tabs, Suche, Tooltip
    assert.are.equal("R2002", ns.db.recipeInfo[2002].name)
    assert.are.equal(7002, ns.db.recipeInfo[2002].item)
    ns.UI.SelectTab("professions")
    assert.matches("Berufe in der Gilde", ns.UI.frame.status:GetText())
    ns.UI.SelectTab("recipes")
    assert.matches("Rezepte gefunden", ns.UI.frame.status:GetText())
    ns.UI.panels.recipes.state.query = "r2004"
    ns.UI.panels.recipes.Refresh()
    assert.are.equal("1 Rezepte gefunden", ns.UI.frame.status:GetText())
    local added
    local tip = { AddLine = function(_, text) added = text end }
    _G.GameTooltip = tip
    _G._tooltipFn(tip, { id = 7004 })
    assert.matches("Herstellbar von:.*Pét Nat", added)
    added = nil
    _G._tooltipFn(tip, { id = 1 })
    assert.is_nil(added)
    -- Rezepte-Tab: Reagenzien, Gegenstandsdaten, Filter, Tooltip
    assert.are.same({ { 900, 4 } }, ns.db.recipeInfo[2004].reagents)
    local panel = ns.UI.panels.recipes
    panel.state.query = ""
    panel.Refresh()
    assert.are.equal("5 Rezepte gefunden", ns.UI.frame.status:GetText())
    local built = panel.BuildRows()
    assert.are.equal(20, built[1].ilvl)
    assert.are.equal(15, built[1].reqLevel)
    assert.are.equal(4, built[1].classID)
    panel.state.filter.maxLevel = 10
    panel.Refresh()
    assert.are.equal("0 Rezepte gefunden", ns.UI.frame.status:GetText())
    panel.state.filter.maxLevel = nil
    panel.state.filter.qualities[2] = false
    panel.Refresh()
    assert.are.equal("0 Rezepte gefunden", ns.UI.frame.status:GetText())
    panel.state.filter.qualities[2] = true
    panel.state.filter.classID = 7
    panel.Refresh()
    assert.are.equal("0 Rezepte gefunden", ns.UI.frame.status:GetText())
    panel.state.filter.classID = nil
    panel.state.filter.treeKey = "consumable"
    panel.Refresh()
    assert.are.equal("0 Rezepte gefunden", ns.UI.frame.status:GetText())
    panel.state.filter.treeKey = "armor"
    panel.Refresh()
    assert.are.equal("5 Rezepte gefunden", ns.UI.frame.status:GetText())
    panel.state.filter.treeKey = nil
    panel.state.filter.sortKey = "ilvl"
    panel.Refresh()
    before = #printed
    slash("debug items")
    report = table.concat(printed, "\n", before + 1)
    assert.matches("Gegenstandsarten %(5 Rezepte%)", report)
    assert.matches("Summe armor: 5", report)
    before = #printed
    slash("debug ui")
    assert.matches("UI%-Vorlagen", table.concat(printed, "\n", before + 1))

    -- M4: HELLO beim Login über GUILD gesendet, PROF eines anderen Spielers kommt an
    assert.are.equal("GILDENHUB", _G._prefix)
    assert.is_truthy(_G._addonSent and _G._addonSent[1])
    assert.are.equal("GUILD", _G._addonSent[1].channel)
    assert.matches("^1HELLO:", _G._addonSent[1].msg)
    local payload = ns.Protocol.Encode("PROF", {
      o = "Bernd von Testhausen", c = "Bernd von Testhausen", v = "0.5.0", r = 3,
      f = { Schmiedekunst = { s = 187, m = 225, r = 2, i = { 2661, 2662 } } },
    })
    for _, frame in ipairs(ns.Protocol.Split(payload, 7)) do
      onEvent(eventFrame, "CHAT_MSG_ADDON", "GILDENHUB", frame, "GUILD", "Bernd")
    end
    local bernd = chars["Bernd von Testhausen"]
    assert.is_true(bernd.hasAddon)
    assert.are.equal(187, bernd.professions["Schmiedekunst"].skill)
    assert.are.equal("R2661", ns.db.recipeInfo[2661].name)
    before = #printed
    slash("debug sync")
    report = table.concat(printed, "\n", before + 1)
    assert.matches("== Sync ==", report, 1, true)
    assert.matches("PROF=1", report)
    assert.matches("Bernd von Testhausen %(rev 3", report)

    local lines, itemShown = {}, nil
    _G.GameTooltip = setmetatable({
      AddLine = function(_, text) lines[#lines + 1] = text end,
      SetItemByID = function(_, id) itemShown = id end,
    }, { __index = function() return function() end end })
    panel.ShowTooltip({}, built[1])
    assert.are.equal(built[1].item, itemShown)
    local tipText = table.concat(lines, "\n")
    assert.matches("Materialien", tipText)
    assert.matches("4x |T111:14:14|t Leichtes Leder", tipText, 1, true)

    -- Detailansicht: Klick klappt Materialien mit Vorhanden / Benötigt auf
    local first = panel.BuildRows()[1]
    panel.ToggleDetail(first)
    local data = panel.state.expanded and ns.UI.panels.recipes
    assert.is_truthy(data)
    local details = panel.DetailRows(first)
    assert.are.equal("header", details[1].detail)
    assert.are.same({ 900, 4, 0, false }, { details[2].itemID, details[2].need, details[2].have, details[2].ok })
    assert.are.equal("7 Rezepte gefunden", ns.UI.frame.status:GetText())
    -- Filter „Material vorhanden“ und Taschen-Update
    panel.state.filter.materialsOnly = true
    panel.Refresh()
    assert.are.equal("0 Rezepte gefunden", ns.UI.frame.status:GetText())
    _G._bag900 = 4
    onEvent(eventFrame, "BAG_UPDATE_DELAYED")
    assert.are.equal("7 Rezepte gefunden", ns.UI.frame.status:GetText())
    assert.is_true(panel.DetailRows(first)[2].ok)
    -- ohne Preis-Addon: Hinweis statt Preis
    local rowsNoPrice = panel.DetailRows(first)
    assert.are.equal("info", rowsNoPrice[#rowsNoPrice - 1].detail)
    -- letzte Detailzeile: „» Auftrag anlegen“
    assert.are.equal("order", rowsNoPrice[#rowsNoPrice].detail)
    -- AH-Preise über Auctionator: Material 900 kostet 50c, Ergebnis 1g
    _G.Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(caller, id)
      assert.are.equal("GildenHub", caller)
      if id == 900 then return 50 end
      if id == first.item then return 10000 end
    end } } }
    local priced = panel.DetailRows(first)
    assert.are.equal(50, priced[2].unit)
    assert.are.equal(200, priced[2].total)
    assert.are.equal("sum", priced[3].detail)
    assert.are.equal(200, priced[3].value)
    assert.are.equal(10000, priced[4].value)
    assert.are.equal("profit", priced[5].detail)
    assert.are.equal(9800, priced[5].value)
    assert.are.equal("order", priced[6].detail)
    panel.Refresh()
    before = #printed
    slash("debug prices")
    assert.matches("Verfügbar: Auctionator", table.concat(printed, "\n", before + 1))
    _G.Auctionator = nil
    panel.state.filter.materialsOnly = false
    panel.ToggleDetail(first)
    assert.is_nil(panel.state.expanded)

    -- M5: Umschalter „Fehlend“ mit mitgelieferter Referenzliste (Data/Recipes.lua)
    panel.SetMode("missing")
    local total = 0
    for _, set in pairs(ns.RecipeData.recipes) do
      for _ in pairs(set) do total = total + 1 end
    end
    -- Bernd kann 2661 und 2662 (Schmiedekunst), die fehlen also nicht
    assert.are.equal(string.format("%d Rezepte kann niemand in der Gilde", total - 2), ns.UI.frame.status:GetText())
    local missingRows = panel.BuildRows()
    assert.is_true(missingRows[1].missing)
    assert.is_truthy(missingRows[1].source)
    -- Quelle und Fertigkeit filtern
    panel.state.filter.maxSkill = 1
    panel.Refresh()
    local low = tonumber(ns.UI.frame.status:GetText():match("^(%d+)"))
    assert.is_true(low > 0 and low < total - 2)
    panel.state.filter.maxSkill = nil
    for _, k in ipairs(ns.RecipeFilter.SOURCES) do panel.state.filter.sources[k] = false end
    panel.Refresh()
    assert.are.equal("0 Rezepte kann niemand in der Gilde", ns.UI.frame.status:GetText())
    panel.state.filter = ns.RecipeFilter.Defaults()
    -- Wunschliste: Rechtsklick auf ein fehlendes Rezept
    local wishId = missingRows[1].id
    local revBefore = chars["Pét Nat"].dataRev
    assert.is_true(panel.ToggleWish(wishId))
    assert.are.same({ "Pét Nat" }, ns.store:WishedBy(wishId))
    assert.are.equal(revBefore + 1, chars["Pét Nat"].dataRev)
    -- Rezept-Gegenstand „Muster: <Rezeptname>“ zeigt im Tooltip, wer es sucht
    local wishName = ns.Catalog.RecipeName(wishId, ns.db.recipeInfo, panel.NameOf)
    local realGet, realInstant = ns.Items.Get, _G.C_Item.GetItemInfoInstant
    ns.Items.Get = function(id) if id == 4242 then return { name = "Muster: " .. wishName } end return realGet(id) end
    _G.C_Item.GetItemInfoInstant = function(id) return id, "", "", "", 1, id == 4242 and 9 or 15, 0 end
    ns.Tooltip.Invalidate()
    assert.are.equal(wishId, ns.Tooltip.WishedRecipeFor(4242))
    assert.matches("Rezept gesucht von: ", ns.Tooltip.WishLineFor(4242), 1, true)
    assert.is_nil(ns.Tooltip.WishedRecipeFor(900))
    ns.Items.Get, _G.C_Item.GetItemInfoInstant = realGet, realInstant
    assert.is_false(panel.ToggleWish(wishId))
    assert.are.same({}, ns.store:WishedBy(wishId))
    before = #printed
    slash("debug missing")
    report = table.concat(printed, "\n", before + 1)
    assert.matches("Daten: ProfessionDB", report)
    assert.matches("Schmiedekunst: Referenz %d+, Gilde kann 2, fehlend", report)
    panel.SetMode("known")

    -- M6: Aufträge. Pét Nat bestellt bei Bernd (kann 2661), Bernd nimmt an und stellt her,
    -- Pét Nat bestätigt den Erhalt. Live-Abgleich über ORDER-Nachrichten.
    local op = ns.UI.panels.orders
    local function receiveOrder(by, order)
      local msg = ns.Protocol.Encode("ORDER", { o = by, d = order })
      for _, frame in ipairs(ns.Protocol.Split(msg, 250)) do
        onEvent(eventFrame, "CHAT_MSG_ADDON", "GILDENHUB", frame, "GUILD", by)
      end
    end
    local function sentOrder()
      for _, m in ipairs(_G._addonSent) do
        if m.msg:find("ORDER:", 1, true) then return true end
      end
      return false
    end
    local d = op.OpenNew(2661)
    assert.are.equal("orders", ns.UI.activeTab)
    assert.are.equal(2661, d.fields.recipeId)
    d.fields.crafter = "Bernd von Testhausen"
    d.fields.quantity = 0
    assert.is_nil(op.SubmitDialog())
    assert.are.equal("Menge muss 1 bis 999 sein.", d.error:GetText())
    d.fields.quantity = 2
    local order = op.SubmitDialog()
    assert.are.equal("Pét Nat#1", order.id)
    assert.are.equal("OFFEN", order.status)
    assert.is_true(sentOrder())
    assert.are.equal("Aufträge: 0 herstellen · 1 bestellt · 0 offen", ns.UI.frame.status:GetText())
    -- Bernd nimmt an (Fälschung durch Carla wird abgelehnt)
    local bctx = { actor = "Bernd von Testhausen", now = 1800000100 }
    local accepted = ns.Orders.Transition(order, "ANGENOMMEN", bctx)
    local forged = ns.Orders.Transition(order, "ANGENOMMEN", bctx)
    forged.updatedBy = "Carla Muster"
    receiveOrder("Carla Muster", forged)
    assert.are.equal("OFFEN", ns.db.orders[order.id].status)
    before = #printed
    receiveOrder("Bernd von Testhausen", accepted)
    assert.are.equal("ANGENOMMEN", ns.db.orders[order.id].status)
    assert.matches("Angenommen %(von Bernd von Testhausen%)", table.concat(printed, "\n", before + 1))
    local crafted = ns.Orders.Transition(accepted, "HERGESTELLT", { actor = "Bernd von Testhausen", now = 1800000200 })
    receiveOrder("Bernd von Testhausen", crafted)
    local can = ns.OrderService.Actions(ns.db.orders[order.id])
    assert.are.equal("UEBERGEBEN", can.next)
    assert.is_false(can.edit)
    op.state.view = "requested"
    op.state.selected = order.id
    op.Refresh()
    assert.is_true(ns.OrderService.Transition(order.id, can.next) ~= nil)
    assert.are.equal("UEBERGEBEN", ns.db.orders[order.id].status)
    assert.are.equal("Aufträge: 0 herstellen · 0 bestellt · 0 offen", ns.UI.frame.status:GetText())
    -- Bernd bestellt „irgendwer“ ein Rezept, das Pét Nat kann: landet unter „Offen“
    local open = ns.Orders.Create({ requester = "Bernd von Testhausen", recipeId = 2002, quantity = 1 },
      "Bernd von Testhausen#1", 1800000300)
    before = #printed
    receiveOrder("Bernd von Testhausen", open)
    assert.matches("Neuer Auftrag von Bernd von Testhausen", table.concat(printed, "\n", before + 1))
    assert.are.equal("Aufträge: 0 herstellen · 0 bestellt · 1 offen", ns.UI.frame.status:GetText())
    assert.are.equal(1, #op.BuildRows("open"))
    -- Annehmen macht mich zum Hersteller
    local mine = ns.OrderService.Transition(open.id, "ANGENOMMEN")
    assert.are.equal("Pét Nat", mine.crafter)
    assert.are.equal("Aufträge: 1 herstellen · 0 bestellt · 0 offen", ns.UI.frame.status:GetText())
    -- Bearbeiten und Abbrechen eines eigenen Auftrags
    local second = ns.OrderService.Create({ recipeId = 2661, quantity = 1 })
    assert.are.equal("Pét Nat#2", second.id)
    assert.are.equal(5, ns.OrderService.Edit(second.id, { quantity = 5 }).quantity)
    assert.are.equal("ABGEBROCHEN", ns.OrderService.Transition(second.id, "ABGEBROCHEN").status)
    -- Direktauftrag per Rechtsklick im Rezepte-Reiter: Dialog mit Rezept, Materialien Vorhanden / Benötigt
    ns.UI.SelectTab("recipes")
    local rrow = panel.BuildRows()[1]
    _G._bag900 = 4
    local dlg = op.OpenNew(rrow.id)
    assert.are.equal("orders", ns.UI.activeTab)
    assert.are.equal(rrow.id, dlg.fields.recipeId)
    assert.are.equal(rrow.name, dlg.query)
    assert.are.equal("Materialien für 1x (Vorhanden / Benötigt):", dlg.matHeader:GetText())
    assert.matches("4 / 4", dlg.matLines[1]:GetText(), 1, true)
    dlg.qty:SetText("3")
    dlg.fields.quantity = 3
    op.OnBagUpdate()
    assert.matches("4 / 12", dlg.matLines[1]:GetText(), 1, true)
    _G._bag900 = 12
    onEvent(eventFrame, "BAG_UPDATE_DELAYED")
    assert.matches("12 / 12", dlg.matLines[1]:GetText(), 1, true)
    _G._bag900 = 0
    -- Suchergebnisse und gewähltes Rezept zeigen den Tooltip des Rezepte-Reiters
    assert.is_truthy(dlg.results[1].data and dlg.results[1].data.reagents)
    assert.is_true(dlg.results[1].data.noOrderHint)
    panel.ShowTooltip({}, dlg.results[1].data)
    panel.HideTooltip()
    dlg:Hide()

    -- Einkaufsliste: eigener offener Auftrag, Besteller bringt Material (Rezept 2002 braucht 4x 900)
    _G._bag900 = 1
    local shopOrder = ns.OrderService.Create({ recipeId = 2002, quantity = 1, materials = "customer" })
    local shop = op.ShoppingRows()
    assert.are.same({ itemID = 900, need = 4, have = 1, missing = 3 },
      { itemID = shop[1].shop.itemID, need = shop[1].shop.need, have = shop[1].shop.have, missing = shop[1].shop.missing })
    op.state.view = "shopping"
    op.Refresh()
    _G._bag900 = 0
    -- Login-Übersicht und Schalter
    before = #printed
    assert.is_true(ns.OrderService.LoginNotice())
    report = table.concat(printed, "\n", before + 1)
    assert.matches("1 warten auf dich", report, 1, true)
    assert.matches("Einkaufsliste: 1 Materialien fehlen", report, 1, true)
    slash("notice")
    assert.is_false(ns.OrderService.NoticeEnabled())
    slash("notice")
    assert.is_true(ns.OrderService.NoticeEnabled())
    -- abgeschlossene alte Aufträge werden aufgeräumt
    ns.db.orders["Pét Nat#2"].updatedAt = 0
    assert.are.equal(1, ns.OrderService.Prune())
    assert.is_nil(ns.db.orders["Pét Nat#2"])
    ns.OrderService.Transition(shopOrder.id, "ABGEBROCHEN")
    op.state.view = "crafting"

    before = #printed
    slash("debug orders")
    report = table.concat(printed, "\n", before + 1)
    assert.matches("== Aufträge ==", report, 1, true)
    assert.matches("Pét Nat#1", report, 1, true)
    ns.UI.SelectTab("members")

    -- Terminplaner: Termin anlegen, anmelden, Reiter, Nachricht eines anderen, Debug
    local ev = assert(ns.EventService.Create({ title = "Geschmolzener Kern", at = 1800000000 + 86400, kind = "raid",
      size = 40 }))
    assert.are.equal("Pét Nat#1", ev.id)
    ns.UI.SelectTab("events")
    local ep = ns.UI.panels.events
    assert.are.equal(ev.id, ep.state.selected)
    assert.are.equal(1, #ns.EventService.Unanswered())
    assert.is_truthy(ns.EventService.SignUp(ev.id, "yes", "heal"))
    assert.matches("Zugesagt 1 %(Tank 0 · Heiler 1", ns.UI.frame.status:GetText())
    assert.are.equal(0, #ns.EventService.Unanswered())
    -- Bernd sagt per Nachricht als Tank zu
    local su = ns.Protocol.Encode("SIGNUP", { o = "Bernd von Testhausen", e = ev.id, c = "Bernd von Testhausen",
      s = "yes", r = "tank", v = 1, t = 1800000050 })
    for _, frame in ipairs(ns.Protocol.Split(su, 31)) do
      onEvent(eventFrame, "CHAT_MSG_ADDON", "GILDENHUB", frame, "GUILD", "Bernd von Testhausen")
    end
    assert.matches("Zugesagt 2 %(Tank 1 · Heiler 1", ns.UI.frame.status:GetText())
    -- Dialog: neuer Termin mit ungültiger Uhrzeit, dann gültig
    local dlgE = ep.OpenDialog("new")
    dlgE.titleBox:SetText("Dungeon")
    dlgE.timeBox:SetText("25:00")
    assert.is_nil(ep.SubmitDialog())
    dlgE.timeBox:SetText("19:30")
    assert.is_truthy(ep.SubmitDialog())
    before = #printed
    slash("debug events")
    report = table.concat(printed, "\n", before + 1)
    assert.matches("== Termine ==", report, 1, true)
    assert.matches("Geschmolzener Kern", report, 1, true)
    assert.matches("ja 2 %(T1 H1 D0%)", report)

    -- Gildenbank: Scan beim Öffnen (Schein-APIs), Reiter, Tooltip-Zeile, Debug
    _G.GetNumGuildBankTabs = function() return 2 end
    _G.GetGuildBankTabInfo = function(t) return "Fach" .. t, 133, true end
    _G.GetCurrentGuildBankTab = function() return 1 end
    _G.GetGuildBankItemLink = function(t, slot)
      if t == 1 and (slot == 1 or slot == 3) then return "|Hitem:900::|h[Leichtes Leder]|h" end
    end
    _G.GetGuildBankItemInfo = function(_, slot) return 111, slot == 1 and 20 or 5 end
    _G.GetGuildBankMoney = function() return 1234567 end
    assert.are.equal(1, ns.BankService.Scan())
    assert.are.equal(25, ns.BankService.Count(900))
    assert.are.equal(0, ns.BankService.Scan()) -- gleicher Inhalt: nichts Neues
    ns.UI.SelectTab("bank")
    assert.are.equal("1 Gegenstände", ns.UI.frame.status:GetText())
    assert.are.equal("Gildenbank: 25", string.format(ns.L.TOOLTIP_BANK, ns.BankService.Count(900)))
    before = #printed
    slash("debug bank")
    assert.matches("Fach 1 Fach1: 1 Gegenstände", table.concat(printed, "\n", before + 1), 1, true)
    _G.GetNumGuildBankTabs, _G.GetGuildBankTabInfo, _G.GetCurrentGuildBankTab = nil, nil, nil
    _G.GetGuildBankItemLink, _G.GetGuildBankItemInfo, _G.GetGuildBankMoney = nil, nil, nil

    -- Twinks: Anna gehört (hier künstlich) zum selben Account
    ns.db.account.chars["Anna Beispiel"] = true
    assert.is_true(ns.store:RefreshOwnAlts())
    assert.are.equal("Pét Nat", ns.store:MainOf("Anna Beispiel"))
    assert.are.same({ "Anna Beispiel", "Pét Nat" }, ns.store:CharSnapshot("Pét Nat").a)
    slash("main")
    before = #printed
    slash("debug alts")
    assert.matches("Haupt: Pét Nat", table.concat(printed, "\n", before + 1), 1, true)
    ns.UI.SelectTab("members")

    -- Mitglied tritt aus: bleibt gespeichert, wird aber ausgeblendet
    _G.GetNumGuildMembers = function() return 3, 2 end
    onEvent(eventFrame, "GUILD_ROSTER_UPDATE")
    assert.is_false(chars["Carla Muster"].inGuild)
    assert.are.equal("3 Mitglieder, 2 online · 2 von 3 nutzen GildenHub", ns.UI.frame.status:GetText())
  end)
end)
