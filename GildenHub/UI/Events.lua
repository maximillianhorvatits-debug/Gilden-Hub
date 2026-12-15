-- Termine-Reiter (Terminplaner):
--   links  „Neuer Termin“ und die anstehenden Termine (Auktionshaus-Navigation)
--   rechts der gewählte Termin: Zeit, Art, Notiz, eigene Anmeldung mit Rolle,
--          Zusagen nach Rolle (Tank/Heiler/Schaden), Vielleicht, Abgesagt
--   Dialog „Neuer Termin“ / „Termin bearbeiten“
local _, GH = ...
local L = GH.L
local W = GH.UI.Widgets

local Panel = {}
GH.UI.panels.events = Panel

local LIST_WIDTH = 230
local ROW_HEIGHT = 22
local LIST_ROWS = 16
local DETAIL_X = LIST_WIDTH + 24

-- Bereitschaftssymbole wie beim Bereitschaftscheck
local READY_ICON = {
  yes = "Interface\\RaidFrame\\ReadyCheck-Ready",
  maybe = "Interface\\RaidFrame\\ReadyCheck-Waiting",
  no = "Interface\\RaidFrame\\ReadyCheck-NotReady",
}

local state = { selected = nil, offset = 0 }
Panel.state = state
local ui = {}

local function S() return GH.EventService end
local function E() return GH.Events end

local function now()
  return type(GetServerTime) == "function" and GetServerTime() or time()
end

local function kindText(kind)
  return L["EVENT_KIND_" .. tostring(kind)] or tostring(kind)
end

local function roleText(role)
  return L["ROLE_" .. tostring(role)] or tostring(role)
end

----------------------------------------------------------------------
-- Dialog
----------------------------------------------------------------------

local dialog

local function input(parent, label, width, y, maxLetters)
  local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  fs:SetPoint("TOPLEFT", 22, y)
  fs:SetText(label)
  local box = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  box:SetSize(width, 20)
  box:SetPoint("TOPLEFT", 120, y + 3)
  box:SetAutoFocus(false)
  box:SetMaxLetters(maxLetters)
  box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  return box
end

local function createDialog()
  local d = GH.UI.Style.TryFrame("Frame", "GildenHubEventDialog", UIParent, { "BasicFrameTemplateWithInset" },
    "BackdropTemplate")
  d:SetSize(360, 280)
  d:SetPoint("CENTER")
  d:SetFrameStrata("DIALOG")
  d:EnableMouse(true)
  d:SetMovable(true)
  d:RegisterForDrag("LeftButton")
  d:SetScript("OnDragStart", d.StartMoving)
  d:SetScript("OnDragStop", d.StopMovingOrSizing)
  if GH.UI.Style.report.BasicFrameTemplateWithInset ~= "ok" then
    d:SetBackdrop(GH.UI.BACKDROP)
    d:SetBackdropColor(0, 0, 0, 0.95)
    local close = CreateFrame("Button", nil, d, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 2, 2)
  end
  d:Hide()
  if type(UISpecialFrames) == "table" then
    table.insert(UISpecialFrames, "GildenHubEventDialog")
  end
  d.title = d:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  d.title:SetPoint("TOP", 0, -6)

  d.titleBox = input(d, L.EVENT_FIELD_TITLE, 210, -40, E().MAX_TITLE)
  d.dateBox = input(d, L.EVENT_FIELD_DATE, 90, -70, 10)
  d.timeBox = input(d, L.EVENT_FIELD_TIME, 60, -100, 5)
  local kindLabel = d:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  kindLabel:SetPoint("TOPLEFT", 22, -130)
  kindLabel:SetText(L.EVENT_FIELD_KIND)
  local kind = W.CreateFilterButton(d, "")
  kind:SetSize(150, 22)
  kind:SetPoint("TOPLEFT", 114, -126)
  kind:SetScript("OnClick", function(self)
    local list = E().KINDS
    local i = 1
    for n, k in ipairs(list) do
      if k == d.kind then i = n % #list + 1 end
    end
    d.kind = list[i]
    self:SetText(kindText(d.kind))
  end)
  d.kindButton = kind
  d.sizeBox = input(d, L.EVENT_FIELD_SIZE, 40, -160, 2)
  d.sizeBox:SetNumeric(true)
  d.noteBox = input(d, L.EVENT_FIELD_NOTE, 210, -190, E().MAX_NOTE)

  local ok = CreateFrame("Button", nil, d, "UIPanelButtonTemplate")
  ok:SetSize(130, 24)
  ok:SetPoint("BOTTOMRIGHT", -20, 14)
  ok:SetScript("OnClick", function() Panel.SubmitDialog() end)
  d.okButton = ok
  local cancel = CreateFrame("Button", nil, d, "UIPanelButtonTemplate")
  cancel:SetSize(100, 24)
  cancel:SetPoint("RIGHT", ok, "LEFT", -8, 0)
  cancel:SetText(L.ORDER_DIALOG_CANCEL)
  cancel:SetScript("OnClick", function() d:Hide() end)
  d.error = d:CreateFontString(nil, "OVERLAY", "GameFontRedSmall")
  d.error:SetPoint("BOTTOMLEFT", 22, 44)
  return d
end

-- mode "new" | "edit"
function Panel.OpenDialog(mode, ev)
  dialog = dialog or createDialog()
  local d = dialog
  d.mode, d.eventId = mode, ev and ev.id
  local at = ev and ev.at or (math.floor(now() / 3600) + 24) * 3600 -- Standard: morgen, volle Stunde
  if type(date) == "function" then
    d.dateBox:SetText(date("%d.%m.%Y", at))
    d.timeBox:SetText(ev and date("%H:%M", at) or "20:00")
  end
  d.titleBox:SetText(ev and ev.title or "")
  d.kind = ev and ev.kind or "raid"
  d.kindButton:SetText(kindText(d.kind))
  d.sizeBox:SetText(tostring(ev and ev.size or 0))
  d.noteBox:SetText(ev and ev.note or "")
  d.error:SetText("")
  local title = mode == "new" and L.EVENT_DIALOG_NEW or L.EVENT_DIALOG_EDIT
  d.title:SetText(title)
  if type(d.TitleText) == "table" then d.TitleText:SetText(title) end
  d.okButton:SetText(mode == "new" and L.EVENT_DIALOG_CREATE or L.ORDER_DIALOG_SAVE)
  d:Show()
  return d
end

function Panel.SubmitDialog()
  local d = dialog
  local toTable = type(date) == "function" and function(t) return date("*t", t) end or nil
  local at = E().ParseDateTime(d.dateBox:GetText(), d.timeBox:GetText(), time,
    toTable and toTable(now()), toTable)
  if not at then
    d.error:SetText(L.EVENT_ERR_time)
    return nil, "time"
  end
  local fields = { title = d.titleBox:GetText(), at = at, kind = d.kind, size = tonumber(d.sizeBox:GetText()) or 0,
    note = d.noteBox:GetText() }
  local result, why
  if d.mode == "new" then
    result, why = S().Create(fields)
  else
    result, why = S().Edit(d.eventId, fields)
  end
  if not result then
    d.error:SetText(L["EVENT_ERR_" .. tostring(why)] or (L.ORDER_ERR .. " " .. tostring(why)))
    return nil, why
  end
  state.selected = result.id
  d:Hide()
  Panel.Refresh()
  return result
end

----------------------------------------------------------------------
-- Reiter
----------------------------------------------------------------------

local function button(parent, text, width, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(width, 22)
  b:SetText(text)
  b:SetScript("OnClick", onClick)
  return b
end

local function selectedEvent()
  return state.selected and (GH.db.events or {})[state.selected]
end

function Panel.Create(parent)
  local new = button(parent, L.EVENT_NEW, 150, function() Panel.OpenDialog("new") end)
  new:SetPoint("TOPLEFT", 2, -2)

  -- Terminliste
  ui.rows = {}
  local listFrame = CreateFrame("Frame", nil, parent)
  listFrame:SetPoint("TOPLEFT", 2, -30)
  listFrame:SetSize(LIST_WIDTH, LIST_ROWS * ROW_HEIGHT)
  listFrame:EnableMouseWheel(true)
  listFrame:SetScript("OnMouseWheel", function(_, delta)
    state.offset = math.max(0, state.offset - delta)
    Panel.Refresh()
  end)
  for i = 1, LIST_ROWS do
    local b = W.NavButton(listFrame, LIST_WIDTH, ROW_HEIGHT - 1)
    b:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
    GH.UI.Style.SetAtlas(b.normal, GH.UI.Style.NAV_ATLAS[0])
    b:SetScript("OnClick", function(self)
      if self.event then
        state.selected = self.event.id
        Panel.Refresh()
      end
    end)
    ui.rows[i] = b
  end
  ui.empty = parent:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  ui.empty:SetPoint("TOPLEFT", DETAIL_X, -40)
  ui.empty:SetWidth(480)
  ui.empty:SetJustifyH("LEFT")

  -- Detail
  local d = {}
  d.title = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  d.title:SetPoint("TOPLEFT", DETAIL_X, -4)
  d.title:SetWidth(500)
  d.title:SetJustifyH("LEFT")
  d.info = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  d.info:SetPoint("TOPLEFT", DETAIL_X, -30)
  d.info:SetWidth(500)
  d.info:SetJustifyH("LEFT")
  d.note = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  d.note:SetPoint("TOPLEFT", DETAIL_X, -50)
  d.note:SetWidth(500)
  d.note:SetJustifyH("LEFT")

  -- eigene Anmeldung
  d.signup = {}
  local prev
  for _, status in ipairs(E().STATUSES) do
    local b = button(parent, L["SIGNUP_DO_" .. status], 96, function()
      local ev = selectedEvent()
      if ev then
        local role = status ~= "no" and (ui.role or S().DefaultRole()) or nil
        local _, why = S().SignUp(ev.id, status, role)
        if why then GH.Print(L.ORDER_ERR .. " " .. tostring(why)) end
      end
    end)
    if prev then
      b:SetPoint("LEFT", prev, "RIGHT", 4, 0)
    else
      b:SetPoint("TOPLEFT", DETAIL_X, -78)
    end
    d.signup[status] = b
    prev = b
  end
  d.role = W.CreateFilterButton(parent, "")
  d.role:SetSize(130, 22)
  d.role:SetPoint("LEFT", prev, "RIGHT", 12, 0)
  d.role:SetScript("OnClick", function()
    local list = E().ROLES
    local cur = ui.role or S().DefaultRole()
    local i = 1
    for n, r in ipairs(list) do
      if r == cur then i = n % #list + 1 end
    end
    ui.role = list[i]
    -- bereits zugesagt? Rolle gleich mitändern
    local ev = selectedEvent()
    local mine = ev and S().MySignup(ev.id)
    if mine and mine.s ~= "no" then
      S().SignUp(ev.id, mine.s, ui.role)
    else
      Panel.Refresh()
    end
  end)
  d.mine = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  d.mine:SetPoint("TOPLEFT", DETAIL_X, -104)

  -- Zusagen nach Rolle
  d.cols = {}
  for i, role in ipairs(E().ROLES) do
    local head = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    head:SetPoint("TOPLEFT", DETAIL_X + (i - 1) * 168, -128)
    local list = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    list:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -4)
    list:SetWidth(160)
    list:SetJustifyH("LEFT")
    list:SetJustifyV("TOP")
    d.cols[role] = { head = head, list = list }
  end
  d.others = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  d.others:SetPoint("TOPLEFT", DETAIL_X, -340)
  d.others:SetWidth(500)
  d.others:SetJustifyH("LEFT")

  d.edit = button(parent, L.EVENT_EDIT, 110, function()
    local ev = selectedEvent()
    if ev then Panel.OpenDialog("edit", ev) end
  end)
  d.edit:SetPoint("TOPLEFT", DETAIL_X, -400)
  d.cancel = button(parent, L.EVENT_CANCEL, 130, function()
    local ev = selectedEvent()
    if ev then S().Edit(ev.id, { cancelled = not ev.cancelled }) end
  end)
  d.cancel:SetPoint("LEFT", d.edit, "RIGHT", 6, 0)
  ui.detail = d
end

local function nameList(names)
  if #names == 0 then
    return "|cff888888-|r"
  end
  local out = {}
  for i, n in ipairs(names) do
    local c = GH.db.chars[n]
    local r, g, b = W.ClassColor(c and c.class)
    out[i] = string.format("|cff%02x%02x%02x%s|r", r * 255, g * 255, b * 255, n)
  end
  return table.concat(out, "\n")
end

local function showDetail(ev)
  local d = ui.detail
  local all = { d.title, d.info, d.note, d.mine, d.others, d.role, d.edit, d.cancel }
  for _, s in pairs(d.signup) do all[#all + 1] = s end
  for _, c in pairs(d.cols) do all[#all + 1] = c.head; all[#all + 1] = c.list end
  for _, w in ipairs(all) do w:SetShown(ev ~= nil) end
  if not ev then
    return
  end
  d.title:SetText(ev.cancelled and ("|cff888888" .. ev.title .. " (" .. L.EVENT_CANCELLED .. ")|r") or ev.title)
  local size = ev.size > 0 and (" · " .. string.format(L.EVENT_SIZE, ev.size)) or ""
  d.info:SetText(string.format("%s · %s · %s %s%s", S().TimeText(ev.at), kindText(ev.kind), L.EVENT_BY, ev.creator,
    size))
  d.note:SetText(ev.note or "")
  local r = E().Roster((GH.db.signups or {})[ev.id])
  local mine = S().MySignup(ev.id)
  local role = ui.role or (mine and mine.r) or S().DefaultRole()
  ui.role = role
  d.role:SetText(L.ROLE .. ": " .. roleText(role))
  d.mine:SetText(mine and string.format(L.SIGNUP_MINE, L["SIGNUP_" .. mine.s], mine.r and roleText(mine.r) or "-")
    or L.SIGNUP_NONE)
  for _, s in pairs(d.signup) do s:SetEnabled(not ev.cancelled) end
  for _, rl in ipairs(E().ROLES) do
    local col = d.cols[rl]
    col.head:SetText(string.format("%s (%d)", roleText(rl), #r.yes[rl]))
    col.list:SetText(nameList(r.yes[rl]))
  end
  local lines = {}
  if #r.yes.none > 0 then lines[#lines + 1] = L.SIGNUP_NOROLE .. ": " .. table.concat(r.yes.none, ", ") end
  lines[#lines + 1] = string.format("%s (%d): %s", L.SIGNUP_maybe, #r.maybe, #r.maybe > 0 and table.concat(r.maybe, ", ")
    or "-")
  lines[#lines + 1] = string.format("%s (%d): %s", L.SIGNUP_no, #r.no, #r.no > 0 and table.concat(r.no, ", ") or "-")
  d.others:SetText(table.concat(lines, "\n"))
  local canEdit = S().CanEdit(ev)
  d.edit:SetShown(canEdit)
  d.cancel:SetShown(canEdit)
  d.cancel:SetText(ev.cancelled and L.EVENT_REOPEN or L.EVENT_CANCEL)
  GH.UI.SetStatus(string.format(L.STATUS_EVENT, r.counts.yes, r.counts.tank, r.counts.heal, r.counts.dps,
    r.counts.maybe))
end

function Panel.Rows()
  return E().Upcoming(GH.db.events or {}, now(), true)
end

function Panel.Refresh()
  if not ui.rows or not GH.store then
    return
  end
  local list = Panel.Rows()
  local found = false
  for _, ev in ipairs(list) do
    if ev.id == state.selected then found = true end
  end
  if not found then
    -- nächster anstehender Termin
    state.selected = nil
    for _, ev in ipairs(list) do
      if ev.at >= now() and not ev.cancelled then state.selected = ev.id break end
    end
    state.selected = state.selected or (list[1] and list[1].id)
  end
  state.offset = math.min(state.offset, math.max(0, #list - LIST_ROWS))
  for i, b in ipairs(ui.rows) do
    local ev = list[i + state.offset]
    b.event = ev
    if ev then
      local text = S().TimeText(ev.at) .. "  " .. ev.title
      local mine = S().MySignup(ev.id)
      local mark = mine and ("|T" .. READY_ICON[mine.s] .. ":12:12|t ") or ""
      b:SetText(ev.cancelled and ("|cff888888" .. text .. "|r") or (mark .. text))
      b.select:SetShown(ev.id == state.selected)
      b:Show()
    else
      b:Hide()
    end
  end
  ui.empty:SetText(#list == 0 and L.EVENT_EMPTY or "")
  showDetail(selectedEvent())
  if #list == 0 then
    GH.UI.SetStatus(L.EVENT_EMPTY_STATUS)
  end
end

return Panel
