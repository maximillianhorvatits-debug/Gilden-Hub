-- Minimap-Button über LibDataBroker-1.1 und LibDBIcon-1.0.
local ADDON_NAME, GH = ...
local L = GH.L

local Minimap = {}
GH.Minimap = Minimap

local ICON = "Interface\\Icons\\INV_Misc_Book_09"

function Minimap.Init()
  local LDB = LibStub("LibDataBroker-1.1", true)
  local DBIcon = LibStub("LibDBIcon-1.0", true)
  if not (LDB and DBIcon and GH.db) then
    return
  end

  local dataObject = LDB:NewDataObject(ADDON_NAME, {
    type = "launcher",
    text = L.ADDON_TITLE,
    icon = ICON,
    OnClick = function(_, button)
      if button == "LeftButton" then
        GH.UI.Toggle()
      end
    end,
    OnTooltipShow = function(tooltip)
      tooltip:AddLine(L.ADDON_TITLE)
      tooltip:AddLine(L.TOOLTIP_LEFTCLICK, 1, 1, 1)
    end,
  })

  DBIcon:Register(ADDON_NAME, dataObject, GH.db.config.minimap)
  Minimap.icon = DBIcon
end

function Minimap.Toggle()
  if not (Minimap.icon and GH.db) then
    return
  end
  local cfg = GH.db.config.minimap
  cfg.hide = not cfg.hide
  if cfg.hide then
    Minimap.icon:Hide(ADDON_NAME)
    GH.Print(L.MINIMAP_HIDDEN)
  else
    Minimap.icon:Show(ADDON_NAME)
    GH.Print(L.MINIMAP_SHOWN)
  end
end
