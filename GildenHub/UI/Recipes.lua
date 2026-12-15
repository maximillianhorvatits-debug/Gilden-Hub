-- Rezepte-Tab: Suche "Wer kann X?" nach Rezeptname oder Charakter, Filter nach Beruf.
local _, GH = ...
local L = GH.L
local W = GH.UI.Widgets

local Panel = {}
GH.UI.panels.recipes = Panel

local state = { query = "", profession = nil }
Panel.state = state
local ui = {}

local function nameOf(id)
  if C_Spell and type(C_Spell.GetSpellName) == "function" then
    return C_Spell.GetSpellName(id)
  end
  return nil
end
Panel.NameOf = nameOf

local function cycle(list, current)
  if current == nil then return list[1] end
  for i, v in ipairs(list) do
    if v == current then return list[i + 1] end
  end
  return nil
end

function Panel.Create(parent)
  local search = W.CreateSearch(parent, L.SEARCH_RECIPE_HINT, 220, function(text)
    state.query = text
    if ui.table then ui.table.offset = 0 end
    Panel.Refresh()
  end)
  search:SetPoint("TOPLEFT", 8, -2)

  local profButton = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  profButton:SetSize(160, 22)
  profButton:SetPoint("LEFT", search, "RIGHT", 12, 0)
  profButton:SetScript("OnClick", function()
    state.profession = cycle(GH.Catalog.Professions(GH.store), state.profession)
    ui.table.offset = 0
    Panel.Refresh()
  end)
  ui.profButton = profButton

  ui.table = W.CreateTable(parent, {
    { key = "name", label = L.COL_RECIPE, width = 270 },
    { key = "prof", label = L.COL_PROFESSION, width = 130 },
    { key = "crafters", label = L.COL_CRAFTERS, width = 330 },
  }, {
    x = 4, y = -30, numRows = 17,
    onEnter = function(row, d)
      GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
      GameTooltip:AddLine(d.name)
      GameTooltip:AddLine(d.prof, 0.8, 0.8, 0.8)
      GameTooltip:AddLine(W.NameList(d.crafters, GH.db.chars), 1, 1, 1, true)
      GameTooltip:Show()
    end,
  })
end

local function fill(row, d)
  local c = row.cells
  c.name:SetText(d.name)
  c.prof:SetText(d.prof)
  c.crafters:SetText(W.NameList(d.crafters, GH.db.chars, 4))
end

function Panel.Refresh()
  if not ui.table or not GH.store then
    return
  end
  ui.profButton:SetText(state.profession or L.FILTER_PROF_ALL)
  local rows = GH.Catalog.Search(GH.store, GH.db.recipeInfo, nameOf, {
    query = state.query, profession = state.profession,
  })
  ui.table:SetData(rows, fill, L.NO_RECIPES)
  GH.UI.SetStatus(string.format(L.STATUS_RECIPES, #rows))
end
