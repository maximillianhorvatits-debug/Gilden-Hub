-- Aufträge-Reiter (SPEC F4) im Stil der übrigen Reiter:
--   links  Ansichten wie die Auktionshaus-Navigation: Herstellen · Bestellt · Offen, darüber „Neuer Auftrag“
--   rechts Tabelle der Aufträge, darunter die Aktionsleiste für den gewählten Auftrag
--   Dialog „Neuer Auftrag“ / „Auftrag bearbeiten“ / „Neu zuweisen“
local _, GH = ...
local L = GH.L
local W = GH.UI.Widgets

local Panel = {}
GH.UI.panels.orders = Panel

local NAV_WIDTH = 150
local NAV_HEIGHT = 22
local VIEWS = { "crafting", "requested", "open", "shopping" }

local state = { view = "crafting", selected = nil }
Panel.state = state
local ui = {}

local function S() return GH.OrderService end
local function O() return GH.Orders end

----------------------------------------------------------------------
-- Daten
----------------------------------------------------------------------

local function materialsText(m)
  return m == "crafter" and L.ORDER_MAT_CRAFTER or L.ORDER_MAT_CUSTOMER
end

local STATUS_COLOR = {
  OFFEN = "|cffffffff", ANGENOMMEN = "|cffffd100", HERGESTELLT = "|cff40c0ff",
  UEBERGEBEN = "|cff40ff40", ABGEBROCHEN = "|cff888888",
}

-- Materialien eines Rezepts: gescannte Daten, sonst Referenzliste. Rückgabe: reagents, Ertrag
local function recipeOfFn()
  local info = GH.db.recipeInfo or {}
  local ref
  return function(recipeId)
    local ri = recipeId and info[recipeId]
    if ri and ri.reagents and #ri.reagents > 0 then
      return ri.reagents, ri.qty
    end
    ref = ref or (GH.Reference and GH.Reference.Merge() or {})
    for _, set in pairs(ref) do
      local e = set[recipeId]
      if type(e) == "table" and e.reagents then
        return e.reagents, nil
      end
    end
    return nil
  end
end

-- Einkaufsliste (Model/Shopping.lua) mit AH-Preisen. Rückgabe: Zeilen, Summe, Aufträge, ohne Materialdaten
function Panel.ShoppingRows()
  local me = S().Me()
  if not me then
    return {}, nil, 0, 0
  end
  local list, used, unknown = GH.Shopping.Build(GH.db.orders or {}, me, recipeOfFn(), GH.Items.BagCount)
  local sum = GH.Shopping.Cost(list, function(id) return (GH.Prices.Get(id)) end)
  local rows = {}
  for _, e in ipairs(list) do
    local it = GH.Items.Get(e.itemID)
    rows[#rows + 1] = {
      shop = e, id = "item:" .. e.itemID, name = it.name or ("#" .. e.itemID), icon = it.icon, quality = it.quality,
    }
  end
  return rows, sum, used, unknown
end

-- Zeilen der gewählten Ansicht
function Panel.BuildRows(view)
  if view == "shopping" then
    return (Panel.ShoppingRows())
  end
  local all = GH.db.orders or {}
  local me = S().Me()
  local ids = {}
  if not me then
    return {}
  end
  -- Herstellen/Bestellt: auch Aufträge meiner Twinks (Aktionen nur auf dem jeweiligen Charakter)
  if view == "crafting" then
    for _, who in ipairs(S().MyChars()) do
      for _, g in ipairs(O().CraftingFor(all, who)) do
        for _, id in ipairs(g.ids) do ids[#ids + 1] = id end
      end
    end
  elseif view == "requested" then
    for _, who in ipairs(S().MyChars()) do
      for _, id in ipairs(O().RequestedBy(all, who)) do ids[#ids + 1] = id end
    end
    -- offene zuerst, abgeschlossene ans Ende (neueste zuerst)
    table.sort(ids, function(a, b)
      local fa, fb = O().IsFinal(all[a].status), O().IsFinal(all[b].status)
      if fa ~= fb then return fb end
      return (all[a].createdAt or 0) > (all[b].createdAt or 0)
    end)
  else
    ids = O().OpenFor(all, me, function(actor, rid) return GH.store:Knows(actor, rid) end)
  end
  local rows = {}
  for _, id in ipairs(ids) do
    local o = all[id]
    local item = o.itemId and GH.Items.Get(o.itemId) or {}
    rows[#rows + 1] = {
      id = id, order = o, name = S().ItemText(o), icon = item.icon, quality = item.quality,
      person = view == "requested" and (o.crafter or L.ORDER_ANYONE) or o.requester,
    }
  end
  return rows
end

----------------------------------------------------------------------
-- Dialog: neuer Auftrag / bearbeiten / neu zuweisen
----------------------------------------------------------------------

local dialog

local function crafterChoices(recipeId)
  local list = { false } -- false = irgendwer
  local me = S().Me()
  for _, name in ipairs(recipeId and GH.store:WhoKnows(recipeId) or {}) do
    if not (me and GH.Names.Equal(name, me)) then
      list[#list + 1] = name
    end
  end
  return list
end

local function crafterLabel(name)
  if not name then
    return L.ORDER_ANYONE
  end
  local c = GH.store:GetChar(name)
  return (c and c.online) and ("|cff40ff40" .. name .. "|r") or name
end

local function itemForRecipe(recipeId)
  local info = (GH.db.recipeInfo or {})[recipeId]
  if info and info.item then
    return info.item
  end
  local ref = GH.Reference and GH.Reference.Merge() or {}
  for _, set in pairs(ref) do
    local e = set[recipeId]
    if type(e) == "table" and e.item then return e.item end
  end
  return nil
end

local function recipesPanel() return GH.UI.panels.recipes end

-- Zeile wie im Rezepte-Reiter (Tooltip, Materialien); ohne Hinweis „Rechtsklick: Auftrag anlegen“
local function recipeData(recipeId)
  local r = recipeId and recipesPanel().RecipeData(recipeId)
  if r then r.noOrderHint = true end
  return r
end

local MAT_LINES = 6

-- Materialien für die gewählte Menge: Vorhanden / Benötigt (Tascheninhalt, wie im Rezepte-Reiter)
local function materialsRefresh(d, data, hidden)
  local RF = GH.RecipeFilter
  local crafts = RF.Crafts(d.fields.quantity, data and data.qty)
  local _, list = RF.Materials(RF.Scale(data and data.reagents, crafts), GH.Items.BagCount)
  if hidden or not data then
    d.matHeader:SetText("")
  elseif #list == 0 then
    d.matHeader:SetText("|cff999999" .. L.TOOLTIP_NO_REAGENTS .. "|r")
  else
    local qty = math.max(1, tonumber(d.fields.quantity) or 1)
    d.matHeader:SetText(string.format(L.DETAIL_REAGENTS_FOR, qty))
  end
  for i, line in ipairs(d.matLines) do
    local m = not hidden and list[i]
    line.itemID = m and m.itemID or nil
    if m and i == MAT_LINES and #list > MAT_LINES then
      line:SetText(string.format("      |cff999999+%d …|r", #list - MAT_LINES + 1))
      line.itemID = nil
      line:Show()
    elseif m then
      local it = GH.Items.Get(m.itemID)
      local icon = it.icon and ("|T" .. it.icon .. ":14:14|t ") or ""
      local color = m.ok and "|cff40ff40" or "|cffff4040"
      line:SetText(string.format("      %s%s  %s%d / %d|r", icon, it.name or ("#" .. m.itemID), color, m.have, m.need))
      line:Show()
    else
      line:Hide()
    end
  end
end

local function dialogRefresh()
  local d = dialog
  local f = d.fields
  local reassign = d.mode == "reassign"
  local data = recipeData(f.recipeId)
  d.recipeData = data
  local icon = data and data.icon and ("|T" .. data.icon .. ":16:16|t ") or ""
  d.recipeLabel:SetText(f.recipeId and (icon .. S().ItemText({ recipeId = f.recipeId, itemId = f.itemId }))
    or L.ORDER_PICK_RECIPE)
  materialsRefresh(d, data, reassign)
  d.crafterButton:SetText(L.ORDER_CRAFTER .. ": " .. crafterLabel(f.crafter))
  d.matCustomer:SetChecked(f.materials ~= "crafter")
  d.matCrafter:SetChecked(f.materials == "crafter")
  -- Ergebnisliste der Rezeptsuche (nur Rezepte, die jemand in der Gilde kann)
  local rows = {}
  if not reassign then
    rows = GH.Catalog.Search(GH.store, GH.db.recipeInfo or {}, recipesPanel().NameOf, { query = d.query or "" })
  end
  for i, b in ipairs(d.results) do
    local r = rows[i]
    b.data = r
    if r then
      recipesPanel().Enrich(r)
      r.noOrderHint = true
      local mark = r.id == f.recipeId and "|cffffd100> |r" or ""
      b:SetText(string.format("%s%s |cff888888(%d)|r", mark, r.name, #r.crafters))
      b:Show()
    else
      b:Hide()
    end
  end
  for _, w in ipairs(d.editOnly) do
    if reassign then w:Hide() else w:Show() end
  end
  d.okButton:SetEnabled(f.recipeId ~= nil)
end

local function createDialog()
  local d = GH.UI.Style.TryFrame("Frame", "GildenHubOrderDialog", UIParent, { "BasicFrameTemplateWithInset" },
    "BackdropTemplate")
  d:SetSize(380, 560)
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
    table.insert(UISpecialFrames, "GildenHubOrderDialog")
  end
  d.title = d:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  d.title:SetPoint("TOP", 0, -6)
  d.editOnly = {}

  local search = W.CreateSearch(d, L.SEARCH_RECIPE_HINT, 340, function(text)
    d.query = text
    if d:IsShown() then dialogRefresh() end
  end)
  search:SetPoint("TOPLEFT", 22, -34)
  d.search = search
  d.editOnly[#d.editOnly + 1] = search

  d.results = {}
  for i = 1, 8 do
    local b = W.NavButton(d, 336, 19)
    b:SetPoint("TOPLEFT", 20, -58 - (i - 1) * 20)
    GH.UI.Style.SetAtlas(b.normal, GH.UI.Style.NAV_ATLAS[1])
    b:SetScript("OnClick", function(self)
      if self.data then
        d.fields.recipeId = self.data.id
        d.fields.itemId = itemForRecipe(self.data.id)
        d.fields.crafter = nil
        dialogRefresh()
      end
    end)
    -- gleicher Tooltip wie im Rezepte-Reiter (Gegenstand, Materialien, AH-Preise, Hersteller)
    b:SetScript("OnEnter", function(self)
      if self.data then recipesPanel().ShowTooltip(self, self.data) end
    end)
    b:SetScript("OnLeave", function() recipesPanel().HideTooltip() end)
    d.results[i] = b
    d.editOnly[#d.editOnly + 1] = b
  end

  -- Gewähltes Rezept (mit Tooltip) und seine Materialien
  local y = -228
  local label = CreateFrame("Button", nil, d)
  label:SetSize(336, 18)
  label:SetPoint("TOPLEFT", 20, y)
  label:SetNormalFontObject("GameFontNormal")
  label:SetText(" ")
  label:GetFontString():SetPoint("LEFT", 2, 0)
  label:GetFontString():SetJustifyH("LEFT")
  label:SetScript("OnEnter", function(self)
    if d.recipeData then recipesPanel().ShowTooltip(self, d.recipeData) end
  end)
  label:SetScript("OnLeave", function() recipesPanel().HideTooltip() end)
  d.recipeLabel = label

  y = y - 20
  d.matHeader = d:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  d.matHeader:SetPoint("TOPLEFT", 24, y)
  d.matLines = {}
  for i = 1, MAT_LINES do
    local line = CreateFrame("Button", nil, d)
    line:SetSize(330, 16)
    line:SetPoint("TOPLEFT", 20, y - 2 - i * 16)
    line:SetNormalFontObject("GameFontHighlightSmall")
    line:SetText(" ")
    line:GetFontString():SetPoint("LEFT", 0, 0)
    line:GetFontString():SetJustifyH("LEFT")
    line:SetScript("OnEnter", function(self)
      if not self.itemID then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      if GameTooltip.SetItemByID then
        GameTooltip:SetItemByID(self.itemID)
      else
        GameTooltip:SetHyperlink("item:" .. self.itemID)
      end
      GameTooltip:Show()
    end)
    line:SetScript("OnLeave", function() GameTooltip:Hide() end)
    d.matLines[i] = line
  end

  y = y - 2 - (MAT_LINES + 1) * 16 - 8
  local qtyLabel = d:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  qtyLabel:SetPoint("TOPLEFT", 22, y)
  qtyLabel:SetText(L.ORDER_QUANTITY)
  local qty = CreateFrame("EditBox", nil, d, "InputBoxTemplate")
  qty:SetSize(40, 20)
  qty:SetPoint("LEFT", qtyLabel, "RIGHT", 10, 0)
  qty:SetAutoFocus(false)
  qty:SetNumeric(true)
  qty:SetMaxLetters(4)
  qty:SetScript("OnTextChanged", function(self)
    d.fields.quantity = tonumber(self:GetText())
    if d:IsShown() then materialsRefresh(d, d.recipeData, d.mode == "reassign") end
  end)
  qty:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  d.qty = qty
  d.editOnly[#d.editOnly + 1] = qtyLabel
  d.editOnly[#d.editOnly + 1] = qty

  y = y - 26
  d.matCustomer = W.Check(d, L.ORDER_MAT_CUSTOMER, function()
    d.fields.materials = "customer"
    dialogRefresh()
  end)
  d.matCustomer:SetPoint("TOPLEFT", 18, y)
  d.matCrafter = W.Check(d, L.ORDER_MAT_CRAFTER, function()
    d.fields.materials = "crafter"
    dialogRefresh()
  end)
  d.matCrafter:SetPoint("TOPLEFT", 190, y)
  for _, w in ipairs({ d.matCustomer, d.matCustomer.label, d.matCrafter, d.matCrafter.label }) do
    d.editOnly[#d.editOnly + 1] = w
  end

  y = y - 30
  local crafter = W.CreateFilterButton(d, L.ORDER_ANYONE)
  crafter:SetSize(336, 22)
  crafter:SetPoint("TOPLEFT", 20, y)
  crafter:SetScript("OnClick", function()
    local list = crafterChoices(d.fields.recipeId)
    local cur = d.fields.crafter or false
    local nextIndex = 1
    for i, v in ipairs(list) do
      if v == cur then nextIndex = i % #list + 1 end
    end
    d.fields.crafter = list[nextIndex] or nil
    dialogRefresh()
  end)
  d.crafterButton = crafter

  y = y - 30
  local noteLabel = d:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  noteLabel:SetPoint("TOPLEFT", 22, y)
  noteLabel:SetText(L.ORDER_NOTE)
  local note = CreateFrame("EditBox", nil, d, "InputBoxTemplate")
  note:SetSize(270, 20)
  note:SetPoint("LEFT", noteLabel, "RIGHT", 10, 0)
  note:SetAutoFocus(false)
  note:SetMaxLetters(GH.Orders.MAX_NOTE)
  note:SetScript("OnTextChanged", function(self) d.fields.note = self:GetText() end)
  note:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  d.note = note
  d.editOnly[#d.editOnly + 1] = noteLabel
  d.editOnly[#d.editOnly + 1] = note

  local ok = CreateFrame("Button", nil, d, "UIPanelButtonTemplate")
  ok:SetSize(150, 24)
  ok:SetPoint("BOTTOMRIGHT", -20, 14)
  ok:SetScript("OnClick", function() Panel.SubmitDialog() end)
  d.okButton = ok
  local cancel = CreateFrame("Button", nil, d, "UIPanelButtonTemplate")
  cancel:SetSize(110, 24)
  cancel:SetPoint("RIGHT", ok, "LEFT", -8, 0)
  cancel:SetText(L.ORDER_DIALOG_CANCEL)
  cancel:SetScript("OnClick", function() d:Hide() end)
  d.error = d:CreateFontString(nil, "OVERLAY", "GameFontRedSmall")
  d.error:SetPoint("BOTTOMLEFT", 22, 44)
  return d
end

-- mode: "new" | "edit" | "reassign" ; order: bestehender Auftrag ; recipeId: vorbelegt
function Panel.OpenDialog(mode, order, recipeId)
  dialog = dialog or createDialog()
  local d = dialog
  d.mode, d.orderId = mode, order and order.id
  local src = order or {}
  d.fields = {
    recipeId = src.recipeId or recipeId, itemId = src.itemId or (recipeId and itemForRecipe(recipeId)),
    quantity = src.quantity or 1, materials = src.materials or "customer", crafter = src.crafter, note = src.note or "",
  }
  d.query = ""
  d.search:SetText("")
  d.qty:SetText(tostring(d.fields.quantity))
  d.note:SetText(d.fields.note)
  d.error:SetText("")
  local titles = { new = L.ORDER_DIALOG_NEW, edit = L.ORDER_DIALOG_EDIT, reassign = L.ORDER_DIALOG_REASSIGN }
  d.title:SetText(titles[mode])
  if type(d.TitleText) == "table" then d.TitleText:SetText(titles[mode]) end
  d.okButton:SetText(mode == "new" and L.ORDER_DIALOG_CREATE or L.ORDER_DIALOG_SAVE)
  dialogRefresh()
  d:Show()
  return d
end

-- Direktauftrag (Rezepte-Reiter): Rezept, Gegenstand, Menge = Ertrag je Herstellung, Suche = Rezeptname;
-- kann genau ein anderer Charakter das Rezept, ist er schon als Hersteller gewählt.
function Panel.OpenNew(recipeId)
  GH.UI.GetFrame():Show()
  GH.UI.SelectTab("orders")
  state.view = "requested"
  local d = Panel.OpenDialog("new", nil, recipeId)
  local data = recipeData(recipeId)
  if data then
    d.fields.quantity = data.qty or 1
    local choices = crafterChoices(recipeId)
    if #choices == 2 then
      d.fields.crafter = choices[2]
    end
    d.qty:SetText(tostring(d.fields.quantity))
    d.search:SetText(data.name)
    d.query = data.name
  end
  dialogRefresh()
  return d
end

-- Tascheninhalt geändert (BAG_UPDATE_DELAYED): Materialzeilen im offenen Dialog neu zählen
function Panel.OnBagUpdate()
  if dialog and dialog:IsShown() then
    materialsRefresh(dialog, dialog.recipeData, dialog.mode == "reassign")
  end
  if GH.UI.activeTab == "orders" then
    GH.UI.Refresh() -- Einkaufsliste und Zähler
  end
end

function Panel.SubmitDialog()
  local d = dialog
  local f = d.fields
  local result, why
  if d.mode == "new" then
    result, why = S().Create({ recipeId = f.recipeId, itemId = f.itemId, quantity = f.quantity or 0,
      materials = f.materials, crafter = f.crafter or nil, note = f.note })
  elseif d.mode == "edit" then
    result, why = S().Edit(d.orderId, { recipeId = f.recipeId, itemId = f.itemId, quantity = f.quantity or 0,
      materials = f.materials, crafter = f.crafter or false, note = f.note })
  else
    result, why = S().Reassign(d.orderId, f.crafter or nil)
  end
  if not result then
    d.error:SetText(L["ORDER_ERR_" .. tostring(why)] or (L.ORDER_ERR .. " " .. tostring(why)))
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

local NEXT_LABEL = { ANGENOMMEN = "ORDER_DO_ACCEPT", HERGESTELLT = "ORDER_DO_CRAFTED", UEBERGEBEN = "ORDER_DO_DELIVERED" }

local function updateActions(shopping)
  local a = ui.actions
  if state.view == "shopping" then
    for _, b in ipairs(a.buttons) do b:Hide() end
    shopping = shopping or {}
    local sum, used, unknown = shopping.sum, shopping.used, shopping.unknown
    local text = string.format(L.SHOPPING_SUMMARY, used or 0, sum and GH.PricesScan.Money(sum) or L.NO_AH_PRICE)
    if (unknown or 0) > 0 then
      text = text .. " |cff888888" .. string.format(L.SHOPPING_UNKNOWN, unknown) .. "|r"
    end
    a.label:SetText(text)
    return
  end
  local o = state.selected and (GH.db.orders or {})[state.selected]
  if not o then
    a.label:SetText(L.ORDER_SELECT_HINT)
    for _, b in ipairs(a.buttons) do b:Hide() end
    return
  end
  local can = S().Actions(o)
  local note = o.note ~= "" and (" · " .. o.note) or ""
  -- Auftrag eines Twinks: nur Hinweis, auf welchem Charakter er bearbeitet wird
  local me = S().Me()
  local other = nil
  if not GH.Names.Equal(o.requester, me) and not (o.crafter and GH.Names.Equal(o.crafter, me)) then
    other = S().IsMine(o.crafter) and o.crafter or (S().IsMine(o.requester) and o.requester) or nil
  end
  if other then
    note = note .. " |cff66ccff" .. string.format(L.ORDER_ON_ALT, other) .. "|r"
  end
  a.label:SetText(string.format("%s x%d · %s%s", S().ItemText(o), o.quantity, materialsText(o.materials), note))
  a.next.status = can.next
  a.next:SetText(can.next and L[NEXT_LABEL[can.next]] or "")
  a.next:SetShown(can.next ~= nil)
  a.edit:SetShown(can.edit)
  a.reassign:SetShown(can.reassign)
  a.cancel:SetShown(can.cancel)
end

local function fillShopping(row, d)
  local c, e = row.cells, d.shop
  local icon = d.icon and ("|T" .. d.icon .. ":16:16|t ") or ""
  c.name:SetText(icon .. d.name)
  c.name:SetTextColor(GH.Items.QualityColor(d.quality or 1))
  c.qty:SetText(e.missing > 0 and ("|cffff4040" .. e.missing .. "|r") or "|cff40ff40-|r")
  local color = e.missing > 0 and "|cffff4040" or "|cff40ff40"
  c.person:SetText(string.format("%s%d / %d|r", color, e.have, e.need))
  c.materials:SetText(e.missing > 0 and (e.unit and GH.PricesScan.Money(e.unit) or "|cff888888-|r") or "")
  c.status:SetText(e.missing > 0 and (e.total and GH.PricesScan.Money(e.total) or "|cff888888-|r") or "")
  if row.ghSelected then row.ghSelected:Hide() end
end

local function fill(row, d)
  if d.shop then
    return fillShopping(row, d)
  end
  local c = row.cells
  local o = d.order
  local icon = d.icon and ("|T" .. d.icon .. ":16:16|t ") or ""
  c.name:SetText(icon .. d.name)
  c.name:SetTextColor(GH.Items.QualityColor(d.quality or 1))
  c.qty:SetText("x" .. o.quantity)
  c.person:SetText(d.person)
  c.materials:SetText(materialsText(o.materials))
  c.status:SetText((STATUS_COLOR[o.status] or "") .. S().StatusText(o.status) .. "|r")
  if row.ghSelected then row.ghSelected:Hide() end
  if state.selected == d.id then
    if not row.ghSelected then
      row.ghSelected = row:CreateTexture(nil, "BACKGROUND")
      row.ghSelected:SetAllPoints()
      row.ghSelected:SetColorTexture(1, 0.82, 0, 0.15)
    end
    row.ghSelected:Show()
  end
end

local function showTooltip(row, d)
  if d.shop then
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    if GameTooltip.SetItemByID then
      GameTooltip:SetItemByID(d.shop.itemID)
    else
      GameTooltip:SetHyperlink("item:" .. d.shop.itemID)
    end
    GameTooltip:Show()
    return
  end
  local o = d.order
  local data = recipeData(o.recipeId)
  if data then
    -- wie im Rezepte-Reiter, darunter die Auftragsdaten
    recipesPanel().ShowTooltip(row, data)
  else
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    if o.itemId and GameTooltip.SetItemByID then
      GameTooltip:SetItemByID(o.itemId)
    else
      GameTooltip:AddLine(d.name)
    end
  end
  GameTooltip:AddLine(" ")
  GameTooltip:AddDoubleLine(L.ORDER_REQUESTER, o.requester, 1, 0.82, 0, 1, 1, 1)
  GameTooltip:AddDoubleLine(L.ORDER_CRAFTER, o.crafter or L.ORDER_ANYONE, 1, 0.82, 0, 1, 1, 1)
  GameTooltip:AddDoubleLine(L.ORDER_STATUS, S().StatusText(o.status), 1, 0.82, 0, 1, 1, 1)
  if o.note and o.note ~= "" then
    GameTooltip:AddLine(o.note, 1, 1, 1, true)
  end
  GameTooltip:Show()
end

function Panel.Create(parent)
  local newButton = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  newButton:SetSize(NAV_WIDTH, 22)
  newButton:SetPoint("TOPLEFT", 2, -2)
  newButton:SetText(L.ORDER_NEW)
  newButton:SetScript("OnClick", function() Panel.OpenDialog("new") end)

  ui.nav = {}
  for i, view in ipairs(VIEWS) do
    local b = W.NavButton(parent, NAV_WIDTH, NAV_HEIGHT - 1)
    b:SetPoint("TOPLEFT", 2, -30 - (i - 1) * NAV_HEIGHT)
    GH.UI.Style.SetAtlas(b.normal, GH.UI.Style.NAV_ATLAS[0])
    b:SetScript("OnClick", function()
      state.view = view
      state.selected = nil
      ui.table.offset = 0
      Panel.Refresh()
    end)
    b.view = view
    ui.nav[i] = b
  end

  ui.table = W.CreateTable(parent, {
    { key = "name", label = L.ORDER_COL_ITEM, width = 210 },
    { key = "qty", label = L.ORDER_COL_QTY, width = 44 },
    { key = "person", label = L.ORDER_COL_PERSON, width = 136 },
    { key = "materials", label = L.ORDER_COL_MATERIALS, width = 96 },
    { key = "status", label = L.ORDER_COL_STATUS, width = 90 },
  }, {
    x = NAV_WIDTH + 26, y = -30, numRows = 17,
    onEnter = showTooltip,
    onLeave = function() recipesPanel().HideTooltip() end,
    onClick = function(_, d)
      if d.shop then return end
      state.selected = state.selected ~= d.id and d.id or nil
      Panel.Refresh()
    end,
  })

  -- Aktionsleiste
  local a = {}
  a.label = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  a.label:SetPoint("TOPLEFT", NAV_WIDTH + 26, -392)
  a.label:SetWidth(576)
  a.label:SetJustifyH("LEFT")
  a.label:SetWordWrap(false)
  local function button(text, width, onClick)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 22)
    b:SetText(text)
    b:SetScript("OnClick", onClick)
    return b
  end
  local function selectedOrder()
    return state.selected and (GH.db.orders or {})[state.selected]
  end
  a.next = button("", 150, function(self)
    local o = selectedOrder()
    if o and self.status then
      local _, why = S().Transition(o.id, self.status)
      if why then GH.Print(L.ORDER_ERR .. " " .. tostring(why)) end
    end
  end)
  a.next:SetPoint("TOPLEFT", NAV_WIDTH + 26, -410)
  a.edit = button(L.ORDER_EDIT, 100, function()
    local o = selectedOrder()
    if o then Panel.OpenDialog("edit", o) end
  end)
  a.edit:SetPoint("LEFT", a.next, "RIGHT", 6, 0)
  a.reassign = button(L.ORDER_REASSIGN, 110, function()
    local o = selectedOrder()
    if o then Panel.OpenDialog("reassign", o) end
  end)
  a.reassign:SetPoint("LEFT", a.edit, "RIGHT", 6, 0)
  a.cancel = button(L.ORDER_CANCEL, 100, function()
    local o = selectedOrder()
    if o then S().Transition(o.id, GH.Orders.Status.CANCELLED) end
  end)
  a.cancel:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -8, -410)
  a.buttons = { a.next, a.edit, a.reassign, a.cancel }
  ui.actions = a
end

function Panel.Refresh()
  if not ui.table or not GH.store then
    return
  end
  local crafting, requested, open = S().Counts()
  local shopRows, sum, used, unknown = Panel.ShoppingRows()
  local missing = 0
  for _, r in ipairs(shopRows) do
    if r.shop.missing > 0 then missing = missing + 1 end
  end
  local counts = { crafting = crafting, requested = requested, open = open, shopping = missing }
  for _, b in ipairs(ui.nav) do
    b:SetText(string.format("%s |cff888888(%d)|r", L["ORDER_VIEW_" .. b.view], counts[b.view]))
    b.select:SetShown(b.view == state.view)
  end
  local rows = state.view == "shopping" and shopRows or Panel.BuildRows(state.view)
  if state.selected and not (GH.db.orders or {})[state.selected] then
    state.selected = nil
  end
  -- Spaltenköpfe je Ansicht (Einkaufsliste nutzt dieselbe Tabelle)
  local h = ui.table.headers
  if state.view == "shopping" then
    h.name:SetText(L.SHOP_COL_ITEM)
    h.qty:SetText(L.SHOP_COL_MISSING)
    h.person:SetText(L.SHOP_COL_HAVE)
    h.materials:SetText(L.PRICE_UNIT)
    h.status:SetText(L.PRICE_TOTAL)
  else
    h.name:SetText(L.ORDER_COL_ITEM)
    h.qty:SetText(L.ORDER_COL_QTY)
    h.person:SetText(state.view == "requested" and L.ORDER_CRAFTER or L.ORDER_REQUESTER)
    h.materials:SetText(L.ORDER_COL_MATERIALS)
    h.status:SetText(L.ORDER_COL_STATUS)
  end
  ui.table:SetData(rows, fill, L["ORDER_EMPTY_" .. state.view])
  updateActions({ sum = sum, used = used, unknown = unknown })
  GH.UI.SetStatus(string.format(L.STATUS_ORDERS, crafting, requested, open))
end

return Panel
