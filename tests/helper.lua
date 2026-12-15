-- Lädt Model-Dateien so, wie WoW sie lädt: jede Datei bekommt (addonName, namespace).
local helper = {}

local ORDER = { "Names", "Store", "Orders", "Protocol" }

function helper.load()
  local GH = {}
  for _, name in ipairs(ORDER) do
    local chunk = assert(loadfile("GildenHub/Model/" .. name .. ".lua"))
    chunk("GildenHub", GH)
  end
  return GH
end

return helper
