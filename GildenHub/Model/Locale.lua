-- Sprachauswahl ohne WoW-API. Wird lokal mit busted getestet.
local _, GH = ...
GH = GH or {}
GH.Model = GH.Model or {}

local Locale = {}
GH.Model.Locale = Locale

-- Liefert den Sprachcode, der tatsächlich benutzt wird.
-- setting: "auto", "deDE" oder "enUS"; clientLocale: Rückgabe von GetLocale().
function Locale.Resolve(setting, clientLocale)
  if setting == "deDE" or setting == "enUS" then
    return setting
  end
  if clientLocale == "deDE" then
    return "deDE"
  end
  return "enUS"
end

-- Baut eine Tabelle L, deren Werte immer zur aktuellen Sprache passen.
-- Reihenfolge: gewählte Sprache, dann enUS, dann der Schlüssel selbst.
function Locale.NewProxy(locales, getLang)
  return setmetatable({}, {
    __index = function(_, key)
      local active = locales[getLang()]
      local value = active and active[key]
      if value == nil and locales.enUS then
        value = locales.enUS[key]
      end
      if value == nil then
        value = key
      end
      return value
    end,
    __newindex = function()
      error("GildenHub: L ist schreibgeschützt", 2)
    end,
  })
end

return Locale
