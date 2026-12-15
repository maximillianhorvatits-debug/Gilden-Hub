-- Mitglieder-Tab: Tabelle aller Gildenmitglieder (auch offline) mit Sortierung und Filtern.
local _, GH = ...
local L = GH.L

local Members = {}
GH.UI.panels.members = Members

local ROW_HEIGHT = 18
local NUM_ROWS = 17

local COLUMNS = {
  { key = "name", label = "COL_NAME", width = 230 },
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
  offset = 0,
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

local function updateHeaders()
  for _, col in ipairs(COLUMNS) do
    local h = ui.headers[col.key]
    local text = L[col.label]
    if state.sortKey == col.key then
      text = text .. (state.descending and " v" or " ^")
    end
    h:SetText(text)
  end
end

function Members.Create(parent)
  -- Filterleiste
  local search = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  search:SetSize(170, 20)
  search:SetPoint("TOPLEFT", 8, -2)
  search:SetAutoFocus(false)
  search:SetScript("OnTextChanged", function(self)
    state.search = self:GetText() or ""
    state.offset = 0
    Members.Refresh()
  end)
  search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  local searchLabel = parent:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  searchLabel:SetPoint("LEFT", search, "LEFT", 2, 0)
  searchLabel:SetText(L.SEARCH_HINT)
  search:SetScript("OnEditFocusGained", function() searchLabel:Hide() end)
  search:SetScript("OnEditFocusLost", function(self)
    if (self:GetText() or "") == "" then searchLabel:Show() end
  end)
  ui.search = search

  local online = makeCheck(parent, L.FILTER_ONLINE, function(v)
    state.onlineOnly = v
    state.offset = 0
    Members.Refresh()
  end)
  online:SetPoint("LEFT", search, "RIGHT", 10, 0)

  local addon = makeCheck(parent, L.FILTER_ADDON, function(v)
    state.addonOnly = v
    state.offset = 0
    Members.Refresh()
  end)
  addon:SetPoint("LEFT", online.label, "RIGHT", 10, -1)

  local classButton = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  classButton:SetSize(120, 22)
  classButton:SetPoint("LEFT", addon.label, "RIGHT", 14, 0)
  classButton:SetScript("OnClick", function()
    state.class = cycle(GH.MemberList.Distinct(GH.db.chars, "class"), state.class)
    state.offset = 0
    Members.Refresh()
  end)
  ui.classButton = classButton

  local rankButton = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  rankButton:SetSize(140, 22)
  rankButton:SetPoint("LEFT", classButton, "RIGHT", 6, 0)
  rankButton:SetScript("OnClick", function()
    state.rankIndex = cycle(GH.MemberList.Distinct(GH.db.chars, "rankIndex"), state.rankIndex)
    state.offset = 0
    Members.Refresh()
  end)
  ui.rankButton = rankButton

  -- Spaltenköpfe (Klick = sortieren, nochmal = umdrehen)
  ui.headers = {}
  local x = 8
  for _, col in ipairs(COLUMNS) do
    local h = CreateFrame("Button", nil, parent)
    h:SetSize(col.width, 18)
    h:SetPoint("TOPLEFT", x, -32)
    h:SetNormalFontObject("GameFontNormalSmall")
    h:SetHighlightFontObject("GameFontHighlightSmall")
    h:SetText(L[col.label])
    h:GetFontString():SetPoint("LEFT", 2, 0)
    if not col.noSort then
      h:SetScript("OnClick", function()
        if state.sortKey == col.key then
          state.descending = not state.descending
        else
          state.sortKey = col.key
          state.descending = false
        end
        Members.Refresh()
      end)
    end
    ui.headers[col.key] = h
    x = x + col.width
  end

  -- Zeilen
  local list = CreateFrame("Frame", nil, parent)
  list:SetPoint("TOPLEFT", 4, -52)
  list:SetPoint("BOTTOMRIGHT", -4, 18)
  list:EnableMouseWheel(true)
  list:SetScript("OnMouseWheel", function(_, delta)
    state.offset = state.offset - delta * 3
    Members.Refresh()
  end)
  ui.list = list

  ui.rows = {}
  for i = 1, NUM_ROWS do
    local row = CreateFrame("Button", nil, list)
    row:SetSize(x - 8, ROW_HEIGHT)
    row:SetPoint("TOPLEFT", 4, -(i - 1) * ROW_HEIGHT)
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.08)
    row.cells = {}
    local cx = 0
    for _, col in ipairs(COLUMNS) do
      local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      fs:SetPoint("LEFT", cx + 2, 0)
      fs:SetWidth(col.width - 6)
      fs:SetJustifyH("LEFT")
      fs:SetWordWrap(false)
      row.cells[col.key] = fs
      cx = cx + col.width
    end
    row:SetScript("OnEnter", function(self)
      local d = self.data
      if not d then
        return
      end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:AddLine(d.name)
      if d.note and d.note ~= "" then
        GameTooltip:AddLine(d.note, 1, 1, 1, true)
      end
      local c = GH.db.chars[d.name]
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
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    ui.rows[i] = row
  end

  local empty = list:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  empty:SetPoint("CENTER")
  ui.empty = empty

  local range = parent:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  range:SetPoint("BOTTOMRIGHT", -8, 2)
  ui.range = range
end

function Members.Refresh()
  if not ui.rows or not GH.db then
    return
  end
  local t = now()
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

  local maxOffset = math.max(0, #rows - NUM_ROWS)
  state.offset = math.max(0, math.min(state.offset, maxOffset))

  for i, row in ipairs(ui.rows) do
    local data = rows[state.offset + i]
    row.data = data
    if data then
      local c = row.cells
      c.name:SetText(data.name)
      c.name:SetTextColor(classColor(data.class))
      c.class:SetText(className(data.class))
      c.level:SetText(data.level and tostring(data.level) or "")
      c.rank:SetText(GH.Roster.RankName(data.rankIndex))
      c.lastSeen:SetText(seenText(data, t))
      c.addon:SetText(data.hasAddon and L.YES or "-")
      row:Show()
    else
      row:Hide()
    end
  end

  local total, online, addon = GH.MemberList.Counts(GH.db.chars)
  if total == 0 then
    ui.empty:SetText(type(IsInGuild) == "function" and IsInGuild() and L.ROSTER_LOADING or L.NOT_IN_GUILD)
    ui.empty:Show()
  elseif #rows == 0 then
    ui.empty:SetText(L.NO_MATCHES)
    ui.empty:Show()
  else
    ui.empty:Hide()
  end

  if #rows > 0 then
    ui.range:SetText(string.format("%d-%d / %d", state.offset + 1, math.min(#rows, state.offset + NUM_ROWS), #rows))
  else
    ui.range:SetText("")
  end

  updateFilterButtons()
  updateHeaders()
  GH.UI.SetStatus(string.format(L.STATUS_MEMBERS, total, online, addon, total))
end
