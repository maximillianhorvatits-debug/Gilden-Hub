-- Hauptfenster. In M0 nur ein leerer Rahmen mit Titel, Platzhalter und Statuszeile.
local _, GH = ...
local L = GH.L

local UI = {}
GH.UI = UI

local FRAME_NAME = "GildenHubMainFrame"
local DEFAULT_WIDTH, DEFAULT_HEIGHT = 760, 500

-- Rahmen wie bei Tooltips, siehe warcraft.wiki.gg/wiki/BackdropTemplate
local BACKDROP = {
  bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
  edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
  tile = true,
  tileSize = 16,
  edgeSize = 16,
  insets = { left = 4, right = 4, top = 4, bottom = 4 },
}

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

local function create()
  local f = CreateFrame("Frame", FRAME_NAME, UIParent, "BackdropTemplate")
  f:SetSize(DEFAULT_WIDTH, DEFAULT_HEIGHT)
  f:SetFrameStrata("HIGH")
  f:SetClampedToScreen(true)
  f:SetBackdrop(BACKDROP)
  f:SetBackdropColor(0.05, 0.05, 0.08, 0.95)
  f:Hide()

  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    savePosition(self)
  end)

  local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 16, -14)
  title:SetText(L.ADDON_TITLE)
  f.title = title

  local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -4, -4)

  local placeholder = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  placeholder:SetPoint("CENTER")
  placeholder:SetWidth(DEFAULT_WIDTH - 80)
  placeholder:SetText(L.WINDOW_PLACEHOLDER)
  f.placeholder = placeholder

  local status = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  status:SetPoint("BOTTOMLEFT", 16, 12)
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
  end
  return UI.frame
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
    GH.db.config.window = {}
  end
  if UI.frame then
    applyPosition(UI.frame)
  end
  GH.Print(L.WINDOW_RESET)
end
