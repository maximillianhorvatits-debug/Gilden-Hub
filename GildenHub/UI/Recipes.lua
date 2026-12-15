-- Rezepte-Tab im Stil des Auktionshauses:
--   links  Kategorie-Leiste (Beruf, Gegenstandsart)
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
local NAV_SLOTS = 17
local NAV_HEIGHT = 21

local state = { query = "", filter = RF.Defaults(), navOffset = 0 }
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
function Panel.BuildRows()
  local info = GH.db.recipeInfo or {}
  local rows = GH.Catalog.Search(GH.store, info, nameOf, { query = state.query })
  for _, row in ipairs(rows) do
    local ri = info[row.id]
    row.item = ri and ri.item
    row.reagents = ri and ri.reagents
    row.qty = ri and ri.qty
    if row.item then
      local it = GH.Items.Get(row.item)
      row.quality, row.ilvl, row.reqLevel = it.quality, it.ilvl, it.reqLevel
      row.classID, row.icon, row.link = it.classID, it.icon, it.link
      row.canUse = GH.Items.CanUse(row.item)
    end
  end
  return rows
end

----------------------------------------------------------------------
-- Kategorie-Leiste links (Auktionshaus-Optik)
----------------------------------------------------------------------

local function navButton(parent)
  local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
  b:SetSize(NAV_WIDTH, NAV_HEIGHT - 2)
  b:SetBackdrop({
    bgFile = "Interface\\Buttons\\WHITE8x8",
    edgeFile = "Interface\\Buttons\\WHITE8x8",
    edgeSize = 1,
  })
  b:SetBackdropColor(0.16, 0.12, 0.08, 0.95)
  b:SetBackdropBorderColor(0.35, 0.28, 0.18, 1)
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetPoint("TOPLEFT", 1, -1)
  hl:SetPoint("BOTTOMRIGHT", -1, 1)
  hl:SetColorTexture(1, 0.82, 0, 0.15)
  b:SetNormalFontObject("GameFontNormalSmall")
  b:SetHighlightFontObject("GameFontHighlightSmall")
  b:SetText(" ")
  b:GetFontString():SetPoint("LEFT", 8, 0)
  b:GetFontString():SetPoint("RIGHT", -4, 0)
  b:GetFontString():SetJustifyH("LEFT")
  b:GetFontString():SetWordWrap(false)
  local header = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  header:SetPoint("LEFT", 2, 0)
  b.header = header
  return b
end

local function styleNav(b, entry)
  b.entry = entry
  if entry.header then
    b:SetBackdropColor(0, 0, 0, 0)
    b:SetBackdropBorderColor(0, 0, 0, 0)
    b:SetText(" ")
    b.header:SetText(entry.header)
    b.header:Show()
    b:EnableMouse(false)
    return
  end
  b.header:Hide()
  b:EnableMouse(true)
  b:SetText(entry.label)
  local selected
  if entry.kind == "prof" then
    selected = state.filter.profession == entry.value
  else
    selected = state.filter.classID == entry.value
  end
  if selected then
    b:SetBackdropColor(0.45, 0.33, 0.1, 0.95)
    b:SetBackdropBorderColor(1, 0.82, 0, 1)
    b:GetFontString():SetTextColor(1, 1, 1)
  else
    b:SetBackdropColor(0.16, 0.12, 0.08, 0.95)
    b:SetBackdropBorderColor(0.35, 0.28, 0.18, 1)
    b:GetFontString():SetTextColor(1, 0.82, 0)
  end
end

local function navEntries(allRows)
  local entries = { { header = L.NAV_PROFESSION } }
  entries[#entries + 1] = { kind = "prof", value = nil, label = L.FILTER_PROF_ALL }
  for _, p in ipairs(GH.Catalog.Professions(GH.store)) do
    entries[#entries + 1] = { kind = "prof", value = p, label = p }
  end
  entries[#entries + 1] = { header = L.NAV_ITEMTYPE }
  entries[#entries + 1] = { kind = "class", value = nil, label = L.FILTER_TYPE_ALL }
  for _, c in ipairs(RF.Classes(allRows, state.filter.profession)) do
    entries[#entries + 1] = { kind = "class", value = c, label = GH.Items.ClassName(c) }
  end
  return entries
end

local function renderNav(allRows)
  local entries = navEntries(allRows)
  local maxOffset = math.max(0, #entries - NAV_SLOTS)
  state.navOffset = math.max(0, math.min(state.navOffset, maxOffset))
  for i, b in ipairs(ui.nav) do
    local e = entries[state.navOffset + i]
    if e then
      styleNav(b, e)
      b:Show()
    else
      b:Hide()
    end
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

local function check(parent, label, onClick)
  local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  cb:SetSize(22, 22)
  local text = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  text:SetPoint("LEFT", cb, "RIGHT", 2, 1)
  text:SetText(label)
  cb.label = text
  cb:SetScript("OnClick", function(self) onClick(self:GetChecked() and true or false) end)
  return cb
end

local function createFilterMenu(parent, anchor)
  local m = CreateFrame("Frame", "GildenHubRecipeFilterMenu", parent, "BackdropTemplate")
  m:SetSize(220, 262)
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
    state.filter.profession, state.filter.classID = keep.profession, keep.classID
    state.filter.sortKey, state.filter.descending = keep.sortKey, keep.descending
    Panel.Refresh()
  end)

  function m:Sync()
    local f = state.filter
    self.minBox:SetText(f.minLevel and tostring(f.minLevel) or "")
    self.maxBox:SetText(f.maxLevel and tostring(f.maxLevel) or "")
    self.usable:SetChecked(f.usableOnly)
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
      GameTooltip:AddLine(string.format("  %dx %s%s", r[2], icon, it.name or ("#" .. r[1])), 1, 1, 1)
    end
  else
    GameTooltip:AddLine(L.TOOLTIP_NO_REAGENTS, 0.6, 0.6, 0.6)
  end
  GameTooltip:AddLine(d.prof .. ": " .. W.NameList(d.crafters, GH.db.chars), 1, 0.82, 0, true)
  GameTooltip:Show()
  showCompare()
end

----------------------------------------------------------------------
-- Aufbau
----------------------------------------------------------------------

function Panel.Create(parent)
  -- Kategorie-Leiste
  ui.nav = {}
  local navFrame = CreateFrame("Frame", nil, parent)
  navFrame:SetPoint("TOPLEFT", 2, -28)
  navFrame:SetSize(NAV_WIDTH, NAV_SLOTS * NAV_HEIGHT)
  navFrame:EnableMouseWheel(true)
  navFrame:SetScript("OnMouseWheel", function(_, delta)
    state.navOffset = state.navOffset - delta
    Panel.Refresh()
  end)
  for i = 1, NAV_SLOTS do
    local b = navButton(navFrame)
    b:SetPoint("TOPLEFT", 0, -(i - 1) * NAV_HEIGHT)
    b:SetScript("OnClick", function(self)
      local e = self.entry
      if not e or e.header then return end
      if e.kind == "prof" then
        state.filter.profession = e.value
        state.filter.classID = nil
      else
        state.filter.classID = e.value
      end
      ui.table.offset = 0
      Panel.Refresh()
    end)
    ui.nav[i] = b
  end

  -- Suchleiste
  local search = W.CreateSearch(parent, L.SEARCH_RECIPE_HINT, 300, function(text)
    state.query = text
    if ui.table then ui.table.offset = 0 end
    Panel.Refresh()
  end)
  search:SetPoint("TOPLEFT", NAV_WIDTH + 16, -2)

  local filterButton = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  filterButton:SetSize(110, 22)
  filterButton:SetPoint("LEFT", search, "RIGHT", 12, 0)
  filterButton:SetText(L.FILTER_BUTTON)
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

  -- Tabelle
  ui.table = W.CreateTable(parent, {
    { key = "name", label = L.COL_RECIPE, width = 224 },
    { key = "reqLevel", label = L.COL_REQLEVEL, width = 44 },
    { key = "ilvl", label = L.COL_ILVL, width = 44 },
    { key = "prof", label = L.COL_PROFESSION, width = 100 },
    { key = "crafters", label = L.COL_CRAFTERS, width = 162 },
  }, {
    x = NAV_WIDTH + 10, y = -32, numRows = 17,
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

local function fill(row, d)
  local c = row.cells
  local icon = d.icon and ("|T" .. d.icon .. ":16:16|t ") or ""
  c.name:SetText(icon .. d.name)
  c.name:SetTextColor(GH.Items.QualityColor(d.quality or 1))
  c.reqLevel:SetText(d.reqLevel and d.reqLevel > 0 and tostring(d.reqLevel) or "")
  c.ilvl:SetText(d.ilvl and d.ilvl > 0 and tostring(d.ilvl) or "")
  c.prof:SetText(d.prof)
  c.crafters:SetText(W.NameList(d.crafters, GH.db.chars, 2))
end

function Panel.Refresh()
  if not ui.table or not GH.store then
    return
  end
  local all = Panel.BuildRows()
  renderNav(all)
  local rows = RF.Apply(all, state.filter, playerLevel())
  ui.table:SetData(rows, fill, L.NO_RECIPES)
  ui.table:SetSortIndicator(state.filter.sortKey, state.filter.descending)
  ui.filterButton:SetText(RF.IsActive(state.filter) and L.FILTER_BUTTON_ACTIVE or L.FILTER_BUTTON)
  GH.UI.SetStatus(string.format(L.STATUS_RECIPES, #rows))
end
