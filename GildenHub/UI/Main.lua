-- Hauptfenster mit Reitern: Mitglieder · Berufe · Rezepte · Aufträge.
-- Optik wie Blizzard-Fenster (Auktionshaus): PortraitFrameTemplate mit Porträt, Titelleiste und
-- Reitern unten (PanelTabButtonTemplate). Fehlen die Vorlagen, bleibt der einfache Rahmen.
local _, GH = ...
local L = GH.L

local UI = {}
GH.UI = UI

local FRAME_NAME = "GildenHubMainFrame"
local DEFAULT_WIDTH, DEFAULT_HEIGHT = 780, 520
local ICON = "Interface\\Icons\\INV_Misc_Book_09"

-- Rahmen wie bei Tooltips, siehe warcraft.wiki.gg/wiki/BackdropTemplate
local BACKDROP = {
  bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
  edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
  tile = true,
  tileSize = 16,
  edgeSize = 16,
  insets = { left = 4, right = 4, top = 4, bottom = 4 },
}
UI.BACKDROP = BACKDROP

local TABS = {
  { key = "members", label = "TAB_MEMBERS" },
  { key = "professions", label = "TAB_PROFESSIONS" },
  { key = "recipes", label = "TAB_RECIPES" },
  { key = "orders", label = "TAB_ORDERS" },
  { key = "events", label = "TAB_EVENTS" },
  { key = "bank", label = "TAB_BANK" },
}

-- Module tragen hier ihren Inhalt ein: UI.panels[key] = { Create = fn(parent), Refresh = fn() }
UI.panels = UI.panels or {}

local function savePosition(frame)
  if not GH.db then
    return
  end
  local point, _, relativePoint, x, y = frame:GetPoint(1)
  local w = GH.db.config.window
  w.point, w.relativePoint, w.x, w.y = point, relativePoint, x, y
end

local function applyPosition(frame)
  frame:ClearAllPoints()
  local w = GH.db and GH.db.config.window
  if w and w.point then
    frame:SetPoint(w.point, UIParent, w.relativePoint or w.point, w.x or 0, w.y or 0)
  else
    frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
  end
end

local function createPlaceholder(parent)
  local text = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  text:SetPoint("CENTER")
  text:SetWidth(DEFAULT_WIDTH - 80)
  text:SetText(L.WINDOW_PLACEHOLDER)
end

function UI.SelectTab(key)
  local f = UI.GetFrame()
  UI.activeTab = key
  if GH.db then
    GH.db.config.window.tab = key
  end
  for _, tab in ipairs(TABS) do
    local selected = tab.key == key
    local content = f.contents[tab.key]
    local button = f.tabButtons[tab.key]
    if selected then
      if not content.created then
        local panel = UI.panels[tab.key]
        if panel and panel.Create then
          panel.Create(content)
        else
          createPlaceholder(content)
        end
        content.created = true
      end
      content:Show()
    else
      content:Hide()
    end
    if f.blizzTabs then
      if selected and type(PanelTemplates_SelectTab) == "function" then
        PanelTemplates_SelectTab(button)
      elseif type(PanelTemplates_DeselectTab) == "function" then
        PanelTemplates_DeselectTab(button)
      end
    elseif selected then
      button:LockHighlight()
    else
      button:UnlockHighlight()
    end
  end
  UI.Refresh()
end

-- Titel und Porträt in den Blizzard-Rahmen setzen (Felder je nach Client-Version verschieden)
local function decorateBlizzardFrame(f)
  if f.SetTitle then
    f:SetTitle(L.ADDON_TITLE)
  else
    local t = (f.TitleContainer and f.TitleContainer.TitleText) or f.TitleText
    if t then t:SetText(L.ADDON_TITLE) end
  end
  if f.SetPortraitToAsset then
    f:SetPortraitToAsset(ICON)
  else
    local p = (f.PortraitContainer and f.PortraitContainer.portrait) or f.portrait
    if p and p.SetTexture then p:SetTexture(ICON) end
  end
end

local function createTabs(f)
  f.tabButtons = {}
  local style = GH.UI.Style
  local prev
  for i, tab in ipairs(TABS) do
    local b, used = style.TryFrame("Button", FRAME_NAME .. "Tab" .. i, f, { "PanelTabButtonTemplate" },
      "UIPanelButtonTemplate")
    b:SetID(i)
    b:SetText(L[tab.label])
    if used then
      f.blizzTabs = true
      if type(PanelTemplates_TabResize) == "function" then
        PanelTemplates_TabResize(b, 0)
      end
      if prev then
        b:SetPoint("LEFT", prev, "RIGHT", 3, 0)
      else
        b:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 12, 2)
      end
    else
      b:SetSize(120, 22)
      if prev then
        b:SetPoint("LEFT", prev, "RIGHT", 6, 0)
      else
        b:SetPoint("TOPLEFT", 70, -32)
      end
    end
    b:SetScript("OnClick", function() UI.SelectTab(tab.key) end)
    f.tabButtons[tab.key] = b
    prev = b
  end
  if f.blizzTabs then
    f.numTabs = #TABS
  end
end

local function create()
  local style = GH.UI.Style
  local f, used = style.TryFrame("Frame", FRAME_NAME, UIParent, { "PortraitFrameTemplate" }, "BackdropTemplate")
  f.blizzFrame = used ~= nil
  f:SetSize(DEFAULT_WIDTH, DEFAULT_HEIGHT)
  f:SetFrameStrata("HIGH")
  f:SetToplevel(true)
  f:SetClampedToScreen(true)
  if f.blizzFrame then
    decorateBlizzardFrame(f)
  else
    f:SetBackdrop(BACKDROP)
    f:SetBackdropColor(0.05, 0.05, 0.08, 0.95)
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -10)
    title:SetText(L.ADDON_TITLE)
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -4, -4)
  end
  f:Hide()

  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    savePosition(self)
  end)
  f:SetScript("OnShow", function()
    if GH.Roster then
      GH.Roster.Request()
    end
    UI.Refresh()
  end)

  createTabs(f)

  -- Inhaltsbereiche: unter Titel und Porträt, wie im Auktionshaus
  f.contents = {}
  for _, tab in ipairs(TABS) do
    local content = CreateFrame("Frame", nil, f)
    content:SetPoint("TOPLEFT", 10, -62)
    content:SetPoint("BOTTOMRIGHT", -10, 26)
    content:Hide()
    f.contents[tab.key] = content
  end

  local status = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  status:SetPoint("BOTTOMLEFT", 16, 9)
  status:SetText(L.STATUS_PLACEHOLDER)
  f.status = status

  -- Mit Escape schließen
  if type(UISpecialFrames) == "table" then
    table.insert(UISpecialFrames, FRAME_NAME)
  end

  applyPosition(f)
  return f
end

function UI.GetFrame()
  if not UI.frame then
    UI.frame = create()
    local saved = GH.db and GH.db.config.window.tab
    local valid = false
    for _, tab in ipairs(TABS) do
      if tab.key == saved then
        valid = true
      end
    end
    UI.SelectTab(valid and saved or "members")
  end
  return UI.frame
end

function UI.SetStatus(text)
  if UI.frame then
    UI.frame.status:SetText(text)
  end
end

-- Aktualisiert den sichtbaren Tab. Wird z. B. nach einem Roster-Scan aufgerufen.
function UI.Refresh()
  local f = UI.frame
  if not f or not f:IsShown() then
    return
  end
  local panel = UI.panels[UI.activeTab]
  if panel and panel.Refresh and f.contents[UI.activeTab].created then
    panel.Refresh()
  end
end

function UI.Toggle()
  local f = UI.GetFrame()
  if f:IsShown() then
    f:Hide()
  else
    f:Show()
  end
end

function UI.ResetPosition()
  if GH.db then
    local tab = GH.db.config.window.tab
    GH.db.config.window = { tab = tab }
  end
  if UI.frame then
    applyPosition(UI.frame)
  end
  GH.Print(L.WINDOW_RESET)
end
