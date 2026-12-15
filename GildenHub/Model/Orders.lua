-- GildenHub – Model/Orders.lua
-- Aufträge: Datensatz, Statusmaschine, Rechte, Konfliktregel. Reine Logik.
--
-- Status (strikt linear): OFFEN -> ANGENOMMEN -> HERGESTELLT -> UEBERGEBEN
-- Seitenende: ABGEBROCHEN. Statuswerte sind ASCII (UEBERGEBEN statt ÜBERGEBEN),
-- damit SavedVariables und Addon-Nachrichten keine Umlaute transportieren müssen.
-- Die Anzeige übersetzt über die Locale-Tabellen.
--
-- "ctx" beschreibt den Handelnden:
--   ctx = { actor = "Vorname Nachname", now = 1765000000,
--           isOfficer = bool, knowsRecipe = function(actor, recipeId) -> bool }

local _, GH = ...
GH = GH or {}

local Orders = {}
GH.Orders = Orders

local S = {
  OPEN = "OFFEN",
  ACCEPTED = "ANGENOMMEN",
  CRAFTED = "HERGESTELLT",
  DELIVERED = "UEBERGEBEN",
  CANCELLED = "ABGEBROCHEN",
}
Orders.Status = S

local ORDER_OF = { OFFEN = 1, ANGENOMMEN = 2, HERGESTELLT = 3, UEBERGEBEN = 4, ABGEBROCHEN = 5 }
Orders.StatusOrder = ORDER_OF

Orders.MAX_NOTE = 120
Orders.MAX_QUANTITY = 1000

local function N(name)
  return GH.NormalizeName(name)
end

local function same(a, b)
  return GH.Names.Equal(a, b)
end

function Orders.IsFinal(status)
  return status == S.DELIVERED or status == S.CANCELLED
end

-- Eindeutige ID "Besteller#Zähler". counter wird vom Aufrufer verwaltet
-- (z. B. in GildenHubDB.chars[ich].orderCounter).
function Orders.MakeId(requester, counter)
  local r = N(requester)
  if not r or type(counter) ~= "number" then
    return nil
  end
  return r .. "#" .. counter
end

local function cleanNote(note)
  if type(note) ~= "string" then
    return ""
  end
  note = note:gsub("[%c]", " ")
  if #note > Orders.MAX_NOTE then
    note = note:sub(1, Orders.MAX_NOTE)
    -- abgeschnittenes UTF-8-Zeichen am Ende entfernen
    note = note:gsub("[\192-\255][\128-\191]*$", "")
  end
  return note
end

local function validQuantity(q)
  return type(q) == "number" and q >= 1 and q <= Orders.MAX_QUANTITY and q == math.floor(q)
end

-- Neuen Auftrag anlegen. fields: requester, crafter (optional), recipeId, itemId,
-- quantity, materials ("customer"|"crafter"), note. Rückgabe: order oder nil, fehler
function Orders.Create(fields, id, now)
  if type(fields) ~= "table" then
    return nil, "invalid"
  end
  local requester = N(fields.requester)
  if not requester then
    return nil, "requester"
  end
  if type(id) ~= "string" or id == "" then
    return nil, "id"
  end
  if not fields.recipeId and not fields.itemId then
    return nil, "recipe"
  end
  local quantity = fields.quantity or 1
  if not validQuantity(quantity) then
    return nil, "quantity"
  end
  local materials = fields.materials or "customer"
  if materials ~= "customer" and materials ~= "crafter" then
    return nil, "materials"
  end
  local crafter = N(fields.crafter)
  if crafter and same(crafter, requester) then
    return nil, "self"
  end
  now = now or 0
  return {
    id = id,
    requester = requester,
    crafter = crafter, -- nil = offen für alle Hersteller
    recipeId = fields.recipeId,
    itemId = fields.itemId,
    quantity = quantity,
    materials = materials,
    note = cleanNote(fields.note),
    status = S.OPEN,
    createdAt = now,
    updatedAt = now,
    updatedBy = requester,
    rev = 1,
  }
end

local function touch(order, ctx)
  order.rev = (order.rev or 0) + 1
  order.updatedAt = ctx.now or order.updatedAt
  order.updatedBy = N(ctx.actor)
end

local function copy(order)
  local c = {}
  for k, v in pairs(order) do
    c[k] = v
  end
  return c
end

-- Prüft, ob ctx.actor den Auftrag auf newStatus setzen darf.
-- Rückgabe: true oder false, grund
function Orders.CanTransition(order, newStatus, ctx)
  local actor = ctx and N(ctx.actor)
  if not actor then
    return false, "actor"
  end
  local from = order.status
  if Orders.IsFinal(from) then
    return false, "final"
  end
  local isRequester = same(actor, order.requester)
  local isCrafter = order.crafter ~= nil and same(actor, order.crafter)
  local isOfficer = ctx.isOfficer == true

  if newStatus == S.CANCELLED then
    if isRequester or isOfficer then
      return true
    end
    if isCrafter and (from == S.OPEN or from == S.ACCEPTED) then
      return true
    end
    return false, "permission"
  end

  if newStatus == S.ACCEPTED then
    if from ~= S.OPEN then
      return false, "order"
    end
    if isRequester then
      return false, "self"
    end
    if order.crafter ~= nil and not isCrafter then
      return false, "permission"
    end
    if order.recipeId and ctx.knowsRecipe and not ctx.knowsRecipe(actor, order.recipeId) then
      return false, "recipe"
    end
    return true
  end

  if newStatus == S.CRAFTED then
    if from ~= S.ACCEPTED then
      return false, "order"
    end
    if not isCrafter then
      return false, "permission"
    end
    return true
  end

  if newStatus == S.DELIVERED then
    if from ~= S.CRAFTED then
      return false, "order"
    end
    if not isRequester then
      return false, "permission"
    end
    return true
  end

  return false, "status"
end

-- Führt den Statuswechsel aus. Gibt eine NEUE Tabelle zurück (Original bleibt
-- unverändert), oder nil, grund.
function Orders.Transition(order, newStatus, ctx)
  local ok, why = Orders.CanTransition(order, newStatus, ctx)
  if not ok then
    return nil, why
  end
  local o = copy(order)
  if newStatus == S.ACCEPTED and o.crafter == nil then
    o.crafter = N(ctx.actor) -- offener Auftrag: wer annimmt, wird Hersteller
  end
  o.status = newStatus
  touch(o, ctx)
  return o
end

-- Nächster Schritt für den Button "Status weiterschalten" aus Sicht von ctx.actor.
function Orders.NextStatusFor(order, ctx)
  local nextOf = { OFFEN = S.ACCEPTED, ANGENOMMEN = S.CRAFTED, HERGESTELLT = S.DELIVERED }
  local nxt = nextOf[order.status]
  if nxt and Orders.CanTransition(order, nxt, ctx) then
    return nxt
  end
  return nil
end

local EDITABLE = { crafter = true, recipeId = true, itemId = true, quantity = true, materials = true, note = true }

-- Besteller bearbeitet seinen Auftrag, solange er OFFEN ist.
function Orders.Edit(order, changes, ctx)
  local actor = ctx and N(ctx.actor)
  if not actor or not same(actor, order.requester) then
    return nil, "permission"
  end
  if order.status ~= S.OPEN then
    return nil, "status"
  end
  local o = copy(order)
  for k, v in pairs(changes or {}) do
    if not EDITABLE[k] then
      return nil, "field"
    end
    if k == "quantity" and not validQuantity(v) then
      return nil, "quantity"
    end
    if k == "materials" and v ~= "customer" and v ~= "crafter" then
      return nil, "materials"
    end
    if k == "note" then
      v = cleanNote(v)
    end
    if k == "crafter" then
      if v == false or v == "" then
        v = nil
      else
        v = N(v)
        if v and same(v, o.requester) then
          return nil, "self"
        end
      end
    end
    o[k] = v
  end
  touch(o, ctx)
  return o
end

-- Offizier weist neu zu (newCrafter nil = offen für alle). Ein bereits
-- angenommener Auftrag fällt dabei auf OFFEN zurück, damit der neue Hersteller
-- ihn bewusst annimmt.
function Orders.Reassign(order, newCrafter, ctx)
  if not (ctx and ctx.isOfficer) then
    return nil, "permission"
  end
  if order.status ~= S.OPEN and order.status ~= S.ACCEPTED then
    return nil, "status"
  end
  local crafter = N(newCrafter)
  if crafter and same(crafter, order.requester) then
    return nil, "self"
  end
  local o = copy(order)
  o.crafter = crafter
  o.status = S.OPEN
  touch(o, ctx)
  return o
end

-- Konfliktregel (SPEC F5): höhere rev gewinnt; bei Gleichstand der spätere
-- updatedAt; dann der alphabetisch kleinere Name in updatedBy.
-- Gibt true zurück, wenn b gegenüber a gewinnt.
function Orders.Wins(b, a)
  if a == nil then
    return b ~= nil
  end
  if b == nil then
    return false
  end
  local ra, rb = a.rev or 0, b.rev or 0
  if ra ~= rb then
    return rb > ra
  end
  local ta, tb = a.updatedAt or 0, b.updatedAt or 0
  if ta ~= tb then
    return tb > ta
  end
  return GH.Names.Less(b.updatedBy, a.updatedBy)
end

-- Plausibilitätsprüfung eines empfangenen Auftrags, bevor er gemergt wird.
-- isOfficer(name) ist optional. Prüft Form und ob der letzte Bearbeiter
-- überhaupt beteiligt sein darf.
function Orders.ValidateRemote(o, isOfficer)
  if type(o) ~= "table" then
    return false, "type"
  end
  if type(o.id) ~= "string" or not N(o.requester) then
    return false, "id"
  end
  if not ORDER_OF[o.status] then
    return false, "status"
  end
  if type(o.rev) ~= "number" or o.rev < 1 then
    return false, "rev"
  end
  if not validQuantity(o.quantity) then
    return false, "quantity"
  end
  if o.materials ~= "customer" and o.materials ~= "crafter" then
    return false, "materials"
  end
  -- Die ID beginnt mit dem Besteller: niemand kann Aufträge im Namen anderer anlegen.
  local prefix = o.id:match("^(.*)#%d+$")
  if not prefix or not same(prefix, o.requester) then
    return false, "id"
  end
  local by = o.updatedBy
  if by ~= nil then
    local involved = same(by, o.requester) or (o.crafter ~= nil and same(by, o.crafter))
    if not involved and not (isOfficer and isOfficer(by)) then
      return false, "author"
    end
  end
  return true
end

-- Empfangenen Auftrag in die Auftragstabelle einpflegen.
-- Rückgabe: true, wenn übernommen.
function Orders.Merge(orders, incoming, isOfficer)
  local ok = Orders.ValidateRemote(incoming, isOfficer)
  if not ok then
    return false
  end
  local current = orders[incoming.id]
  if Orders.Wins(incoming, current) then
    orders[incoming.id] = copy(incoming)
    return true
  end
  return false
end

-- Hilfen für die Ansichten -------------------------------------------------

local function sortedIds(orders, pred)
  local list = {}
  for id, o in pairs(orders) do
    if pred(o) then
      list[#list + 1] = id
    end
  end
  table.sort(list, function(a, b)
    local oa, ob = orders[a], orders[b]
    if (oa.createdAt or 0) ~= (ob.createdAt or 0) then
      return (oa.createdAt or 0) < (ob.createdAt or 0)
    end
    return a < b
  end)
  return list
end

-- "Meine Herstellungsaufträge": nicht abgeschlossen, ich bin Hersteller,
-- gruppiert nach Besteller -> { { requester=, ids={...} }, ... }
function Orders.CraftingFor(orders, me)
  local ids = sortedIds(orders, function(o)
    return not Orders.IsFinal(o.status) and o.crafter ~= nil and same(o.crafter, me)
  end)
  local groups, byReq = {}, {}
  for _, id in ipairs(ids) do
    local r = orders[id].requester
    local g = byReq[r]
    if not g then
      g = { requester = r, ids = {} }
      byReq[r] = g
      groups[#groups + 1] = g
    end
    g.ids[#g.ids + 1] = id
  end
  table.sort(groups, function(a, b)
    return GH.Names.Less(a.requester, b.requester)
  end)
  return groups
end

-- "Meine Bestellungen"
function Orders.RequestedBy(orders, me)
  return sortedIds(orders, function(o)
    return same(o.requester, me)
  end)
end

-- "Offene Aufträge": ohne festen Hersteller, nicht meine, Rezept bekannt.
function Orders.OpenFor(orders, me, knowsRecipe)
  return sortedIds(orders, function(o)
    return o.status == S.OPEN and o.crafter == nil and not same(o.requester, me)
      and (not o.recipeId or not knowsRecipe or knowsRecipe(me, o.recipeId))
  end)
end

return Orders
