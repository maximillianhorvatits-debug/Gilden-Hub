-- Kleine Bausteine für die Tabs: Tabelle mit Spalten, Mausrad-Blättern und Suchfeld.
local _, GH = ...

local Widgets = {}
GH.UI.Widgets = Widgets

-- columns: { { key, label (Text), width } ... }
-- Rückgabe: Objekt mit :SetData(rows, fill) ; fill(rowFrame, data) setzt die Zellen
function Widgets.CreateTable(parent, columns, opts)
  opts = opts or {}
  local rowHeight = opts.rowHeight or 18
  local numRows = opts.numRows or 16
  local t = { offset = 0, data = {}, columns = columns, numRows = numRows }

  local x = 0
  t.headers = {}
  for _, col in ipairs(columns) do
    local h
    if opts.onSort and not col.noSort then
      -- Sortierbarer Spaltenkopf wie im Auktionshaus: Klick sortiert, nochmal dreht um
      h = CreateFrame("Button", nil, parent)
      h:SetSize(col.width - 2, 18)
      h:SetPoint("TOPLEFT", (opts.x or 0) + x, (opts.y or 0) + 3)
      local bg = h:CreateTexture(nil, "BACKGROUND")
      bg:SetAllPoints()
      bg:SetColorTexture(0.12, 0.1, 0.08, 1)
      local line = h:CreateTexture(nil, "BORDER")
      line:SetPoint("BOTTOMLEFT")
      line:SetPoint("BOTTOMRIGHT")
      line:SetHeight(1)
      line:SetColorTexture(0.45, 0.38, 0.25, 1)
      local hl = h:CreateTexture(nil, "HIGHLIGHT")
      hl:SetAllPoints()
      hl:SetColorTexture(1, 0.82, 0, 0.12)
      h:SetNormalFontObject("GameFontNormalSmall")
      h:SetText(col.label)
      h:GetFontString():SetPoint("LEFT", 4, 0)
      h:SetScript("OnClick", function() opts.onSort(col.key) end)
    else
      h = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
      h:SetPoint("TOPLEFT", (opts.x or 0) + x + 2, opts.y or 0)
      h:SetText(col.label)
    end
    t.headers[col.key] = h
    x = x + col.width
  end

  -- Pfeil am sortierten Spaltenkopf
  function t:SetSortIndicator(key, descending)
    for _, col in ipairs(self.columns) do
      local h = self.headers[col.key]
      local text = col.label
      if col.key == key then
        text = text .. (descending and " v" or " ^")
      end
      h:SetText(text)
    end
  end

  -- Dunkler Einsatz hinter der Liste, wie im Auktionshaus
  local inset = GH.UI.Style.Inset(parent)
  inset:SetPoint("TOPLEFT", (opts.x or 0) - 4, (opts.y or 0) - 15)
  inset:SetSize(x + 26, rowHeight * numRows + 8)
  t.inset = inset

  local list = CreateFrame("Frame", nil, parent)
  list:SetPoint("TOPLEFT", opts.x or 0, (opts.y or 0) - 19)
  list:SetSize(x, rowHeight * numRows)
  list:EnableMouseWheel(true)
  list:SetScript("OnMouseWheel", function(_, delta)
    t.offset = t.offset - delta * 3
    t:Render()
  end)
  t.list = list

  -- Scrollleiste rechts neben der Liste
  t.bar = GH.UI.Style.ScrollBar(parent, function(offset)
    t.offset = offset
    t:Render()
  end)
  if t.bar then
    t.bar:SetPoint("TOPLEFT", list, "TOPRIGHT", 4, -16)
    t.bar:SetPoint("BOTTOMLEFT", list, "BOTTOMRIGHT", 4, 16)
  end

  t.rows = {}
  for i = 1, numRows do
    local row = CreateFrame("Button", nil, list)
    row:SetSize(x, rowHeight)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * rowHeight)
    if i % 2 == 0 then
      -- leichte Streifen wie die Zeilen im Auktionshaus
      local stripe = row:CreateTexture(nil, "BACKGROUND")
      stripe:SetAllPoints()
      stripe:SetColorTexture(1, 1, 1, 0.03)
    end
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(0.6, 0.75, 1, 0.12)
    row.cells = {}
    local cx = 0
    for _, col in ipairs(columns) do
      local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      fs:SetPoint("LEFT", cx + 2, 0)
      fs:SetWidth(col.width - 6)
      fs:SetJustifyH("LEFT")
      fs:SetWordWrap(false)
      row.cells[col.key] = fs
      cx = cx + col.width
    end
    if opts.onEnter then
      row:SetScript("OnEnter", function(self)
        if self.data then opts.onEnter(self, self.data) end
      end)
      row:SetScript("OnLeave", function(self)
        if opts.onLeave then opts.onLeave(self) end
        GameTooltip:Hide()
      end)
    end
    if opts.onClick then
      if opts.rightClick then
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
      end
      row:SetScript("OnClick", function(self, button)
        if self.data then opts.onClick(self, self.data, button) end
      end)
    end
    t.rows[i] = row
  end

  local empty = list:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  empty:SetPoint("CENTER")
  t.empty = empty

  local range = parent:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  range:SetPoint("TOPRIGHT", list, "BOTTOMRIGHT", 0, -2)
  t.range = range

  function t:SetData(rows, fill, emptyText)
    self.data = rows or {}
    self.fill = fill
    self.emptyText = emptyText
    self:Render()
  end

  function t:Render()
    local rows = self.data
    local maxOffset = math.max(0, #rows - self.numRows)
    self.offset = math.max(0, math.min(self.offset, maxOffset))
    for i, row in ipairs(self.rows) do
      local d = rows[self.offset + i]
      row.data = d
      if d then
        self.fill(row, d)
        row:Show()
      else
        row:Hide()
      end
    end
    if self.bar then
      self.bar:Update(self.offset, maxOffset)
    end
    if #rows == 0 then
      self.empty:SetText(self.emptyText or "")
      self.empty:Show()
      self.range:SetText("")
    else
      self.empty:Hide()
      self.range:SetText(string.format("%d-%d / %d", self.offset + 1, math.min(#rows, self.offset + self.numRows), #rows))
    end
  end

  return t
end

-- Suchfeld wie im Auktionshaus (SearchBoxTemplate mit Lupe und X), sonst einfaches Eingabefeld.
-- onChange(text) bei jeder Eingabe.
function Widgets.CreateSearch(parent, hint, width, onChange)
  local box, used = GH.UI.Style.TryFrame("EditBox", nil, parent, { "SearchBoxTemplate" }, "InputBoxTemplate")
  box:SetSize(width or 170, 20)
  box:SetAutoFocus(false)
  if used then
    -- Die Vorlage hat eigene Skripte (Hinweistext, X-Knopf); nur dranhängen
    if type(box.Instructions) == "table" then box.Instructions:SetText(hint) end
    box:HookScript("OnTextChanged", function(self) onChange(self:GetText() or "") end)
    return box
  end
  local label = parent:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  label:SetPoint("LEFT", box, "LEFT", 2, 0)
  label:SetText(hint)
  box:SetScript("OnTextChanged", function(self) onChange(self:GetText() or "") end)
  box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  box:SetScript("OnEditFocusGained", function() label:Hide() end)
  box:SetScript("OnEditFocusLost", function(self)
    if (self:GetText() or "") == "" then label:Show() end
  end)
  return box
end

-- „Filter ▶“-Knopf wie im Auktionshaus (UIMenuButtonStretchTemplate mit Pfeil), sonst normaler Knopf
function Widgets.CreateFilterButton(parent, text)
  local b, used = GH.UI.Style.TryFrame("Button", nil, parent, { "UIMenuButtonStretchTemplate" }, "UIPanelButtonTemplate")
  b:SetSize(100, 22)
  b:SetText(text)
  if used then
    local arrow = b:CreateTexture(nil, "ARTWORK")
    arrow:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
    arrow:SetSize(10, 12)
    arrow:SetPoint("RIGHT", -6, 0)
    b.arrow = arrow
  end
  return b
end

-- Name farbig: Klassenfarbe, grauer Zusatz wenn offline
function Widgets.ClassColor(class)
  if class and C_ClassColor and type(C_ClassColor.GetClassColor) == "function" then
    local c = C_ClassColor.GetClassColor(class)
    if c then
      return c.r, c.g, c.b
    end
  end
  return 1, 1, 1
end

-- Namensliste: online grün, sonst grau
function Widgets.NameList(names, chars, max)
  local parts = {}
  for i, n in ipairs(names) do
    if max and i > max then
      parts[#parts + 1] = string.format("+%d", #names - max)
      break
    end
    local c = chars[n]
    if c and c.online then
      parts[#parts + 1] = "|cff40ff40" .. n .. "|r"
    else
      parts[#parts + 1] = "|cffbbbbbb" .. n .. "|r"
    end
  end
  return table.concat(parts, ", ")
end
-- Knopf der Auktionshaus-Navigation (Atlas-Grafiken, sonst Farbflächen)
function Widgets.NavButton(parent, width, height)
  local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
  b:SetSize(width, height)
  b.normal = b:CreateTexture(nil, "BACKGROUND")
  b.normal:SetAllPoints()
  b.select = b:CreateTexture(nil, "ARTWORK")
  b.select:SetAllPoints()
  b.select:Hide()
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  if not GH.UI.Style.SetAtlas(hl, GH.UI.Style.NAV_ATLAS.highlight) then
    hl:SetColorTexture(1, 0.82, 0, 0.15)
  end
  if not GH.UI.Style.SetAtlas(b.select, GH.UI.Style.NAV_ATLAS.select) then
    b.select:SetColorTexture(1, 0.82, 0, 0.25)
  end
  b:SetNormalFontObject("GameFontNormalSmall")
  b:SetHighlightFontObject("GameFontHighlightSmall")
  b:SetText(" ")
  local fs = b:GetFontString()
  fs:SetJustifyH("LEFT")
  fs:SetWordWrap(false)
  return b
end

-- Häkchen mit Beschriftung; onClick(checked)
function Widgets.Check(parent, label, onClick)
  local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  cb:SetSize(22, 22)
  local text = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  text:SetPoint("LEFT", cb, "RIGHT", 2, 1)
  text:SetText(label)
  cb.label = text
  cb:SetScript("OnClick", function(self) onClick(self:GetChecked() and true or false) end)
  return cb
end

