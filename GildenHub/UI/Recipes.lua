-- Rezepte-Tab im Stil des Auktionshauses:
--   links  Gegenstandsarten als aufklappbarer Baum (Model/ItemTree.lua, wie im Auktionshaus)
--   oben   Suchfeld und aufklappbares Filter-Menü (Stufenreichweite, Nur nutzbare, Seltenheit)
--   rechts sortierbare Tabelle: Rezept · Stufe · Gegenstandsstufe · Beruf · Hersteller
--   Tooltip des hergestellten Gegenstands (mit Vergleich per Umschalt) plus Materialien und Hersteller
local _, GH = ...
local L = GH.L
local W = GH.UI.Widgets
local RF = GH.RecipeFilter

local Panel = {}
GH.UI.panels.recipes = Panel

local NAV_WIDTH = 150
local NAV_SLOTS = 18
local NAV_HEIGHT = 21

local state = { query = "", filter = RF.Defaults(), navOffset = 0, mode = "known" }
Panel.state = state
local ui = {}

local function nameOf(id)
  if C_Spell and type(C_Spell.GetSpellName) == "function" then
    return C_Spell.GetSpellName(id)
  end
  return nil
end
Panel.NameOf = nameOf

local function playerLevel()
  return type(UnitLevel) == "function" and UnitLevel("player") or nil
end

----------------------------------------------------------------------
-- Daten
----------------------------------------------------------------------

-- Alle Rezepte der Gilde passend zur Suche, angereichert mit Gegenstandsdaten
-- Fehlende Rezepte: Referenzliste minus Gildenkatalog, gefiltert nach der Suche
-- Quellen-Kürzel (t v q c d a) in lesbaren Text
local SOURCE_KINDS = { "t", "v", "q", "c", "d", "a" }
Panel.SOURCE_KINDS = SOURCE_KINDS
function Panel.SourceText(source)
  if not source or source == "" then
    return L.SOURCE_UNKNOWN
  end
  local parts = {}
  for _, k in ipairs(SOURCE_KINDS) do
    if source:find(k, 1, true) then
      parts[#parts + 1] = L["SOURCE_" .. k]
    end
  end
  local text = table.concat(parts, ", ")
  if source ~= "v" then
    text = text .. " |cff888888" .. L.SOURCE_UNCONFIRMED .. "|r"
  end
  return text
end

function Panel.MissingRows(query)
  local info = GH.db.recipeInfo or {}
  local reference = GH.Reference.Merge()
  local catalog = GH.store:BuildCatalog()
  local q = string.lower(query or "")
  local rows = {}
  for _, m in ipairs(GH.Reference.Missing(reference, catalog)) do
    local name = GH.Catalog.RecipeName(m.id, info, nameOf)
    if q == "" or string.lower(name):find(q, 1, true) then
      rows[#rows + 1] = { id = m.id, name = name, prof = m.prof, crafters = {}, missing = true,
        reqSkill = m.reqSkill, source = m.source, refItem = m.item, refReagents = m.reagents }
    end
  end
  return rows
end

function Panel.BuildRows()
  local info = GH.db.recipeInfo or {}
  local rows
  if state.mode == "missing" then
    rows = Panel.MissingRows(state.query)
  else
    rows = GH.Catalog.Search(GH.store, info, nameOf, { query = state.query })
  end
  for _, row in ipairs(rows) do
    Panel.Enrich(row)
  end
  return rows
end

-- Ergänzt eine Rezeptzeile { id, name, prof, crafters } um Gegenstand, Materialien und Item-Daten.
-- Wird auch vom Auftragsdialog genutzt (gleicher Tooltip, gleiche Materialanzeige).
function Panel.Enrich(row)
  local ri = (GH.db.recipeInfo or {})[row.id]
  row.item = ri and ri.item or row.refItem
  row.reagents = ri and ri.reagents or row.refReagents
  row.qty = ri and ri.qty
  if row.item then
    local it = GH.Items.Get(row.item)
    row.quality, row.ilvl, row.reqLevel = it.quality, it.ilvl, it.reqLevel
    row.classID, row.icon, row.link = it.classID, it.icon, it.link
    row.subclassID, row.equipLoc = it.subclassID, it.equipLoc
    row.canUse = GH.Items.CanUse(row.item)
  end
  row.hasMaterials = RF.Materials(row.reagents, GH.Items.BagCount)
  return row
end

-- Vollständige Zeile für ein Rezept, das jemand in der Gilde kann (nil, wenn niemand)
function Panel.RecipeData(recipeId)
  local e = recipeId and GH.Catalog.Build(GH.store)[recipeId]
  if not e then
    return nil
  end
  return Panel.Enrich({
    id = recipeId, prof = e.prof, crafters = e.crafters,
    name = GH.Catalog.RecipeName(recipeId, GH.db.recipeInfo or {}, nameOf),
  })
end

----------------------------------------------------------------------
-- Gegenstandsarten-Baum links (Auktionshaus-Navigation)
----------------------------------------------------------------------

local tree -- wird beim ersten Aufbau erzeugt

local function treeNames()
  return {
    class = function(c) return GH.Items.ClassName(c) end,
    sub = function(c, sc) return GH.Items.SubClassName(c, sc) end,
    slot = function(loc) return _G[loc] end, -- z. B. INVTYPE_HEAD = "Kopf" (GlobalStrings)
    text = function(key) return L["TREE_" .. key] end,
  }
end

local function navButton(parent)
  return W.NavButton(parent, NAV_WIDTH, NAV_HEIGHT - 1)
end

local function itemTreeLabel(node)
  return GH.ItemTree.Label(node, treeNames())
end

-- /gh debug items: je Rezept die Gegenstandsdaten und der zugeordnete Baumknoten
function Panel.DebugItems(limit)
  limit = limit or 40
  local t = GH.ItemTree.Definition()
  local saved = state.query
  state.query = ""
  local rows = Panel.BuildRows()
  state.query = saved
  table.sort(rows, function(a, b) return (a.name or "") < (b.name or "") end)
  GH.Print("== Gegenstandsarten (%d Rezepte) ==", #rows)
  local perRoot, pending = {}, 0
  for i, r in ipairs(rows) do
    local node = r.classID ~= nil and GH.ItemTree.Locate(t, r) or nil
    if r.item and r.classID == nil then pending = pending + 1 end
    local path = {}
    local n = node
    while n do
      table.insert(path, 1, itemTreeLabel(n))
      n = n.parent
    end
    local root = node
    while root and root.parent do root = root.parent end
    local rootKey = root and root.key or "-"
    perRoot[rootKey] = (perRoot[rootKey] or 0) + 1
    if i <= limit then
      GH.Print("%s | Item %s | Klasse %s/%s | Platz %s | %s", r.name or "?", tostring(r.item),
        tostring(r.classID), tostring(r.subclassID), tostring(r.equipLoc ~= "" and r.equipLoc or "-"),
        #path > 0 and table.concat(path, " > ") or "(kein Knoten)")
    end
  end
  if #rows > limit then
    GH.Print("... %d weitere ausgelassen", #rows - limit)
  end
  local keys = {}
  for k in pairs(perRoot) do keys[#keys + 1] = k end
  table.sort(keys)
  for _, k in ipairs(keys) do
    GH.Print("Summe %s: %d", k, perRoot[k])
  end
  GH.Print("Gegenstandsdaten noch nicht geladen: %d", pending)
end

-- Ebene 0 goldener Knopf, Ebene 1 eingerückter Unterknopf, Ebene 2 Textzeile (wie im Auktionshaus)
local function styleNav(b, node, count)
  b.node = node
  local depth = node and node.depth or 0
  local indent = depth * 10
  b:SetWidth(NAV_WIDTH - indent)
  b:ClearAllPoints()
  b:SetPoint("TOPLEFT", b.slotX + indent, b.slotY)
  local atlasOk = GH.UI.Style.SetAtlas(b.normal, GH.UI.Style.NAV_ATLAS[math.min(depth, 2)])
  if not atlasOk then
    if depth == 0 then
      b.normal:SetColorTexture(0.2, 0.15, 0.08, 0.95)
    elseif depth == 1 then
      b.normal:SetColorTexture(0.13, 0.11, 0.09, 0.95)
    else
      b.normal:SetColorTexture(0, 0, 0, 0)
    end
  end
  local label = node and itemTreeLabel(node) or L.FILTER_TYPE_ALL
  if count then
    label = string.format("%s |cff888888(%d)|r", label, count)
  end
  if depth == 2 then
    label = "|cff888888-|r " .. label
  end
  b:SetText(label)
  local fs = b:GetFontString()
  fs:ClearAllPoints()
  fs:SetPoint("LEFT", 8, 0)
  fs:SetPoint("RIGHT", -4, 0)
  local selected = (node and node.key or nil) == state.filter.treeKey
  b.select:SetShown(selected)
  if depth == 0 then
    fs:SetTextColor(1, 0.82, 0)
  else
    fs:SetTextColor(0.95, 0.95, 0.95)
  end
end

local function renderNav(allRows)
  tree = tree or GH.ItemTree.Definition()
  local counts = GH.ItemTree.Count(tree, allRows)
  local visible = GH.ItemTree.Visible(tree, counts, state.filter.treeKey)
  -- erster Eintrag ist immer "Alle"
  local entries = { { node = nil, count = #allRows } }
  for _, n in ipairs(visible) do
    entries[#entries + 1] = { node = n, count = counts[n.key] }
  end
  local maxOffset = math.max(0, #entries - NAV_SLOTS)
  state.navOffset = math.max(0, math.min(state.navOffset, maxOffset))
  for i, b in ipairs(ui.nav) do
    local e = entries[state.navOffset + i]
    if e then
      styleNav(b, e.node, e.count)
      b:Show()
    else
      b:Hide()
    end
  end
  if ui.navBar then
    ui.navBar:Update(state.navOffset, maxOffset)
  end
end

----------------------------------------------------------------------
-- Filter-Menü (wie "Filter" im Auktionshaus)
----------------------------------------------------------------------

local QUALITY_LABELS = { [0] = "QUALITY_0", "QUALITY_1", "QUALITY_2", "QUALITY_3", "QUALITY_4", "QUALITY_5" }

local function levelBox(parent, onChange)
  local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  box:SetSize(34, 20)
  box:SetAutoFocus(false)
  box:SetNumeric(true)
  box:SetMaxLetters(3)
  box:SetJustifyH("CENTER")
  box:SetScript("OnTextChanged", function(self, userInput)
    if userInput then onChange(RF.ParseLevel(self:GetText())) end
  end)
  box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  return box
end

local check = W.Check

local function createFilterMenu(parent, anchor)
  local m = CreateFrame("Frame", "GildenHubRecipeFilterMenu", parent, "BackdropTemplate")
  m:SetSize(220, 284 + 52 + 22 * 7)
  m:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
  m:SetFrameStrata("DIALOG")
  m:SetBackdrop(GH.UI.BACKDROP)
  m:SetBackdropColor(0, 0, 0, 0.95)
  m:SetBackdropBorderColor(0.8, 0.65, 0.3, 1)
  m:EnableMouse(true)
  m:Hide()

  local y = -10
  local title = m:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("TOPLEFT", 12, y)
  title:SetText(L.FILTER_LEVEL_RANGE)

  y = y - 20
  m.minBox = levelBox(m, function(v)
    state.filter.minLevel = v
    Panel.Refresh()
  end)
  m.minBox:SetPoint("TOPLEFT", 16, y)
  local dash = m:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  dash:SetPoint("LEFT", m.minBox, "RIGHT", 4, 0)
  dash:SetText("-")
  m.maxBox = levelBox(m, function(v)
    state.filter.maxLevel = v
    Panel.Refresh()
  end)
  m.maxBox:SetPoint("LEFT", dash, "RIGHT", 8, 0)

  y = y - 30
  m.usable = check(m, L.FILTER_USABLE, function(v)
    state.filter.usableOnly = v
    Panel.Refresh()
  end)
  m.usable:SetPoint("TOPLEFT", 10, y)

  y = y - 22
  m.materials = check(m, L.FILTER_MATERIALS, function(v)
    state.filter.materialsOnly = v
    if ui.table then ui.table.offset = 0 end
    Panel.Refresh()
  end)
  m.materials:SetPoint("TOPLEFT", 10, y)

  -- Nur für „Fehlend“: benötigte Fertigkeit und Quelle
  y = y - 28
  local sTitle = m:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  sTitle:SetPoint("TOPLEFT", 12, y)
  sTitle:SetText(L.FILTER_SKILL_RANGE)
  y = y - 20
  m.minSkill = levelBox(m, function(v)
    state.filter.minSkill = v
    Panel.Refresh()
  end)
  m.minSkill:SetPoint("TOPLEFT", 16, y)
  local sdash = m:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  sdash:SetPoint("LEFT", m.minSkill, "RIGHT", 4, 0)
  sdash:SetText("-")
  m.maxSkill = levelBox(m, function(v)
    state.filter.maxSkill = v
    Panel.Refresh()
  end)
  m.maxSkill:SetPoint("LEFT", sdash, "RIGHT", 8, 0)

  y = y - 28
  local srcTitle = m:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  srcTitle:SetPoint("TOPLEFT", 12, y)
  srcTitle:SetText(L.FILTER_SOURCE)
  m.sources = {}
  for _, k in ipairs(RF.SOURCES) do
    y = y - 22
    local cb = check(m, L["SOURCE_" .. k], function(v)
      state.filter.sources[k] = v
      Panel.Refresh()
    end)
    cb:SetPoint("TOPLEFT", 10, y)
    m.sources[k] = cb
  end

  y = y - 28
  local qTitle = m:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  qTitle:SetPoint("TOPLEFT", 12, y)
  qTitle:SetText(L.FILTER_QUALITY)

  m.quality = {}
  for _, q in ipairs(RF.QUALITIES) do
    y = y - 22
    local cb = check(m, L[QUALITY_LABELS[q]], function(v)
      state.filter.qualities[q] = v
      Panel.Refresh()
    end)
    cb:SetPoint("TOPLEFT", 10, y)
    cb.label:SetTextColor(GH.Items.QualityColor(q))
    m.quality[q] = cb
  end

  local reset = CreateFrame("Button", nil, m, "UIPanelButtonTemplate")
  reset:SetSize(110, 20)
  reset:SetPoint("BOTTOM", 0, 8)
  reset:SetText(L.FILTER_RESET)
  reset:SetScript("OnClick", function()
    local keep = state.filter
    state.filter = RF.Defaults()
    state.filter.treeKey = keep.treeKey
    state.filter.sortKey, state.filter.descending = keep.sortKey, keep.descending
    m:Sync()
    Panel.Refresh()
  end)

  function m:Sync()
    local f = state.filter
    self.minBox:SetText(f.minLevel and tostring(f.minLevel) or "")
    self.maxBox:SetText(f.maxLevel and tostring(f.maxLevel) or "")
    self.usable:SetChecked(f.usableOnly)
    self.materials:SetChecked(f.materialsOnly)
    self.minSkill:SetText(f.minSkill and tostring(f.minSkill) or "")
    self.maxSkill:SetText(f.maxSkill and tostring(f.maxSkill) or "")
    for k, cb in pairs(self.sources) do
      cb:SetChecked(f.sources[k] ~= false)
    end
    for q, cb in pairs(self.quality) do
      cb:SetChecked(f.qualities[q] ~= false)
    end
  end

  return m
end

----------------------------------------------------------------------
-- Tooltip: Gegenstand + Materialien + Hersteller
----------------------------------------------------------------------

local hovered

local function showCompare()
  local wantCompare = (type(IsModifiedClick) == "function" and IsModifiedClick("COMPAREITEMS"))
    or (type(GetCVarBool) == "function" and GetCVarBool("alwaysCompareItems"))
  if wantCompare and type(GameTooltip_ShowCompareItem) == "function" then
    GameTooltip_ShowCompareItem(GameTooltip)
  end
end

local function hideCompare()
  for _, name in ipairs({ "ShoppingTooltip1", "ShoppingTooltip2" }) do
    local t = _G[name]
    if t and t.Hide then t:Hide() end
  end
end

function Panel.ShowTooltip(row, d)
  if d.detail then
    -- Material-Zeile: Tooltip des Materials
    hovered = nil
    if d.detail == "reagent" then
      GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
      if GameTooltip.SetItemByID then
        GameTooltip:SetItemByID(d.itemID)
      else
        GameTooltip:SetHyperlink("item:" .. d.itemID)
      end
      GameTooltip:Show()
    end
    return
  end
  hovered = row
  row.ghSkipCraftableLine = true -- „Herstellbar von“ steht hier schon unten
  GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
  if d.item then
    if GameTooltip.SetItemByID then
      GameTooltip:SetItemByID(d.item)
    else
      GameTooltip:SetHyperlink("item:" .. d.item)
    end
  else
    GameTooltip:AddLine(d.name)
  end
  GameTooltip:AddLine(" ")
  if d.reagents and #d.reagents > 0 then
    GameTooltip:AddLine(d.qty and d.qty > 1 and string.format(L.TOOLTIP_REAGENTS_FOR, d.qty) or L.TOOLTIP_REAGENTS)
    for _, r in ipairs(d.reagents) do
      local it = GH.Items.Get(r[1])
      local icon = it.icon and ("|T" .. it.icon .. ":14:14|t ") or ""
      local have = GH.Items.BagCount(r[1])
      local color = have >= r[2] and "|cff40ff40" or "|cffff4040"
      GameTooltip:AddLine(string.format("  %dx %s%s  %s(%d)|r", r[2], icon, it.name or ("#" .. r[1]), color, have), 1, 1, 1)
    end
  else
    GameTooltip:AddLine(L.TOOLTIP_NO_REAGENTS, 0.6, 0.6, 0.6)
  end
  -- Auktionshaus: Materialkosten, Preis des Ergebnisses, Gewinn
  if #GH.Prices.Available() > 0 then
    local p = GH.PricesScan.ForRecipe(d)
    if d.reagents and #d.reagents > 0 then
      GameTooltip:AddDoubleLine(L.PRICE_COST, GH.PricesScan.Money(p.cost), 1, 0.82, 0, 1, 1, 1)
    end
    if d.item then
      GameTooltip:AddDoubleLine(L.PRICE_RESULT, GH.PricesScan.Money(p.itemPrice and p.itemPrice * p.qty), 1, 0.82, 0,
        1, 1, 1)
    end
    if p.profit then
      local label = p.profit >= 0 and L.PRICE_PROFIT or L.PRICE_LOSS
      local r, g = p.profit >= 0 and 0.25 or 1, p.profit >= 0 and 1 or 0.25
      GameTooltip:AddDoubleLine(label, GH.PricesScan.Money(math.abs(p.profit)), 1, 0.82, 0, r, g, 0.25)
    end
    if p.sources ~= "" then
      GameTooltip:AddLine(string.format(L.PRICE_SOURCE, p.sources), 0.6, 0.6, 0.6)
    end
  end
  if d.missing then
    GameTooltip:AddLine(d.prof .. ": " .. L.NOBODY_CAN, 1, 0.3, 0.3, true)
    if d.reqSkill then
      GameTooltip:AddLine(string.format(L.TOOLTIP_REQ_SKILL, d.reqSkill), 1, 1, 1)
    end
    GameTooltip:AddLine(L.TOOLTIP_SOURCE .. " " .. Panel.SourceText(d.source), 1, 1, 1, true)
    local me = GH.OrderService and GH.OrderService.Me()
    if me then
      local wished = me and GH.store:IsWished(me, d.id)
      GameTooltip:AddLine(wished and L.TOOLTIP_UNWISH_HINT or L.TOOLTIP_WISH_HINT, 0.5, 0.8, 1)
    end
  else
    GameTooltip:AddLine(d.prof .. ": " .. W.NameList(d.crafters, GH.db.chars), 1, 0.82, 0, true)
    if not d.noOrderHint then
      GameTooltip:AddLine(L.TOOLTIP_ORDER_HINT, 0.5, 0.8, 1)
    end
  end
  local wishedBy = GH.store:WishedBy(d.id)
  if #wishedBy > 0 then
    GameTooltip:AddLine(L.TOOLTIP_WISHED_BY .. " " .. W.NameList(wishedBy, GH.db.chars, 6), 0.4, 0.8, 1, true)
  end
  GameTooltip:Show()
  showCompare()
end

-- Gegenstück zu ShowTooltip für fremde Knöpfe (Auftragsdialog)
function Panel.HideTooltip()
  hovered = nil
  hideCompare()
  GameTooltip:Hide()
end

----------------------------------------------------------------------
-- Aufbau
----------------------------------------------------------------------

function Panel.Create(parent)
  -- Gegenstandsarten-Baum
  ui.nav = {}
  local navFrame = CreateFrame("Frame", nil, parent)
  navFrame:SetPoint("TOPLEFT", 2, -30)
  navFrame:SetSize(NAV_WIDTH, NAV_SLOTS * NAV_HEIGHT)
  navFrame:EnableMouseWheel(true)
  navFrame:SetScript("OnMouseWheel", function(_, delta)
    state.navOffset = state.navOffset - delta * 2
    Panel.Refresh()
  end)
  for i = 1, NAV_SLOTS do
    local b = navButton(navFrame)
    b.slotX, b.slotY = 0, -(i - 1) * NAV_HEIGHT
    b:SetPoint("TOPLEFT", b.slotX, b.slotY)
    b:SetScript("OnClick", function(self)
      local key = self.node and self.node.key or nil
      -- Klick auf den gewählten Knoten klappt ihn wieder zu (geht eine Ebene hoch)
      if key and key == state.filter.treeKey then
        key = self.node.parent and self.node.parent.key or nil
      end
      state.filter.treeKey = key
      ui.table.offset = 0
      Panel.Refresh()
    end)
    ui.nav[i] = b
  end
  ui.navBar = GH.UI.Style.ScrollBar(parent, function(offset)
    state.navOffset = offset
    Panel.Refresh()
  end)
  if ui.navBar then
    ui.navBar:SetPoint("TOPLEFT", navFrame, "TOPRIGHT", 2, -16)
    ui.navBar:SetPoint("BOTTOMLEFT", navFrame, "BOTTOMRIGHT", 2, 16)
  end

  -- Suchleiste
  local search = W.CreateSearch(parent, L.SEARCH_RECIPE_HINT, 230, function(text)
    state.query = text
    if ui.table then ui.table.offset = 0 end
    Panel.Refresh()
  end)
  search:SetPoint("TOPLEFT", NAV_WIDTH + 30, -2)

  local filterButton = W.CreateFilterButton(parent, L.FILTER_BUTTON)
  filterButton:SetPoint("LEFT", search, "RIGHT", 12, 0)
  ui.filterButton = filterButton
  ui.menu = createFilterMenu(parent, filterButton)
  filterButton:SetScript("OnClick", function()
    if ui.menu:IsShown() then
      ui.menu:Hide()
    else
      ui.menu:Sync()
      ui.menu:Show()
    end
  end)
  parent:HookScript("OnHide", function() ui.menu:Hide() end)

  -- Umschalter „Vorhanden / Fehlend“ (SPEC 6)
  ui.modeButtons = {}
  local prev = filterButton
  for _, mode in ipairs({ "known", "missing" }) do
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(80, 22)
    b:SetPoint("LEFT", prev, "RIGHT", mode == "known" and 16 or 2, 0)
    b:SetText(mode == "known" and L.MODE_KNOWN or L.MODE_MISSING)
    b:SetScript("OnClick", function()
      Panel.SetMode(mode)
    end)
    ui.modeButtons[mode] = b
    prev = b
  end

  -- Tabelle
  ui.nameWidth, ui.tableWidth = 224 - 6, 224 + 44 + 44 + 100 + 150
  ui.priceNameWidth = 224 + 44 + 44 - 6
  ui.table = W.CreateTable(parent, {
    { key = "name", label = L.COL_RECIPE, width = 224 },
    { key = "reqLevel", label = L.COL_REQLEVEL, width = 44 },
    { key = "ilvl", label = L.COL_ILVL, width = 44 },
    { key = "prof", label = L.COL_PROFESSION, width = 100 },
    { key = "crafters", label = L.COL_CRAFTERS, width = 150 },
  }, {
    x = NAV_WIDTH + 26, y = -30, numRows = 19,
    onSort = function(key)
      local f = state.filter
      if f.sortKey == key then
        f.descending = not f.descending
      else
        f.sortKey, f.descending = key, false
      end
      Panel.Refresh()
    end,
    onEnter = Panel.ShowTooltip,
    rightClick = true,
    onClick = function(_, d, button)
      -- Rechtsklick auf ein Rezept, das jemand kann: direkt einen Auftrag anlegen
      if button == "RightButton" then
        if not d.detail and not d.missing then
          Panel.HideTooltip()
          GH.UI.panels.orders.OpenNew(d.id)
        elseif d.missing then
          Panel.ToggleWish(d.id)
        end
        return
      end
      Panel.ToggleDetail(d)
    end,
    onLeave = function()
      hovered = nil
      hideCompare()
    end,
  })

  -- Vergleich ein-/ausblenden, wenn Umschalt gedrückt oder losgelassen wird
  GH.RegisterEvent("MODIFIER_STATE_CHANGED", function()
    if hovered and hovered:IsShown() and hovered.data and GameTooltip:IsOwned(hovered) then
      hideCompare()
      Panel.ShowTooltip(hovered, hovered.data)
    end
  end)
end

----------------------------------------------------------------------
-- Detailansicht: Klick auf eine Zeile klappt darunter die Materialien auf
----------------------------------------------------------------------

-- Zeilen für die aufgeklappte Detailansicht (Überschrift + je Material eine Zeile)
local function materialRows(d)
  local out = {}
  local _, list = RF.Materials(d.reagents, GH.Items.BagCount)
  if #list == 0 then
    out[1] = { detail = "info", parent = d, text = L.TOOLTIP_NO_REAGENTS }
    return out
  end
  local prices = GH.PricesScan.ForRecipe(d)
  local hasSource = #GH.Prices.Available() > 0
  out[1] = {
    detail = "header", parent = d,
    text = d.qty and d.qty > 1 and string.format(L.DETAIL_REAGENTS_FOR, d.qty) or L.DETAIL_REAGENTS,
    col2 = hasSource and L.PRICE_UNIT or nil, col3 = hasSource and L.PRICE_TOTAL or nil,
  }
  for i, m in ipairs(list) do
    local p = prices.list[i] or {}
    out[#out + 1] = { detail = "reagent", parent = d, itemID = m.itemID, need = m.need, have = m.have, ok = m.ok,
      unit = p.unit, total = p.total, priced = hasSource }
  end
  -- Auktionshaus: Materialkosten, Preis des Ergebnisses, Gewinn
  if not hasSource then
    out[#out + 1] = { detail = "info", parent = d, text = L.NO_PRICE_SOURCE }
    return out
  end
  out[#out + 1] = { detail = "sum", parent = d, text = prices.missing > 0
    and string.format(L.PRICE_COST_PARTIAL, prices.missing) or L.PRICE_COST, value = prices.cost }
  if d.item then
    local label = prices.qty > 1 and string.format(L.PRICE_RESULT_QTY, prices.qty) or L.PRICE_RESULT
    out[#out + 1] = { detail = "sum", parent = d, text = label,
      value = prices.itemPrice and prices.itemPrice * prices.qty or nil }
    if prices.profit then
      out[#out + 1] = { detail = "profit", parent = d, text = prices.profit >= 0 and L.PRICE_PROFIT or L.PRICE_LOSS,
        value = prices.profit }
    end
  end
  return out
end

-- Materialzeilen plus (bei vorhandenen Rezepten) die Zeile "» Auftrag anlegen"
function Panel.DetailRows(d)
  local out = materialRows(d)
  if state.mode ~= "missing" and GH.UI.panels.orders and GH.UI.panels.orders.OpenNew then
    out[#out + 1] = { detail = "order", parent = d, text = L.DETAIL_ORDER }
  end
  return out
end

function Panel.ToggleDetail(d)
  if d.detail == "order" then
    GH.UI.panels.orders.OpenNew(d.parent.id)
    return
  end
  local id = d.detail and d.parent.id or d.id
  state.expanded = state.expanded ~= id and id or nil
  if d.detail then
    state.expanded = nil
  end
  state.scrollToDetail = state.expanded ~= nil
  Panel.Refresh()
end

local function rowTexture(row, key, layer, r, g, b, a)
  local t = row[key]
  if not t then
    t = row:CreateTexture(nil, layer)
    t:SetAllPoints()
    t:SetColorTexture(r, g, b, a)
    row[key] = t
  end
  return t
end

local function money(v)
  return GH.PricesScan.Money(v)
end

local function fillDetail(row, d)
  local c = row.cells
  for key, cell in pairs(c) do
    if key ~= "name" then cell:SetText("") end
  end
  -- Name über Rezept, Stufe und GS; Beruf-Spalte = Stückpreis, Hersteller-Spalte = Summe (rechtsbündig)
  c.name:SetWidth(ui.priceNameWidth)
  c.prof:SetJustifyH("RIGHT")
  c.crafters:SetJustifyH("RIGHT")
  c.prof:SetTextColor(1, 1, 1)
  c.crafters:SetTextColor(1, 1, 1)
  rowTexture(row, "ghDetailBg", "BACKGROUND", 0, 0, 0, 0.55):Show()
  if d.detail == "reagent" then
    local it = GH.Items.Get(d.itemID)
    local icon = it.icon and ("|T" .. it.icon .. ":14:14|t ") or ""
    local color = d.ok and "|cff40ff40" or "|cffff4040"
    c.name:SetText(string.format("      %s%s  %s%d / %d|r", icon, it.name or ("#" .. d.itemID), color, d.have, d.need))
    c.name:SetTextColor(1, 1, 1)
    if d.priced then
      c.prof:SetText(d.unit and money(d.unit) or "|cff888888-|r")
      c.crafters:SetText(d.total and money(d.total) or "|cff888888" .. GH.L.NO_AH_PRICE .. "|r")
    end
  elseif d.detail == "sum" or d.detail == "profit" then
    c.name:SetText("    " .. d.text)
    c.name:SetTextColor(1, 0.82, 0)
    local text = d.value and money(math.abs(d.value)) or ("|cff888888" .. GH.L.NO_AH_PRICE .. "|r")
    if d.detail == "profit" then
      text = (d.value >= 0 and "|cff40ff40+|r " or "|cffff4040-|r ") .. text
    end
    c.crafters:SetText(text)
  else
    c.name:SetText("    " .. d.text)
    if d.detail == "order" then
      c.name:SetTextColor(0.4, 0.8, 1)
    elseif d.detail == "header" then
      c.name:SetTextColor(1, 0.82, 0)
      c.prof:SetText(d.col2 and ("|cffffd100" .. d.col2 .. "|r") or "")
      c.crafters:SetText(d.col3 and ("|cffffd100" .. d.col3 .. "|r") or "")
    else
      c.name:SetTextColor(0.6, 0.6, 0.6)
      c.name:SetWidth(ui.tableWidth - 30)
    end
  end
end

local function fill(row, d)
  local c = row.cells
  if row.ghSelected then row.ghSelected:Hide() end
  if d.detail then
    fillDetail(row, d)
    return
  end
  if row.ghDetailBg then row.ghDetailBg:Hide() end
  c.name:SetWidth(ui.nameWidth)
  c.prof:SetJustifyH("LEFT")
  c.crafters:SetJustifyH("LEFT")
  if state.expanded == d.id then
    rowTexture(row, "ghSelected", "BACKGROUND", 1, 0.82, 0, 0.15):Show()
  end
  local icon = d.icon and ("|T" .. d.icon .. ":16:16|t ") or ""
  c.name:SetText(icon .. d.name)
  c.name:SetTextColor(GH.Items.QualityColor(d.quality or 1))
  c.reqLevel:SetText(d.reqLevel and d.reqLevel > 0 and tostring(d.reqLevel) or "")
  c.ilvl:SetText(d.ilvl and d.ilvl > 0 and tostring(d.ilvl) or "")
  c.prof:SetText(d.prof)
  if d.missing then
    -- Wunschliste: wer sucht das Rezept?
    local wished = GH.store:WishedBy(d.id)
    if #wished > 0 then
      c.crafters:SetText("|cff66ccff" .. string.format(L.WISHED_COUNT, #wished) .. "|r")
    else
      c.crafters:SetText("|cff888888" .. L.NOBODY_CAN .. "|r")
    end
  else
    c.crafters:SetText(W.NameList(d.crafters, GH.db.chars, 2))
  end
end

-- Fehlendes Rezept auf die eigene Wunschliste setzen oder herunternehmen; geht per Sync an die Gilde
function Panel.ToggleWish(recipeId)
  local me = GH.OrderService.Me()
  if not me then
    return nil
  end
  local now = GH.store:ToggleWish(me, recipeId)
  if now ~= nil then
    GH.Print(now and L.WISH_ADDED or L.WISH_REMOVED, GH.Catalog.RecipeName(recipeId, GH.db.recipeInfo or {}, nameOf))
    if GH.Net and GH.Net.OwnDataChanged then
      GH.Net.OwnDataChanged()
    end
  end
  if GH.Tooltip and GH.Tooltip.Invalidate then
    GH.Tooltip.Invalidate()
  end
  Panel.Refresh()
  return now
end

function Panel.SetMode(mode)
  state.mode = mode
  state.expanded = nil
  if ui.table then ui.table.offset = 0 end
  Panel.Refresh()
end

function Panel.Refresh()
  if not ui.table or not GH.store then
    return
  end
  for mode, b in pairs(ui.modeButtons or {}) do
    if mode == state.mode then b:LockHighlight() else b:UnlockHighlight() end
  end
  local all = Panel.BuildRows()
  tree = tree or GH.ItemTree.Definition()
  if state.filter.treeKey and not tree.byKey[state.filter.treeKey] then
    state.filter.treeKey = nil
  end
  state.filter.treeNode = state.filter.treeKey and tree.byKey[state.filter.treeKey] or nil
  renderNav(all)
  local rows = RF.Apply(all, state.filter, playerLevel())
  local count = #rows
  local expandedAt, extras
  if state.expanded then
    -- Detailzeilen direkt unter dem aufgeklappten Rezept einfügen
    for i, r in ipairs(rows) do
      if r.id == state.expanded then
        extras = Panel.DetailRows(r)
        for j, extra in ipairs(extras) do
          table.insert(rows, i + j, extra)
        end
        expandedAt = i
        break
      end
    end
  end
  -- aufgeklappte Details ganz sichtbar machen
  if expandedAt and state.scrollToDetail then
    local t = ui.table
    local last = expandedAt + #extras
    if last > t.offset + t.numRows then
      t.offset = math.min(expandedAt - 1, last - t.numRows)
    end
  end
  state.scrollToDetail = nil
  ui.table:SetData(rows, fill, state.mode == "missing" and L.NO_MISSING or L.NO_RECIPES)
  ui.table:SetSortIndicator(state.filter.sortKey, state.filter.descending)
  local ftext = RF.IsActive(state.filter) and L.FILTER_BUTTON_ACTIVE or L.FILTER_BUTTON
  ui.filterButton:SetText(ui.filterButton.arrow and ftext or (ftext .. " >"))
  GH.UI.SetStatus(string.format(state.mode == "missing" and L.STATUS_MISSING or L.STATUS_RECIPES, count))
end
