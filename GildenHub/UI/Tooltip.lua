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

-- Wunschliste: Rezept-Gegenstände („Muster: X“, „Pattern: X“) mit gewünschten Rezepten abgleichen.
-- Der Name hinter dem Doppelpunkt wird mit Rezept- und Gegenstandsnamen der Wünsche verglichen.
local wishCache, wishCacheTime = nil, 0
local WISH_CACHE_SECONDS = 30 -- Gegenstandsnamen laden nach, darum nicht ewig merken

function Tooltip.Invalidate()
  wishCache = nil
end

local function wishIndex()
  local t = type(GetTime) == "function" and GetTime() or 0
  if wishCache and t - wishCacheTime < WISH_CACHE_SECONDS then
    return wishCache
  end
  wishCacheTime = t
  wishCache = {}
  local info = GH.db and GH.db.recipeInfo or {}
  local nameOf = GH.UI.panels.recipes and GH.UI.panels.recipes.NameOf
  local ref = GH.Reference and GH.Reference.Merge() or {}
  for id in pairs(GH.store:WishCounts()) do
    local names = { GH.Catalog.RecipeName(id, info, nameOf) }
    for _, set in pairs(ref) do
      local e = set[id]
      if type(e) == "table" and e.item then
        names[#names + 1] = GH.Items.Get(e.item).name
      end
    end
    for _, n in ipairs(names) do
      if n and not n:match("^#") then
        wishCache[string.lower(n)] = id
      end
    end
  end
  return wishCache
end

-- Rezept-ID zu einem Rezept-Gegenstand, falls jemand es sich wünscht (sonst nil)
function Tooltip.WishedRecipeFor(itemId)
  if not (itemId and GH.store and C_Item and type(C_Item.GetItemInfoInstant) == "function") then
    return nil
  end
  local classID = select(6, C_Item.GetItemInfoInstant(itemId))
  if classID ~= 9 then -- 9 = Rezept (Enum.ItemClass.Recipe)
    return nil
  end
  local name = GH.Items.Get(itemId).name
  local rest = name and name:match("^[^:]+:%s*(.+)$")
  return rest and wishIndex()[string.lower(rest)] or nil
end

function Tooltip.WishLineFor(itemId)
  local id = Tooltip.WishedRecipeFor(itemId)
  if not id then
    return nil
  end
  return L.TOOLTIP_WISHED_BY .. " " .. GH.UI.Widgets.NameList(GH.store:WishedBy(id), GH.db.chars, 6)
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
    local inBank = data and data.id and GH.BankService and GH.BankService.Count(data.id) or 0
    if inBank > 0 then
      tooltip:AddLine(string.format(L.TOOLTIP_BANK, inBank), 0.6, 0.8, 0.6)
    end
    local wish = Tooltip.WishLineFor(data and data.id)
    if wish then
      tooltip:AddLine(wish, 0.4, 0.8, 1, true)
    end
  end)
  Tooltip.mode = "TooltipDataProcessor"
end
