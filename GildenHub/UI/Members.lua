-- Mitglieder-Tab: Tabelle aller Gildenmitglieder (auch offline) mit Sortierung und Filtern.
local _, GH = ...
local L = GH.L

local Members = {}
GH.UI.panels.members = Members

local ROW_HEIGHT = 18
local NUM_ROWS = 20

local COLUMNS = {
  { key = "name", label = "COL_NAME", width = 210 },
  { key = "class", label = "COL_CLASS", width = 110 },
  { key = "level", label = "COL_LEVEL", width = 50 },
  { key = "rank", label = "COL_RANK", width = 140 },
  { key = "lastSeen", label = "COL_LASTSEEN", width = 130 },
  { key = "addon", label = "COL_ADDON", width = 60, noSort = true },
}

local state = {
  search = "",
  onlineOnly = false,
  addonOnly = false,
  class = nil,
  rankIndex = nil,
  sortKey = "name",
  descending = false,
}
Members.state = state

local ui = {}

local function now()
  return type(GetServerTime) == "function" and GetServerTime() or time()
end

local function classColor(class)
  if class and C_ClassColor and type(C_ClassColor.GetClassColor) == "function" then
    local c = C_ClassColor.GetClassColor(class)
    if c then
      return c.r, c.g, c.b
    end
  end
  return 1, 1, 1
end

local function className(class)
  if not class then
    return "?"
  end
  if type(LOCALIZED_CLASS_NAMES_MALE) == "table" and LOCALIZED_CLASS_NAMES_MALE[class] then
    return LOCALIZED_CLASS_NAMES_MALE[class]
  end
  return class
end

local function seenText(row, t)
  local kind, n = GH.MemberList.Age(row, t)
  if kind == "online" then
    return "|cff40ff40" .. L.SEEN_ONLINE .. "|r"
  elseif kind == "hours" then
    return n < 1 and L.SEEN_JUST_NOW or string.format(L.SEEN_HOURS, n)
  elseif kind == "days" then
    return string.format(L.SEEN_DAYS, n)
  elseif kind == "months" then
    return string.format(L.SEEN_MONTHS, n)
  end
  return L.SEEN_NEVER
end

-- Wert in einer Liste weiterschalten: nil -> erster -> ... -> letzter -> nil
local function cycle(list, current)
  if current == nil then
    return list[1]
  end
  for i, v in ipairs(list) do
    if v == current then
      return list[i + 1]
    end
  end
  return nil
end

local function makeCheck(parent, label, onClick)
  local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  cb:SetSize(24, 24)
  local text = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  text:SetPoint("LEFT", cb, "RIGHT", 0, 1)
  text:SetText(label)
  cb.label = text
  cb:SetScript("OnClick", function(self)
    onClick(self:GetChecked() and true or false)
  end)
  return cb
end

local function updateFilterButtons()
  ui.classButton:SetText(state.class and className(state.class) or L.FILTER_CLASS_ALL)
  ui.rankButton:SetText(state.rankIndex and GH.Roster.RankName(state.rankIndex) or L.FILTER_RANK_ALL)
end

local function showTooltip(row, d)
  GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
  GameTooltip:AddLine(d.name)
  if d.note and d.note ~= "" then
    GameTooltip:AddLine(d.note, 1, 1, 1, true)
  end
  local c = GH.db.chars[d.name]
  -- Twinks derselben Person
  local linked = GH.store:LinkedChars(d.name)
  if #linked > 1 then
    local main = GH.store:MainOf(d.name)
    local others = {}
    for _, n in ipairs(linked) do
      if n ~= d.name then others[#others + 1] = n end
    end
    if main ~= d.name then
      GameTooltip:AddLine(string.format(L.ALT_OF, main), 0.6, 0.8, 1)
    end
    GameTooltip:AddLine(L.ALTS .. ": " .. table.concat(others, ", "), 0.6, 0.8, 1, true)
  end
  local profs = {}
  for name, p in pairs(c and c.professions or {}) do
    profs[#profs + 1] = { name = name, p = p }
  end
  table.sort(profs, function(a, b) return a.name < b.name end)
  if #profs == 0 then
    GameTooltip:AddLine(d.hasAddon and L.NO_PROFESSIONS or L.NO_ADDON_DATA, 0.7, 0.7, 0.7, true)
  end
  for _, e in ipairs(profs) do
    GameTooltip:AddDoubleLine(e.name, string.format("%d / %d", e.p.skill or 0, e.p.max or 0), 1, 0.82, 0, 1, 1, 1)
  end
  GameTooltip:Show()
end

local function onSort(key)
  if state.sortKey == key then
    state.descending = not state.descending
  else
    state.sortKey = key
    state.descending = false
  end
  Members.Refresh()
end

function Members.Create(parent)
  local W = GH.UI.Widgets
  -- Filterleiste: Suchfeld wie im Auktionshaus, Häkchen, Klasse/Rang zum Durchschalten
  local search = W.CreateSearch(parent, L.SEARCH_HINT, 170, function(text)
    state.search = text
    if ui.table then ui.table.offset = 0 end
    Members.Refresh()
  end)
  search:SetPoint("TOPLEFT", 10, -2)
  ui.search = search

  local online = makeCheck(parent, L.FILTER_ONLINE, function(v)
    state.onlineOnly = v
    ui.table.offset = 0
    Members.Refresh()
  end)
  online:SetPoint("LEFT", search, "RIGHT", 10, 0)

  local addon = makeCheck(parent, L.FILTER_ADDON, function(v)
    state.addonOnly = v
    ui.table.offset = 0
    Members.Refresh()
  end)
  addon:SetPoint("LEFT", online.label, "RIGHT", 10, -1)

  local classButton = W.CreateFilterButton(parent, L.FILTER_CLASS_ALL)
  classButton:SetSize(130, 22)
  classButton:SetPoint("LEFT", addon.label, "RIGHT", 14, 0)
  classButton:SetScript("OnClick", function()
    state.class = cycle(GH.MemberList.Distinct(GH.db.chars, "class"), state.class)
    ui.table.offset = 0
    Members.Refresh()
  end)
  ui.classButton = classButton

  local rankButton = W.CreateFilterButton(parent, L.FILTER_RANK_ALL)
  rankButton:SetSize(150, 22)
  rankButton:SetPoint("LEFT", classButton, "RIGHT", 6, 0)
  rankButton:SetScript("OnClick", function()
    state.rankIndex = cycle(GH.MemberList.Distinct(GH.db.chars, "rankIndex"), state.rankIndex)
    ui.table.offset = 0
    Members.Refresh()
  end)
  ui.rankButton = rankButton

  local columns = {}
  for _, col in ipairs(COLUMNS) do
    columns[#columns + 1] = { key = col.key, label = L[col.label], width = col.width, noSort = col.noSort }
  end
  ui.table = W.CreateTable(parent, columns, {
    x = 8, y = -30, numRows = NUM_ROWS, rowHeight = ROW_HEIGHT,
    onSort = onSort, onEnter = showTooltip,
  })
end

local function fill(row, data)
  local c = row.cells
  local main = GH.store:MainOf(data.name)
  c.name:SetText(main and main ~= data.name and (data.name .. " |cff888888(" .. main .. ")|r") or data.name)
  c.name:SetTextColor(classColor(data.class))
  c.class:SetText(className(data.class))
  c.level:SetText(data.level and tostring(data.level) or "")
  c.rank:SetText(GH.Roster.RankName(data.rankIndex))
  c.lastSeen:SetText(seenText(data, ui.now))
  c.addon:SetText(data.hasAddon and L.YES or "-")
end

function Members.Refresh()
  if not ui.table or not GH.db then
    return
  end
  local t = now()
  ui.now = t
  local rows = GH.MemberList.Build(GH.db.chars, {
    search = state.search,
    class = state.class,
    rankIndex = state.rankIndex,
    onlineOnly = state.onlineOnly,
    addonOnly = state.addonOnly,
    sortKey = state.sortKey,
    descending = state.descending,
    now = t,
  })

  local total, online, addon = GH.MemberList.Counts(GH.db.chars)
  local emptyText
  if total == 0 then
    emptyText = type(IsInGuild) == "function" and IsInGuild() and L.ROSTER_LOADING or L.NOT_IN_GUILD
  else
    emptyText = L.NO_MATCHES
  end
  ui.table:SetData(rows, fill, emptyText)
  ui.table:SetSortIndicator(state.sortKey, state.descending)

  updateFilterButtons()
  GH.UI.SetStatus(string.format(L.STATUS_MEMBERS, total, online, addon, total))
end
