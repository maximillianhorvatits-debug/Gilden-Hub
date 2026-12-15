-- GildenHub – Net/Orders.lua
-- Auftragsdienst: verbindet Model/Orders.lua (Statusmaschine, Rechte) mit der DB, dem Sync
-- und der Oberfläche. Jede eigene Änderung wird sofort an die Gilde gesendet.
local _, GH = ...
local L = GH.L

local Service = {}
GH.OrderService = Service

local O = GH.Orders

local function now()
  return type(GetServerTime) == "function" and GetServerTime() or time()
end

local function orders()
  GH.db.orders = GH.db.orders or {}
  return GH.db.orders
end

function Service.Me()
  local me = GH.Professions and GH.Professions.OwnName()
  return me and GH.NormalizeName(me) or nil
end

-- Alle eigenen Charaktere (Twinks dieses Accounts in der Gilde), der aktuelle zuerst
function Service.MyChars()
  local me = Service.Me()
  local out = { me }
  for _, n in ipairs(GH.store and GH.store:OwnChars() or {}) do
    if n ~= me then out[#out + 1] = n end
  end
  return out
end

function Service.IsMine(name)
  if not name then
    return false
  end
  for _, n in ipairs(Service.MyChars()) do
    if GH.Names.Equal(n, name) then return true end
  end
  return false
end

-- Offizier = Gildenrang mit Index <= config.officerRankIndex (0 = Gildenmeister)
function Service.IsOfficer(name)
  local c = GH.store and GH.store:GetChar(name)
  local limit = GH.db and GH.db.config.officerRankIndex or 1
  return c ~= nil and type(c.rankIndex) == "number" and c.rankIndex <= limit
end

function Service.Context()
  local me = Service.Me()
  return {
    actor = me, now = now(), isOfficer = me and Service.IsOfficer(me) or false,
    knowsRecipe = function(actor, recipeId) return GH.store:Knows(actor, recipeId) end,
  }
end

-- Nächste freie Nummer für eigene Aufträge (größte vorhandene + 1, auch nach gelöschten SavedVariables
-- eindeutig, sobald die Gilde die alten Aufträge zurückgeschickt hat)
function Service.NextId(me)
  local max = 0
  local prefix = me .. "#"
  for id in pairs(orders()) do
    if id:sub(1, #prefix) == prefix then
      local n = tonumber(id:sub(#prefix + 1))
      if n and n > max then max = n end
    end
  end
  return O.MakeId(me, max + 1)
end

local function changed(order)
  if GH.Net and GH.Net.engine and type(IsInGuild) == "function" and IsInGuild() then
    GH.Net.engine:SendOrder(order)
  end
  if GH.UI and GH.UI.Refresh then
    GH.UI.Refresh()
  end
end

local function save(order)
  orders()[order.id] = order
  changed(order)
  return order
end

-- fields: recipeId, itemId, quantity, materials, crafter (nil = irgendwer), note
function Service.Create(fields)
  local me = Service.Me()
  if not me then
    return nil, "actor"
  end
  local f = {}
  for k, v in pairs(fields) do f[k] = v end
  f.requester = me
  local o, why = O.Create(f, Service.NextId(me), now())
  if not o then
    return nil, why
  end
  return save(o)
end

function Service.Transition(id, status)
  local o = orders()[id]
  if not o then
    return nil, "unknown"
  end
  local n, why = O.Transition(o, status, Service.Context())
  if not n then
    return nil, why
  end
  return save(n)
end

function Service.Edit(id, changes)
  local o = orders()[id]
  if not o then
    return nil, "unknown"
  end
  local n, why = O.Edit(o, changes, Service.Context())
  if not n then
    return nil, why
  end
  return save(n)
end

function Service.Reassign(id, crafter)
  local o = orders()[id]
  if not o then
    return nil, "unknown"
  end
  local n, why = O.Reassign(o, crafter, Service.Context())
  if not n then
    return nil, why
  end
  return save(n)
end

-- Was darf ich mit diesem Auftrag tun? { next = Status|nil, cancel = bool, edit = bool, reassign = bool }
function Service.Actions(order)
  local ctx = Service.Context()
  local me = ctx.actor
  return {
    next = O.NextStatusFor(order, ctx),
    cancel = O.CanTransition(order, O.Status.CANCELLED, ctx) == true,
    edit = me ~= nil and GH.Names.Equal(order.requester, me) and order.status == O.Status.OPEN,
    reassign = ctx.isOfficer and (order.status == O.Status.OPEN or order.status == O.Status.ACCEPTED),
  }
end

-- Empfangener Auftrag (aus Model/Sync). Rückgabe: true wenn übernommen
function Service.OnRemote(order)
  local before = orders()[order.id]
  local ok = O.Merge(orders(), order, Service.IsOfficer)
  if not ok then
    return false
  end
  local o = orders()[order.id]
  local me = Service.Me()
  -- Hinweis im Chat, wenn mich der Auftrag betrifft
  if me and not GH.Names.Equal(o.updatedBy, me) then
    local mine = o.crafter and Service.IsMine(o.crafter)
    local myOrder = Service.IsMine(o.requester)
    if not before and (mine or (o.crafter == nil and o.recipeId and GH.store:Knows(me, o.recipeId))) then
      GH.Print(L.ORDER_NEW_FOR_ME, o.requester, Service.ItemText(o), o.quantity)
    elseif before and before.status ~= o.status and (mine or myOrder) then
      GH.Print(L.ORDER_STATUS_CHANGED, Service.ItemText(o), Service.StatusText(o.status), o.updatedBy)
    end
  end
  if GH.UI and GH.UI.Refresh then
    GH.UI.Refresh()
  end
  return true
end

function Service.StatusText(status)
  return L["ORDER_STATUS_" .. tostring(status)] or tostring(status)
end

-- Name des Auftragsgegenstands: Rezeptname, sonst Gegenstandsname
function Service.ItemText(o)
  local info = GH.db.recipeInfo or {}
  if o.recipeId then
    local name = GH.Catalog.RecipeName(o.recipeId, info, GH.UI.panels.recipes.NameOf)
    if name and not name:match("^#") then
      return name
    end
  end
  if o.itemId then
    local it = GH.Items.Get(o.itemId)
    if it.name then return it.name end
  end
  return "#" .. tostring(o.recipeId or o.itemId)
end

function Service.Counts()
  local me = Service.Me()
  local all = orders()
  local crafting, requested = 0, 0
  for _, who in ipairs(Service.MyChars()) do
    for _, g in ipairs(O.CraftingFor(all, who)) do crafting = crafting + #g.ids end
    for _, id in ipairs(O.RequestedBy(all, who)) do
      if not O.IsFinal(all[id].status) then requested = requested + 1 end
    end
  end
  local open = #O.OpenFor(all, me, function(a, id) return GH.store:Knows(a, id) end)
  return crafting, requested, open
end

----------------------------------------------------------------------
-- Login: alte Aufträge aufräumen, Übersicht im Chat
----------------------------------------------------------------------

Service.KEEP_FINAL = 60 * 86400 -- abgeschlossene Aufträge so lange behalten
Service.NOTICE_DELAY = 25       -- nach HELLO und Nachholen (Net.HELLO_DELAY + Antworten)

-- Abgeschlossene Aufträge älter als KEEP_FINAL löschen. Rückgabe: Anzahl
function Service.Prune(t)
  local n = 0
  local limit = (t or now()) - Service.KEEP_FINAL
  local all = orders()
  for id, o in pairs(all) do
    if O.IsFinal(o.status) and (o.updatedAt or 0) < limit then
      all[id] = nil
      n = n + 1
    end
  end
  return n
end

-- { waiting = für mich herzustellen/anzunehmen, ready = fertig zur Abholung, open = offen für mich,
--   shopping = Materialien, die mir für meine Aufträge fehlen }
function Service.Summary()
  local me = Service.Me()
  local out = { waiting = 0, ready = 0, open = 0, shopping = 0 }
  if not me then
    return out
  end
  for _, o in pairs(orders()) do
    if o.crafter and Service.IsMine(o.crafter) and (o.status == O.Status.OPEN or o.status == O.Status.ACCEPTED) then
      out.waiting = out.waiting + 1
    elseif Service.IsMine(o.requester) and o.status == O.Status.CRAFTED then
      out.ready = out.ready + 1
    end
  end
  local _, _, open = Service.Counts()
  out.open = open
  local panel = GH.UI and GH.UI.panels and GH.UI.panels.orders
  if panel and panel.ShoppingRows then
    for _, r in ipairs(panel.ShoppingRows()) do
      if r.shop.missing > 0 then out.shopping = out.shopping + 1 end
    end
  end
  return out
end

-- Übersicht im Chat (nur wenn es etwas zu tun gibt). Rückgabe: true wenn ausgegeben
function Service.LoginNotice()
  local s = Service.Summary()
  if s.waiting + s.ready + s.open == 0 then
    return false
  end
  GH.Print(L.LOGIN_NOTICE, s.waiting, s.ready, s.open)
  if s.shopping > 0 then
    GH.Print(L.LOGIN_NOTICE_SHOPPING, s.shopping)
  end
  return true
end

function Service.NoticeEnabled()
  return not (GH.db and GH.db.config.loginNotice == false)
end

function Service.ToggleNotice()
  GH.db.config.loginNotice = not Service.NoticeEnabled()
  return Service.NoticeEnabled()
end

function Service.OnLogin()
  Service.Prune()
  if Service.NoticeEnabled() and C_Timer and type(C_Timer.After) == "function" then
    C_Timer.After(Service.NOTICE_DELAY, function()
      if type(IsInGuild) ~= "function" or IsInGuild() then
        Service.LoginNotice()
        if GH.EventService then GH.EventService.LoginNotice() end
      end
    end)
  end
end

-- /gh debug orders
function Service.DebugReport()
  GH.Print(L.ORDERS_DEBUG_HEADER)
  local me = Service.Me()
  GH.Print("Ich: %s, Offizier: %s (Rang <= %s)", tostring(me), tostring(me and Service.IsOfficer(me)),
    tostring(GH.db.config.officerRankIndex))
  local n = 0
  local ids = {}
  for id in pairs(orders()) do ids[#ids + 1] = id end
  table.sort(ids)
  for _, id in ipairs(ids) do
    local o = orders()[id]
    n = n + 1
    if n <= 20 then
      GH.Print("%s: %s x%d, %s -> %s, %s, rev %d von %s", id, Service.ItemText(o), o.quantity, o.requester,
        tostring(o.crafter or "-"), o.status, o.rev or 0, tostring(o.updatedBy))
    end
  end
  local c, r, op = Service.Counts()
  GH.Print("Gesamt %d · herstellen %d · bestellt %d · offen %d", n, c, r, op)
end

return Service
