-- Blizzard-Optik: Vorlagen (Templates) und Atlas-Grafiken aus dem Spiel nutzen, mit Rückfall.
-- Jede Vorlage wird per pcall versucht. Fehlt sie in Forever, nimmt das Addon den einfachen Stil
-- und merkt sich das für /gh debug ui.
local _, GH = ...

local Style = {}
GH.UI.Style = Style

Style.report = {} -- name -> "ok" | "fehlt"

-- Versucht die Vorlagen der Reihe nach. Rückgabe: frame, benutzte Vorlage (oder nil = ohne)
function Style.TryFrame(frameType, name, parent, templates, fallbackTemplate)
  for _, t in ipairs(templates) do
    local ok, frame = pcall(CreateFrame, frameType, name, parent, t)
    if ok and frame then
      Style.report[t] = "ok"
      return frame, t
    end
    Style.report[t] = "fehlt"
  end
  return CreateFrame(frameType, name, parent, fallbackTemplate), nil
end

function Style.HasAtlas(atlas)
  if Style.report["atlas:" .. atlas] then
    return Style.report["atlas:" .. atlas] == "ok"
  end
  local ok = false
  if C_Texture and type(C_Texture.GetAtlasInfo) == "function" then
    local good, info = pcall(C_Texture.GetAtlasInfo, atlas)
    ok = good and info ~= nil
  end
  Style.report["atlas:" .. atlas] = ok and "ok" or "fehlt"
  return ok
end

-- Setzt eine Atlas-Grafik, wenn vorhanden. Rückgabe true bei Erfolg.
function Style.SetAtlas(texture, atlas)
  if Style.HasAtlas(atlas) and texture.SetAtlas then
    texture:SetAtlas(atlas)
    return true
  end
  return false
end

-- Auktionshaus-Navigation (laut Blizzard_AuctionHouseUI)
Style.NAV_ATLAS = {
  [0] = "auctionhouse-nav-button",
  [1] = "auctionhouse-nav-button-secondary",
  [2] = "auctionhouse-nav-button-tertiary",
  highlight = "auctionhouse-nav-button-highlight",
  select = "auctionhouse-nav-button-select",
}

function Style.HasNavAtlas()
  return Style.HasAtlas(Style.NAV_ATLAS[0]) and Style.HasAtlas(Style.NAV_ATLAS.select)
end

-- Dunkler Einsatz hinter Listen (wie die Liste im Auktionshaus)
function Style.Inset(parent)
  local inset = Style.TryFrame("Frame", nil, parent, { "InsetFrameTemplate" })
  if not Style.report.InsetFrameTemplate or Style.report.InsetFrameTemplate ~= "ok" then
    local bg = inset:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(0.06, 0.06, 0.06, 0.9)
  end
  local level = parent:GetFrameLevel()
  if type(level) == "number" then
    inset:SetFrameLevel(math.max(0, level))
  end
  return inset
end

-- Senkrechte Scrollleiste (klassische UIPanelScrollBarTemplate) für eine Liste mit Versatz.
-- onChange(offset) wird beim Ziehen aufgerufen. Rückgabe: Leiste oder nil.
function Style.ScrollBar(parent, onChange)
  local ok, bar = pcall(CreateFrame, "Slider", nil, parent, "UIPanelScrollBarTemplate")
  if not ok or not bar then
    Style.report.UIPanelScrollBarTemplate = "fehlt"
    return nil
  end
  Style.report.UIPanelScrollBarTemplate = "ok"
  bar:SetMinMaxValues(0, 0)
  bar:SetValueStep(1)
  if bar.SetObeyStepOnDrag then
    bar:SetObeyStepOnDrag(true)
  end
  bar:SetValue(0)
  bar:SetScript("OnValueChanged", function(self, value)
    if self.updating then return end
    onChange(math.floor(value + 0.5))
  end)
  function bar:Update(offset, maxOffset)
    self.updating = true
    self:SetMinMaxValues(0, math.max(0, maxOffset))
    self:SetValue(offset)
    self.updating = false
    if maxOffset > 0 then self:Show() else self:Hide() end
  end
  return bar
end

function Style.DebugReport()
  GH.Print("== UI-Vorlagen ==")
  -- Atlas-Grafiken einmal prüfen, damit sie im Bericht stehen
  for _, a in pairs(Style.NAV_ATLAS) do
    Style.HasAtlas(a)
  end
  local names = {}
  for k in pairs(Style.report) do names[#names + 1] = k end
  table.sort(names)
  for _, k in ipairs(names) do
    GH.Print("%s: %s", k, Style.report[k])
  end
end
