-- GildenHub – Model/Store.lua
-- Datenspeicher über der SavedVariable GildenHubDB. Reine Logik, kein WoW-API-Zugriff:
-- Core.lua übergibt die Tabelle, Zeitstempel kommen als Parameter herein.
--
--   GildenHubDB = GH.Store.Init(GildenHubDB)
--   local store = GH.Store.New(GildenHubDB)

local _, GH = ...
GH = GH or {}

local Store = {}
Store.__index = Store
GH.Store = Store
GH.Model = GH.Model or {}
GH.Model.Store = Store -- Alias für ältere Aufrufer (M0)

Store.DB_VERSION = 1

-- Teil-Scan-Schutz: Ein Rezept-Scan, der weniger als diesen Anteil der bereits
-- gespeicherten Rezepte liefert, wird abgelehnt (SPEC F3). Kleine Abweichungen
-- (z. B. 1 Rezept weniger) sind erlaubt, weil der Anteil darüber liegt.
Store.PARTIAL_SCAN_RATIO = 0.8

local function normalize(name)
  return GH.NormalizeName(name)
end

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
    recipeCatalog = {},
    account = { chars = {} }, -- eigene Charaktere dieses Accounts (SavedVariables sind accountweit)
    events = {},
    signups = {},
    guildBank = { tabs = {} },
  }
end

-- Fehlende Felder aus den Standardwerten ergänzen, ohne vorhandene zu überschreiben.
local function fillDefaults(target, source)
  for k, v in pairs(source) do
    if target[k] == nil then
      if type(v) == "table" then
        target[k] = {}
        fillDefaults(target[k], v)
      else
        target[k] = v
      end
    elseif type(v) == "table" and type(target[k]) == "table" then
      fillDefaults(target[k], v)
    end
  end
end

-- Migrationen: Migrations[n] hebt eine DB von Version n-1 auf n und gibt sie
-- zurück (oder nil, dann gilt die übergebene Tabelle). Ältere Stände ohne
-- dbVersion gelten als Version 0. Künftige Schritte hier eintragen statt Daten
-- zu verwerfen.
Store.Migrations = {
  [1] = function(db)
    -- Version 0 hatte noch keine Daten.
    return db
  end,
}
Store.migrations = Store.Migrations -- Alias (M0)

-- Initialisiert/migriert die SavedVariable. Gibt die (ggf. neue) Tabelle zurück,
-- bei Daten einer neueren Addon-Version zusätzlich "newer".
function Store.Init(db)
  if type(db) ~= "table" then
    db = {}
  end
  local version = tonumber(db.dbVersion) or 0
  if version > Store.DB_VERSION then
    -- Neuere DB von einer späteren Addon-Version: nicht verwerfen, nur ergänzen.
    fillDefaults(db, defaults())
    db.dbVersion = version
    return db, "newer"
  end
  for v = version + 1, Store.DB_VERSION do
    local step = Store.Migrations[v]
    if step then
      db = step(db) or db
    end
    db.dbVersion = v
  end
  fillDefaults(db, defaults())
  db.dbVersion = Store.DB_VERSION
  return db
end

function Store.New(db)
  return setmetatable({ db = Store.Init(db) }, Store)
end

-- ---------------------------------------------------------------------------
-- Charaktere
-- ---------------------------------------------------------------------------

function Store:GetChar(name)
  local key = normalize(name)
  return key and self.db.chars[key] or nil
end

-- Legt den Charakter an, falls er fehlt. Gibt Datensatz und Schlüssel zurück.
function Store:EnsureChar(name)
  local key = normalize(name)
  if not key then
    return nil
  end
  local c = self.db.chars[key]
  if not c then
    c = { professions = {}, dataRev = 0 }
    self.db.chars[key] = c
  end
  c.professions = c.professions or {}
  return c, key
end

local ROSTER_FIELDS = { "class", "level", "rankIndex", "note", "online", "lastSeen" }

-- Übernimmt Rosterdaten (Liste von { name=..., class=..., level=..., ... }).
-- Charaktere, die nicht mehr im Roster sind, werden als ausgetreten markiert,
-- aber nicht gelöscht (ihre Daten können noch in Aufträgen stehen).
function Store:UpdateRoster(entries, now)
  local seen = {}
  for _, e in ipairs(entries or {}) do
    local c, key = self:EnsureChar(e.name)
    if c then
      seen[key] = true
      for _, f in ipairs(ROSTER_FIELDS) do
        if e[f] ~= nil then
          c[f] = e[f]
        end
      end
      if e.online then
        c.lastSeen = now
      end
      c.inGuild = true
    end
  end
  for key, c in pairs(self.db.chars) do
    if not seen[key] then
      c.inGuild = false
      c.online = false
    end
  end
end

-- Alle Charakternamen sortiert (online zuerst, dann alphabetisch).
function Store:CharNames(filter)
  local list = {}
  for key, c in pairs(self.db.chars) do
    if not filter or filter(c, key) then
      list[#list + 1] = key
    end
  end
  local chars = self.db.chars
  table.sort(list, function(a, b)
    local oa, ob = chars[a].online and 1 or 0, chars[b].online and 1 or 0
    if oa ~= ob then
      return oa > ob
    end
    return GH.Names.Less(a, b)
  end)
  return list
end

-- ---------------------------------------------------------------------------
-- Berufe und Rezepte
-- ---------------------------------------------------------------------------

-- Sortierte, duplikatfreie Liste positiver ganzzahliger IDs.
local function cleanIds(ids)
  local set, out = {}, {}
  for _, id in ipairs(ids or {}) do
    id = tonumber(id)
    if id and id > 0 and id == math.floor(id) and not set[id] then
      set[id] = true
      out[#out + 1] = id
    end
  end
  table.sort(out)
  return out
end
Store.CleanIds = cleanIds

local function sameList(a, b)
  if #a ~= #b then
    return false
  end
  for i = 1, #a do
    if a[i] ~= b[i] then
      return false
    end
  end
  return true
end

-- Ergebnis eines eigenen Scans speichern.
-- scan = { skill=, max=, skillLine=, recipes={ids} } ; recipes=nil heißt "Rezepte nicht gescannt"
-- (z. B. Login ohne geöffnetes Berufsfenster) – dann bleiben die alten erhalten.
-- opts.force = true umgeht den Teil-Scan-Schutz (z. B. nach Verlernen eines Berufs).
-- Rückgabe: changed (bool), reason ("partial" wenn abgelehnt)
function Store:SetOwnProfession(charName, profName, scan, opts)
  opts = opts or {}
  if type(profName) ~= "string" or profName == "" or type(scan) ~= "table" then
    return false, "invalid"
  end
  local c = self:EnsureChar(charName)
  if not c then
    return false, "invalid"
  end
  local p = c.professions[profName]
  local isNew = p == nil
  if isNew then
    p = { skill = 0, max = 0, recipes = {}, rev = 0 }
  end

  local newRecipes
  if scan.recipes ~= nil then
    newRecipes = cleanIds(scan.recipes)
    local old = #p.recipes
    if not opts.force and old > 0 and #newRecipes < old * Store.PARTIAL_SCAN_RATIO then
      return false, "partial"
    end
  end

  local changed = isNew
  if scan.skill ~= nil and scan.skill ~= p.skill then
    p.skill = scan.skill
    changed = true
  end
  if scan.max ~= nil and scan.max ~= p.max then
    p.max = scan.max
    changed = true
  end
  if scan.skillLine ~= nil and scan.skillLine ~= p.skillLine then
    p.skillLine = scan.skillLine -- TradeSkillLineID, sprachunabhängig
    changed = true
  end
  if newRecipes and not sameList(newRecipes, p.recipes) then
    p.recipes = newRecipes
    changed = true
  end
  if changed then
    c.professions[profName] = p
    p.rev = (p.rev or 0) + 1
    c.dataRev = (c.dataRev or 0) + 1
  end
  return changed
end

-- Eigenen Beruf entfernen (verlernt). Erhöht dataRev, damit andere es mitbekommen.
function Store:RemoveOwnProfession(charName, profName)
  local c = self:GetChar(charName)
  if c and c.professions[profName] then
    c.professions[profName] = nil
    c.dataRev = (c.dataRev or 0) + 1
    return true
  end
  return false
end

-- Berufsdaten eines anderen Spielers aus dem Sync übernehmen.
-- Der Charakter selbst ist maßgeblich (SPEC F5): übernommen wird nur, wenn
-- die empfangene rev höher ist. Rückgabe: true wenn übernommen.
function Store:ApplyRemoteProfession(charName, profName, data)
  if type(profName) ~= "string" or profName == "" or type(data) ~= "table" then
    return false
  end
  local rev = tonumber(data.rev)
  if not rev then
    return false
  end
  local c = self:EnsureChar(charName)
  if not c then
    return false
  end
  local p = c.professions[profName]
  if p and (p.rev or 0) >= rev then
    return false
  end
  c.professions[profName] = {
    skill = tonumber(data.skill) or 0,
    max = tonumber(data.max) or 0,
    recipes = data.recipes and cleanIds(data.recipes) or (p and p.recipes) or {},
    rev = rev,
  }
  c.hasAddon = true
  return true
end

-- Wer kann Rezept X? Liefert Namen, online zuerst.
function Store:WhoKnows(recipeId)
  return self:CharNames(function(c)
    for _, p in pairs(c.professions or {}) do
      for _, id in ipairs(p.recipes or {}) do
        if id == recipeId then
          return true
        end
      end
    end
    return false
  end)
end

function Store:Knows(charName, recipeId)
  local c = self:GetChar(charName)
  if not c then
    return false
  end
  for _, p in pairs(c.professions or {}) do
    for _, id in ipairs(p.recipes or {}) do
      if id == recipeId then
        return true
      end
    end
  end
  return false
end

-- Gilden-Rezeptkatalog: recipeId -> { Namen, online zuerst }
function Store:BuildCatalog()
  local catalog = {}
  for _, key in ipairs(self:CharNames()) do
    local c = self.db.chars[key]
    local seen = {}
    for _, p in pairs(c.professions or {}) do
      for _, id in ipairs(p.recipes or {}) do
        if not seen[id] then
          seen[id] = true
          local list = catalog[id]
          if not list then
            list = {}
            catalog[id] = list
          end
          list[#list + 1] = key
        end
      end
    end
  end
  return catalog
end

-- Fehlende Rezepte: Referenz-IDs minus alles, was jemand in der Gilde kann.
function Store:MissingRecipes(referenceIds)
  local catalog = self:BuildCatalog()
  local out = {}
  for _, id in ipairs(cleanIds(referenceIds)) do
    if not catalog[id] then
      out[#out + 1] = id
    end
  end
  return out
end

-- ---------------------------------------------------------------------------
-- Synchronisation (M4): ganzer Charakter als Schnappschuss
-- Format (kurze Schlüssel, weil es über Addon-Nachrichten geht):
--   { r = dataRev, f = { [Beruf] = { s = skill, m = max, l = skillLine, r = rev, i = {Rezept-IDs} } } }
-- ---------------------------------------------------------------------------

Store.SYNC_MAX_PROFESSIONS = 20
Store.SYNC_MAX_RECIPES = 3000
Store.SYNC_MAX_WISHES = 300
Store.SYNC_MAX_ALTS = 20

-- Schnappschuss der Berufsdaten eines Charakters oder nil
function Store:CharSnapshot(name)
  local c = self:GetChar(name)
  if not c then
    return nil
  end
  local f = {}
  for profName, p in pairs(c.professions or {}) do
    f[profName] = {
      s = p.skill or 0, m = p.max or 0, l = p.skillLine, r = p.rev or 0,
      i = cleanIds(p.recipes),
    }
  end
  local w = cleanIds(c.wishes)
  local snap = { r = c.dataRev or 0, f = f, w = #w > 0 and w or nil }
  if c.alts and #c.alts > 1 then
    snap.a, snap.mn = c.alts, c.mainName
  end
  return snap
end

-- Prüft einen empfangenen Schnappschuss und gibt eine bereinigte Fassung zurück
-- (oder nil, grund). Daten kommen von anderen Spielern: nichts ungeprüft übernehmen.
function Store.CleanSnapshot(data)
  if type(data) ~= "table" or type(data.f) ~= "table" then
    return nil, "format"
  end
  local rev = tonumber(data.r)
  if not rev or rev < 0 or rev ~= math.floor(rev) then
    return nil, "rev"
  end
  local f, count = {}, 0
  for profName, p in pairs(data.f) do
    if type(profName) ~= "string" or profName == "" or #profName > 60 or type(p) ~= "table" then
      return nil, "profession"
    end
    count = count + 1
    if count > Store.SYNC_MAX_PROFESSIONS then
      return nil, "too many professions"
    end
    if p.i ~= nil and type(p.i) ~= "table" then
      return nil, "recipes"
    end
    local ids = cleanIds(p.i)
    if #ids > Store.SYNC_MAX_RECIPES then
      return nil, "too many recipes"
    end
    f[profName] = {
      s = tonumber(p.s) or 0, m = tonumber(p.m) or 0, l = tonumber(p.l), r = tonumber(p.r) or 0, i = ids,
    }
  end
  -- Wunschliste (Rezept-IDs, optional)
  if data.w ~= nil and type(data.w) ~= "table" then
    return nil, "wishes"
  end
  local w = cleanIds(data.w)
  if #w > Store.SYNC_MAX_WISHES then
    return nil, "too many wishes"
  end
  -- Twinks: Liste der Charaktere desselben Accounts (gilt erst, wenn beide Seiten sich nennen)
  if data.a ~= nil and type(data.a) ~= "table" then
    return nil, "alts"
  end
  local alts, seen = {}, {}
  for _, n in ipairs(data.a or {}) do
    local key = type(n) == "string" and #n <= 60 and normalize(n) or nil
    if key and not seen[key] then
      seen[key] = true
      alts[#alts + 1] = key
    end
  end
  if #alts > Store.SYNC_MAX_ALTS then
    return nil, "too many alts"
  end
  table.sort(alts, function(x, y) return GH.Names.Less(x, y) end)
  local main = type(data.mn) == "string" and normalize(data.mn) or nil
  if main and not seen[main] then
    main = nil
  end
  return { r = rev, f = f, w = w, a = alts, mn = main }
end

-- Schnappschuss eines anderen Spielers übernehmen, wenn er neuer ist (höhere dataRev).
-- Ersetzt die Berufe komplett, so verschwinden auch verlernte Berufe.
-- extra: { version = Addon-Version } (optional). Rückgabe: true wenn übernommen, sonst false, grund
function Store:ApplyRemoteChar(name, data, extra)
  local clean, err = Store.CleanSnapshot(data)
  if not clean then
    return false, err
  end
  local c = self:EnsureChar(name)
  if not c then
    return false, "name"
  end
  if c.hasAddon and (c.dataRev or 0) >= clean.r then
    return false, "old"
  end
  local profs = {}
  for profName, p in pairs(clean.f) do
    profs[profName] = { skill = p.s, max = p.m, skillLine = p.l, rev = p.r, recipes = p.i }
  end
  c.professions = profs
  c.wishes = #clean.w > 0 and clean.w or nil
  c.alts = #clean.a > 1 and clean.a or nil
  c.mainName = c.alts and clean.mn or nil
  c.dataRev = clean.r
  c.hasAddon = true
  if extra and type(extra.version) == "string" then
    c.addonVersion = extra.version:sub(1, 20)
  end
  return true
end

-- Berufsnamen auf die eigene Sprache bringen: names = { [SkillLine] = lokaler Name }.
-- Berufe ohne Skill-Line bleiben wie sie sind. Gibt es den Zielnamen schon, gewinnt die höhere rev.
-- Rückgabe: Anzahl umbenannter Berufe
function Store:LocalizeProfessions(names, onlyChar)
  local renamed = 0
  for key, c in pairs(self.db.chars) do
    if not onlyChar or key == onlyChar then
      local profs = c.professions or {}
      local moves = {}
      for name, p in pairs(profs) do
        local target = type(p) == "table" and p.skillLine and names[p.skillLine]
        if target and target ~= name then
          moves[#moves + 1] = { from = name, to = target }
        end
      end
      for _, m in ipairs(moves) do
        local p, existing = profs[m.from], profs[m.to]
        profs[m.from] = nil
        if not existing or (existing.rev or 0) < (p.rev or 0) then
          profs[m.to] = p
        end
        renamed = renamed + 1
      end
    end
  end
  return renamed
end

-- Datenstände aller Charaktere mit Addon-Daten: { [Name] = dataRev }
function Store:KnownRevs()
  local out = {}
  for key, c in pairs(self.db.chars) do
    if c.hasAddon then
      out[key] = c.dataRev or 0
    end
  end
  return out
end

-- Eigene dataRev über einen fremden Stand heben (z. B. nach gelöschten SavedVariables
-- kennen andere noch eine höhere Nummer). Rückgabe: neue dataRev
function Store:BumpOwnRev(name, atLeast)
  local c = self:EnsureChar(name)
  if not c then
    return nil
  end
  if (c.dataRev or 0) <= atLeast then
    c.dataRev = atLeast + 1
  end
  return c.dataRev
end

----------------------------------------------------------------------
-- Twinks: SavedVariables gelten für den ganzen Account, darum kennt das Addon alle eigenen
-- Charaktere sicher. Andere Spieler gelten als verknüpft, wenn sich beide Charaktere
-- gegenseitig in ihrer Liste nennen.
----------------------------------------------------------------------

-- Eigener Charakter hat sich eingeloggt. Rückgabe: true, wenn sich die Liste geändert hat
function Store:RegisterOwnChar(name)
  local key = normalize(name)
  if not key then
    return false
  end
  local acc = self.db.account
  local changed = not acc.chars[key]
  acc.chars[key] = true
  if not acc.main or not acc.chars[acc.main] then
    acc.main = key
    changed = true
  end
  return self:RefreshOwnAlts() or changed
end

function Store:SetMain(name)
  local key = normalize(name)
  if not key or not self.db.account.chars[key] then
    return false
  end
  self.db.account.main = key
  self:RefreshOwnAlts()
  return true
end

-- Eigene Charaktere in der Gilde (nur die werden geteilt), sortiert
function Store:OwnChars()
  local list = {}
  for key in pairs(self.db.account.chars) do
    local c = self.db.chars[key]
    if c and c.inGuild ~= false then
      list[#list + 1] = key
    end
  end
  table.sort(list, function(x, y) return GH.Names.Less(x, y) end)
  return list
end

function Store:IsOwnChar(name)
  local key = normalize(name)
  return key ~= nil and self.db.account.chars[key] == true
end

-- Twink-Liste und Hauptcharakter in die eigenen Datensätze schreiben (dataRev nur bei Änderung)
function Store:RefreshOwnAlts()
  local list = self:OwnChars()
  local main = self.db.account.main
  local changed = false
  for _, key in ipairs(list) do
    local c = self.db.chars[key]
    local alts = #list > 1 and list or nil
    local mn = alts and main or nil
    if not sameList(c.alts or {}, alts or {}) or c.mainName ~= mn then
      c.alts = alts and { unpack(alts) } or nil
      c.mainName = mn
      c.dataRev = (c.dataRev or 0) + 1
      changed = true
    end
  end
  return changed
end

-- Alle Charaktere derselben Person (mit name selbst), gegenseitig bestätigt
function Store:LinkedChars(name)
  local key = normalize(name)
  if not key then
    return {}
  end
  if self.db.account.chars[key] then
    return self:OwnChars()
  end
  local c = self.db.chars[key]
  local out = { key }
  for _, other in ipairs(c and c.alts or {}) do
    if other ~= key then
      local o = self.db.chars[other]
      local confirmed = false
      for _, back in ipairs(o and o.alts or {}) do
        if back == key then confirmed = true end
      end
      if confirmed then out[#out + 1] = other end
    end
  end
  table.sort(out, function(x, y) return GH.Names.Less(x, y) end)
  return out
end

-- Hauptcharakter der Person (sonst der Charakter selbst)
function Store:MainOf(name)
  local key = normalize(name)
  if not key then
    return nil
  end
  if self.db.account.chars[key] then
    return self.db.account.main or key
  end
  local c = self.db.chars[key]
  local main = c and c.mainName
  if main then
    for _, k in ipairs(self:LinkedChars(key)) do
      if k == main then return main end
    end
  end
  return key
end

----------------------------------------------------------------------
-- Rezept-Wunschliste: jeder Charakter pflegt seine eigene, sie reist im Schnappschuss mit
----------------------------------------------------------------------

function Store:IsWished(name, recipeId)
  local c = self:GetChar(name)
  for _, id in ipairs(c and c.wishes or {}) do
    if id == recipeId then
      return true
    end
  end
  return false
end

-- Wunsch an/aus. Erhöht dataRev, damit die Gilde es mitbekommt. Rückgabe: jetzt gewünscht?
function Store:ToggleWish(name, recipeId)
  local c = self:EnsureChar(name)
  if not c or type(recipeId) ~= "number" then
    return nil
  end
  local list, found = {}, false
  for _, id in ipairs(c.wishes or {}) do
    if id == recipeId then
      found = true
    else
      list[#list + 1] = id
    end
  end
  if not found then
    if #list >= Store.SYNC_MAX_WISHES then
      return nil
    end
    list[#list + 1] = recipeId
  end
  list = cleanIds(list)
  c.wishes = #list > 0 and list or nil
  c.dataRev = (c.dataRev or 0) + 1
  return not found
end

-- Wer (in der Gilde) wünscht sich dieses Rezept? Liste von Namen, online zuerst
function Store:WishedBy(recipeId)
  local out = {}
  for _, key in ipairs(self:CharNames(function(c) return c.inGuild ~= false end)) do
    if self:IsWished(key, recipeId) then
      out[#out + 1] = key
    end
  end
  return out
end

-- Alle Wünsche der Gilde: { [Rezept-ID] = Anzahl }
function Store:WishCounts()
  local out = {}
  for _, c in pairs(self.db.chars) do
    if c.inGuild ~= false then
      for _, id in ipairs(c.wishes or {}) do
        out[id] = (out[id] or 0) + 1
      end
    end
  end
  return out
end

return Store
