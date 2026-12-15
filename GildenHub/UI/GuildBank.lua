-- Gildenbank-Reiter: durchsuchbare Übersicht des letzten bekannten Bankinhalts (aller Fächer),
-- links die Fächer als Filter wie die Auktionshaus-Navigation, oben Stand und Gold.
local _, GH = ...
local L = GH.L
local W = GH.UI.Widgets

local Panel = {}
GH.UI.panels.bank = Panel

local NAV_WIDTH = 150
local NAV_HEIGHT = 22

local state = { query = "", tab = nil }
Panel.state = state
local ui = {}

local function B() return GH.GuildBank end

local function bank()
  return GH.db.guildBank or { tabs = {} }
end

-- Zeilen (gefiltert nach Suche und Fach)
function Panel.BuildRows()
  local rows = B().Rows(bank(), function(id) return GH.Items.Get(id).name end, state.query)
  if state.tab then
    local out = {}
    for _, r in ipairs(rows) do
      if r.tabs[state.tab] then
        r.count = r.tabs[state.tab]
        out[#out + 1] = r
      end
    end
    rows = out
  end
  for _, r in ipairs(rows) do
    local it = GH.Items.Get(r.itemID)
    r.icon, r.quality = it.icon, it.quality
  end
  return rows
end

local function tabList(r)
  local names = {}
  for index in pairs(r.tabs) do names[#names + 1] = index end
  table.sort(names)
  for i, index in ipairs(names) do
    names[i] = GH.BankService.TabName(index) .. " (" .. r.tabs[index] .. ")"
  end
  return table.concat(names, ", ")
end

local function fill(row, d)
  local c = row.cells
  local icon = d.icon and ("|T" .. d.icon .. ":16:16|t ") or ""
  c.name:SetText(icon .. d.name)
  c.name:SetTextColor(GH.Items.QualityColor(d.quality or 1))
  c.count:SetText(tostring(d.count))
  c.tabs:SetText(tabList(d))
end

local function showTooltip(row, d)
  GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
  if GameTooltip.SetItemByID then
    GameTooltip:SetItemByID(d.itemID)
  else
    GameTooltip:SetHyperlink("item:" .. d.itemID)
  end
  GameTooltip:Show()
end

function Panel.Create(parent)
  local search = W.CreateSearch(parent, L.BANK_SEARCH_HINT, 230, function(text)
    state.query = text
    if ui.table then ui.table.offset = 0 end
    Panel.Refresh()
  end)
  search:SetPoint("TOPLEFT", NAV_WIDTH + 30, -2)
  ui.info = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.info:SetPoint("LEFT", search, "RIGHT", 16, 0)
  ui.info:SetWidth(330)
  ui.info:SetJustifyH("LEFT")

  -- Fächer
  ui.nav = {}
  for i = 0, B().MAX_TABS do
    local b = W.NavButton(parent, NAV_WIDTH, NAV_HEIGHT - 1)
    b:SetPoint("TOPLEFT", 2, -30 - i * NAV_HEIGHT)
    GH.UI.Style.SetAtlas(b.normal, GH.UI.Style.NAV_ATLAS[i == 0 and 0 or 1])
    b.index = i > 0 and i or nil
    b:SetScript("OnClick", function(self)
      state.tab = self.index
      if ui.table then ui.table.offset = 0 end
      Panel.Refresh()
    end)
    ui.nav[i] = b
  end

  ui.table = W.CreateTable(parent, {
    { key = "name", label = L.SHOP_COL_ITEM, width = 260 },
    { key = "count", label = L.BANK_COL_COUNT, width = 70 },
    { key = "tabs", label = L.BANK_COL_TABS, width = 232 },
  }, { x = NAV_WIDTH + 26, y = -30, numRows = 19, onEnter = showTooltip })
end

function Panel.Refresh()
  if not ui.table or not GH.store then
    return
  end
  local b = bank()
  for i = 0, B().MAX_TABS do
    local nav = ui.nav[i]
    if i == 0 then
      nav:SetText(L.BANK_ALL)
      nav:Show()
    else
      local t = b.tabs[i]
      nav:SetText(t and (GH.BankService.TabName(i) .. " |cff888888(" .. #t.items .. ")|r") or "")
      nav:SetShown(t ~= nil)
    end
    nav.select:SetShown(nav.index == state.tab)
  end
  local rows = Panel.BuildRows()
  local _, newest, by = B().Age(b)
  if newest then
    local when = type(date) == "function" and date("%d.%m. %H:%M", newest) or tostring(newest)
    local money = b.money and ("  ·  " .. GH.PricesScan.Money(b.money.m)) or ""
    ui.info:SetText(string.format(L.BANK_STAND, when, tostring(by)) .. money)
  else
    ui.info:SetText("")
  end
  ui.table:SetData(rows, fill, newest and L.BANK_NO_MATCH or L.BANK_EMPTY)
  GH.UI.SetStatus(string.format(L.STATUS_BANK, #rows))
end

return Panel
