-- SavedVariables GildenHubDB: Standardwerte und Migrationen.
-- Ohne WoW-API, wird lokal mit busted getestet.
local _, GH = ...
GH = GH or {}
GH.Model = GH.Model or {}

local Store = {}
GH.Model.Store = Store

Store.DB_VERSION = 1

local function defaults()
  return {
    dbVersion = Store.DB_VERSION,
    config = {
      officerRankIndex = 2,
      language = "auto",
      minimap = { hide = false },
      window = {},
    },
    chars = {},
    orders = {},
  }
end

-- Fehlende Felder aus src in dst ergänzen, vorhandene Werte nie überschreiben.
local function fillMissing(dst, src)
  for k, v in pairs(src) do
    if dst[k] == nil then
      if type(v) == "table" then
        dst[k] = {}
        fillMissing(dst[k], v)
      else
        dst[k] = v
      end
    elseif type(dst[k]) == "table" and type(v) == "table" then
      fillMissing(dst[k], v)
    end
  end
end

-- migrations[n] hebt eine DB von Version n-1 auf n.
-- Version 1 ist die erste; ältere Stände (ohne dbVersion) werden als 0 behandelt.
Store.migrations = {
  [1] = function(db)
    -- Bisher nichts zu tun: Version 0 hatte noch keine Daten.
    return db
  end,
}

-- Nimmt den geladenen SavedVariables-Wert (kann nil sein) und
-- gibt eine vollständige, migrierte DB zurück.
function Store.Init(db)
  if type(db) ~= "table" then
    db = {}
  end
  local version = tonumber(db.dbVersion) or 0
  if version > Store.DB_VERSION then
    -- Daten aus einer neueren Addon-Version: nicht verwerfen, nur ergänzen.
    fillMissing(db, defaults())
    return db, "newer"
  end
  for v = version + 1, Store.DB_VERSION do
    local migrate = Store.migrations[v]
    if migrate then
      db = migrate(db) or db
    end
    db.dbVersion = v
  end
  fillMissing(db, defaults())
  return db
end

return Store
