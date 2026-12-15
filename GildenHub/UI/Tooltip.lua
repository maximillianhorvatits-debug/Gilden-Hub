-- Item-Tooltip: "Herstellbar von: A, B, C".
-- TooltipDataProcessor.AddTooltipPostCall(tooltipType, func) laut warcraft.wiki.gg/wiki/Tooltip_API;
-- per Feature-Detection, damit ein fehlendes API keinen Fehler auslöst.
local _, GH = ...
local L = GH.L

local Tooltip = {}
GH.Tooltip = Tooltip

local cache = { version = -1 }

local function index()
  local v = GH.Professions and GH.Professions.cacheVersion or 0
  if cache.version ~= v or not cache.items then
    cache.items = GH.Catalog.ItemIndex(GH.db and GH.db.recipeInfo)
    cache.version = v
  end
  return cache.items
end

-- Liefert die Zeile für den Tooltip oder nil
function Tooltip.LineFor(itemId)
  if not (itemId and GH.store) then
    return nil
  end
  local names = GH.Catalog.CraftersForItem(GH.store, index(), itemId)
  if #names == 0 then
    return nil
  end
  return L.TOOLTIP_CRAFTABLE_BY .. " " .. GH.UI.Widgets.NameList(names, GH.db.chars, 6)
end

function Tooltip.Init()
  if not (TooltipDataProcessor and type(TooltipDataProcessor.AddTooltipPostCall) == "function"
      and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item) then
    Tooltip.mode = "none"
    return
  end
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
    if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then
      return
    end
    local owner = tooltip.GetOwner and tooltip:GetOwner()
    if owner and owner.ghSkipCraftableLine then
      return
    end
    local line = Tooltip.LineFor(data and data.id)
    if line then
      tooltip:AddLine(line, 1, 0.82, 0, true)
    end
  end)
  Tooltip.mode = "TooltipDataProcessor"
end
