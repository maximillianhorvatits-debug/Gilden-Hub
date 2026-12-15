-- GildenHub – Model/ItemTree.lua
-- Gegenstandsarten-Baum für den Rezepte-Tab (nach Vorbild des Auktionshauses).
-- Reine Logik, kein WoW-API-Zugriff. Grundlage: Gegenstandsklasse (classID), Unterklasse
-- (subclassID) und Ausrüstungsplatz (equipLoc) des hergestellten Gegenstands.
-- IDs laut warcraft.wiki.gg/wiki/ItemType. Was keinem Knoten passt, landet unter "Sonstige".
--
-- Knoten: { key, class = classID, sub = {subclassIDs} | nil, slots = {equipLocs} | nil,
--           other = true (= "alles im Elternknoten, was kein Geschwister trifft"),
--           label = { kind = "class"|"sub"|"slot"|"text", ... }, children = {...} }

local _, GH = ...
GH = GH or {}

local ItemTree = {}
GH.ItemTree = ItemTree

local ARMOR_SLOTS = {
  { "HEAD", { "INVTYPE_HEAD" } },
  { "SHOULDER", { "INVTYPE_SHOULDER" } },
  { "CHEST", { "INVTYPE_CHEST", "INVTYPE_ROBE" } },
  { "WAIST", { "INVTYPE_WAIST" } },
  { "LEGS", { "INVTYPE_LEGS" } },
  { "FEET", { "INVTYPE_FEET" } },
  { "WRIST", { "INVTYPE_WRIST" } },
  { "HAND", { "INVTYPE_HAND" } },
}

local function slotChildren(prefix, extra)
  local out = {}
  local list = {}
  for _, s in ipairs(ARMOR_SLOTS) do list[#list + 1] = s end
  for _, s in ipairs(extra or {}) do list[#list + 1] = s end
  for _, s in ipairs(list) do
    out[#out + 1] = { key = prefix .. "." .. s[1], slots = s[2], label = { kind = "slot", slot = s[2][1] } }
  end
  return out
end

local function subs(prefix, class, list)
  local out = {}
  for _, id in ipairs(list) do
    out[#out + 1] = { key = prefix .. "." .. id, class = class, sub = { id }, label = { kind = "sub", class = class, sub = id } }
  end
  return out
end

local function other(prefix)
  return { key = prefix .. ".other", other = true, label = { kind = "text", text = "OTHER" } }
end

-- Der freigegebene Baum (ohne Rezepte und Questgegenstände)
function ItemTree.Definition()
  local weapons = subs("weapon", 2, { 0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18, 19, 20, 14 })

  local armor = {}
  for _, a in ipairs({ { 4, "plate" }, { 3, "mail" }, { 2, "leather" }, { 1, "cloth" } }) do
    local extra = a[1] == 1 and { { "BACK", { "INVTYPE_CLOAK" } } } or nil
    armor[#armor + 1] = {
      key = "armor." .. a[2], class = 4, sub = { a[1] },
      label = { kind = "sub", class = 4, sub = a[1] },
      children = slotChildren("armor." .. a[2], extra),
    }
  end
  armor[#armor + 1] = { key = "armor.shield", class = 4, sub = { 6 }, label = { kind = "sub", class = 4, sub = 6 } }
  armor[#armor + 1] = { key = "armor.relic", class = 4, sub = { 7, 8, 9, 10, 11 }, label = { kind = "text", text = "RELIC" } }
  local miscSlots = {
    { "NECK", { "INVTYPE_NECK" } }, { "FINGER", { "INVTYPE_FINGER" } }, { "TRINKET", { "INVTYPE_TRINKET" } },
    { "BACK", { "INVTYPE_CLOAK" } }, { "HOLDABLE", { "INVTYPE_HOLDABLE" } }, { "BODY", { "INVTYPE_BODY" } },
    { "TABARD", { "INVTYPE_TABARD" } },
  }
  local miscChildren = {}
  for _, s in ipairs(miscSlots) do
    miscChildren[#miscChildren + 1] = { key = "armor.misc." .. s[1], slots = s[2], label = { kind = "slot", slot = s[2][1] } }
  end
  armor[#armor + 1] = {
    key = "armor.misc", class = 4, sub = { 0, 5 }, label = { kind = "sub", class = 4, sub = 0 }, children = miscChildren,
  }

  local function withOther(prefix, list)
    list[#list + 1] = other(prefix)
    return list
  end

  local tree = {
    { key = "weapon", class = 2, label = { kind = "class", class = 2 }, children = weapons },
    { key = "armor", class = 4, label = { kind = "class", class = 4 }, children = withOther("armor", armor) },
    { key = "container", class = 1, label = { kind = "class", class = 1 },
      children = withOther("container", subs("container", 1, { 0, 2, 3, 4, 6, 7 })) },
    { key = "consumable", class = 0, label = { kind = "class", class = 0 },
      children = withOther("consumable", subs("consumable", 0, { 1, 2, 3, 5, 7, 6, 0 })) },
    { key = "tradegoods", class = 7, label = { kind = "class", class = 7 },
      children = withOther("tradegoods", subs("tradegoods", 7, { 1, 5, 6, 7, 8, 9, 10, 12 })) },
    { key = "projectile", class = 6, label = { kind = "class", class = 6 }, children = subs("projectile", 6, { 2, 3 }) },
    { key = "quiver", class = 11, label = { kind = "class", class = 11 }, children = subs("quiver", 11, { 2, 3 }) },
    { key = "enhancement", class = 8, label = { kind = "class", class = 8 } },
    { key = "misc", class = 15, label = { kind = "class", class = 15 },
      children = withOther("misc", subs("misc", 15, { 2, 5, 3 })) },
    { key = "other", other = true, label = { kind = "text", text = "OTHER" } },
  }
  ItemTree.Index(tree)
  return tree
end

-- Elternverweise und Schlüsselverzeichnis anlegen
function ItemTree.Index(tree)
  local byKey = {}
  local function walk(nodes, parent, depth)
    for _, n in ipairs(nodes) do
      n.parent, n.depth, n.siblings = parent, depth, nodes
      byKey[n.key] = n
      if n.children then
        walk(n.children, n, depth + 1)
      end
    end
  end
  walk(tree, nil, 0)
  tree.byKey = byKey
  return tree
end

local function contains(list, v)
  if not list then return true end
  for _, x in ipairs(list) do
    if x == v then return true end
  end
  return false
end

-- Trifft der Knoten selbst (ohne Eltern) den Gegenstand?
local function matchesSelf(n, item)
  if n.other then
    for _, sib in ipairs(n.siblings) do
      if sib ~= n and not sib.other and matchesSelf(sib, item) then
        return false
      end
    end
    return true
  end
  if n.class ~= nil and item.classID ~= n.class then
    return false
  end
  if n.sub and not contains(n.sub, item.subclassID) then
    return false
  end
  if n.slots and not contains(n.slots, item.equipLoc) then
    return false
  end
  return true
end

-- Gegenstand liegt im Knoten, wenn er ihn und alle Vorfahren trifft.
-- item: { classID, subclassID, equipLoc }; ohne classID (Daten noch nicht geladen) trifft nur die Wurzel "Alle".
function ItemTree.Matches(node, item)
  if not node then
    return true
  end
  if not item or item.classID == nil then
    return false
  end
  local n = node
  while n do
    if not matchesSelf(n, item) then
      return false
    end
    n = n.parent
  end
  return true
end

-- Tiefster Knoten, in den der Gegenstand fällt (für /gh debug items). Rückgabe: Knoten oder nil.
function ItemTree.Locate(tree, item)
  local found
  local function walk(nodes)
    for _, n in ipairs(nodes) do
      if ItemTree.Matches(n, item) then
        found = n
        if n.children then
          walk(n.children)
        end
        return
      end
    end
  end
  walk(tree)
  return found
end

-- Zählt je Knoten, wie viele Zeilen hineinfallen. rows: Liste mit { classID, subclassID, equipLoc }
function ItemTree.Count(tree, rows)
  local counts = {}
  local function walk(nodes)
    for _, n in ipairs(nodes) do
      local c = 0
      for _, r in ipairs(rows) do
        if ItemTree.Matches(n, r) then c = c + 1 end
      end
      counts[n.key] = c
      if c > 0 and n.children then
        walk(n.children)
      end
    end
  end
  walk(tree)
  return counts
end

-- Sichtbare Einträge für die Leiste: Wurzelebene immer, Kinder nur entlang des gewählten Pfads
-- (immer nur ein offener Zweig). Knoten ohne Treffer werden ausgeblendet.
function ItemTree.Visible(tree, counts, selectedKey)
  local open = {}
  local sel = selectedKey and tree.byKey[selectedKey]
  local n = sel
  while n do
    open[n.key] = true
    n = n.parent
  end
  local out = {}
  local function walk(nodes)
    for _, node in ipairs(nodes) do
      if (counts[node.key] or 0) > 0 then
        out[#out + 1] = node
        if node.children and open[node.key] then
          walk(node.children)
        end
      end
    end
  end
  walk(tree)
  return out
end

-- Anzeigename über eine Funktion, die die Spiel-Namen liefert:
-- names.class(classID), names.sub(classID, subID), names.slot(equipLoc), names.text(key)
function ItemTree.Label(node, names)
  local l = node.label
  local text
  if l.kind == "class" then
    text = names.class(l.class)
  elseif l.kind == "sub" then
    text = names.sub(l.class, l.sub)
  elseif l.kind == "slot" then
    text = names.slot(l.slot)
  else
    text = names.text(l.text)
  end
  return text or node.key
end

return ItemTree
