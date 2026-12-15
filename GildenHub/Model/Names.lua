-- GildenHub – Model/Names.lua
-- Zentrale Namensbehandlung. Reine Logik, kein WoW-API-Zugriff.
--
-- WoW: Forever kennt Vor- und Nachnamen ("Vorname Nachname"). Namen werden
-- daher NIE selbst in Teile zerlegt und es wird kein "Name-Realm"-Format
-- angenommen. Jeder Name, der als Schlüssel dient, läuft durch
-- GH.NormalizeName().

local _, GH = ...
GH = GH or {}

local Names = {}
GH.Names = Names

-- Entfernt führende/abschließende Leerzeichen und fasst mehrere Leerzeichen
-- (auch Tabs, geschützte Leerzeichen) zu einem einzigen zusammen.
-- Groß-/Kleinschreibung bleibt erhalten, weil sie zum Anzeigenamen gehört.
-- Liefert nil für alles, was kein brauchbarer Name ist.
function Names.Normalize(name)
  if type(name) ~= "string" then
    return nil
  end
  -- UTF-8 No-Break-Space (C2 A0) wie ein normales Leerzeichen behandeln
  local s = name:gsub("\194\160", " ")
  -- Steuerzeichen entfernen (kommen z. B. aus kaputten Nachrichten)
  s = s:gsub("[%c]", " ")
  s = s:gsub("%s+", " ")
  s = s:gsub("^ ", ""):gsub(" $", "")
  if s == "" then
    return nil
  end
  return s
end

-- Vergleichsschlüssel ohne Rücksicht auf Groß-/Kleinschreibung.
-- Hinweis: string.lower arbeitet byteweise; Umlaute (ÄÖÜ) werden dadurch
-- nicht verkleinert. Für den Vergleich reicht das, solange beide Seiten
-- gleich durch diese Funktion laufen.
function Names.Key(name)
  local n = Names.Normalize(name)
  if not n then
    return nil
  end
  return n:lower()
end

function Names.Equal(a, b)
  local ka, kb = Names.Key(a), Names.Key(b)
  return ka ~= nil and ka == kb
end

-- Deterministische Reihenfolge (z. B. Gleichstandsregel im Sync):
-- vergleicht byteweise auf dem Key, bei Gleichheit auf dem normalisierten Namen.
-- Ungültige Namen sortieren ans Ende.
function Names.Less(a, b)
  local ka, kb = Names.Key(a), Names.Key(b)
  if ka == nil then
    return false
  end
  if kb == nil then
    return true
  end
  if ka ~= kb then
    return ka < kb
  end
  return Names.Normalize(a) < Names.Normalize(b)
end

-- Die im Projekt vorgeschriebene zentrale Funktion.
GH.NormalizeName = Names.Normalize

return Names
