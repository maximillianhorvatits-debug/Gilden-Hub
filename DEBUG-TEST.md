# GildenHub Debug-Testbuild (0.0.1-debug)

Ziel: die offenen API-Fragen aus SPEC.md §9 im Spiel klären, bevor M0/M1/M2 gebaut werden.
Der Build hat noch keine Oberfläche, nur `/gh` (Hilfe) und `/gh debug ...`.

## Installation
1. Ordner `GildenHub/` nach `World of Warcraft/_forever_/Interface/AddOns/` kopieren (Pfad je nach Installation).
2. Spiel starten. Falls das Addon als „veraltet“ markiert ist: im Addon-Menü „Veraltete AddOns laden“ anhaken
   (dann stimmt `## Interface: 16001` nicht; die richtige Zahl zeigt `/gh debug info`).
3. Lua-Fehler sichtbar machen: `/console scriptErrors 1`.

## Ablauf im Spiel
1. `/gh debug` – führt info, api, roster und prof aus.
2. Jedes Berufsfenster einmal öffnen, auch **Angeln, Kräuterkunde, Kürschnerei** (Camp-Rezepte).
   Beim Öffnen schreibt das Addon automatisch „Rezepte erfasst: …“ in den Chat.
3. Falls für Angeln/Kräuterkunde/Kürschnerei nichts erfasst wird:
   `/gh debug watch`, dann das Lager/Camp bzw. das Fenster öffnen, ein Rezept anklicken, wieder `/gh debug watch`.
   Damit sehen wir, welche Events Forever dafür nutzt.
4. Bei offenem Berufsfenster `/gh debug prof` – zeigt die Rohfelder der ersten Rezepte.
5. Optional: `/gh debug ping` – sendet eine unsichtbare Addon-Nachricht an die Gilde und prüft, ob sie zurückkommt.
6. `/gh debug show` – Fenster mit allem, Strg+A, Strg+C, hier einfügen.
   Alternativ nach `/reload` die Datei `WTF/Account/<Account>/SavedVariables/GildenHub.lua` schicken.

## Was wir daraus lernen
- `INTERFACE NUMBER` → richtige Zahl für die .toc.
- `UnitName`/`GetGuildRosterInfo` mit `non-letter bytes` → wie Vor- und Nachname getrennt sind und ob ein Realm angehängt ist
  (Grundlage für `GH.NormalizeName()`).
- `api`-Abschnitt → welche Berufs-API es gibt (klassisch `GetTradeSkillInfo` oder `C_TradeSkillUI`).
- `recipes per profession` → ob Camp-Rezepte für Angeln/Kräuterkunde/Kürschnerei über dieselbe API kommen,
  und ob `GetAllRecipeIDs` auch **nicht gelernte** Rezepte liefert (dann hätten wir die Referenzliste für „fehlend“ gratis).
- `ping` → ob Addon-Nachrichten im Gildenkanal funktionieren und wie der Absendername aussieht.

## Lokal prüfen
- Lint: `luacheck GildenHub`
- Rauchtest mit nachgebauter WoW-Umgebung: `lua5.1 tests/smoke_debug.lua retail|classic|empty`
