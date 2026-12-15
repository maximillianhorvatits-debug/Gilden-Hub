-- Berufe-Tab: links die Berufe der Gilde, rechts die Charaktere mit diesem Beruf nach Skill.
local _, GH = ...
local L = GH.L
local W = GH.UI.Widgets

local Panel = {}
GH.UI.panels.professions = Panel

local MAX_BUTTONS = 16
local state = { selected = nil }
Panel.state = state
local ui = {}

function Panel.Create(parent)
  ui.buttons = {}
  for i = 1, MAX_BUTTONS do
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(160, 20)
    b:SetPoint("TOPLEFT", 6, -2 - (i - 1) * 22)
    b:SetScript("OnClick", function(self)
      state.selected = self.prof
      Panel.Refresh()
    end)
    b:Hide()
    ui.buttons[i] = b
  end

  ui.table = W.CreateTable(parent, {
    { key = "name", label = L.COL_NAME, width = 220 },
    { key = "skill", label = L.COL_SKILL, width = 90 },
    { key = "recipes", label = L.COL_RECIPES, width = 80 },
    { key = "status", label = L.COL_STATUS, width = 90 },
    { key = "addon", label = L.COL_ADDON, width = 60 },
  }, { x = 180, y = -4, numRows = 17 })
end

local function fill(row, d)
  local c = row.cells
  c.name:SetText(d.name)
  c.name:SetTextColor(W.ClassColor(d.class))
  c.skill:SetText(string.format("%d / %d", d.skill, d.max))
  c.recipes:SetText(d.hasAddon and tostring(d.recipes) or "-")
  c.status:SetText(d.online and ("|cff40ff40" .. L.SEEN_ONLINE .. "|r") or L.OFFLINE)
  c.addon:SetText(d.hasAddon and L.YES or "-")
end

function Panel.Refresh()
  if not ui.table or not GH.store then
    return
  end
  local profs = GH.Catalog.Professions(GH.store)
  local found = false
  for _, p in ipairs(profs) do
    if p == state.selected then found = true end
  end
  if not found then
    state.selected = profs[1]
  end
  for i, b in ipairs(ui.buttons) do
    local p = profs[i]
    b.prof = p
    if p then
      b:SetText(p)
      if p == state.selected then b:LockHighlight() else b:UnlockHighlight() end
      b:Show()
    else
      b:Hide()
    end
  end
  local rows = state.selected and GH.Catalog.ByProfession(GH.store, state.selected) or {}
  ui.table:SetData(rows, fill, L.NO_PROFESSIONS)
  GH.UI.SetStatus(string.format(L.STATUS_PROFESSIONS, #profs))
end
