# GildenHub

WoW-Addon für **World of Warcraft: Forever**: Gildencharaktere, Berufe, Rezepte und ein einfaches Auftragssystem.
Spezifikation und Meilensteine stehen in der Projektbeschreibung (SPEC.md).

## Stand
M0: Grundgerüst. `/gh` öffnet ein leeres Fenster, `/gh debug` gibt Rohdaten aus.

## Installation zum Testen
Ordner `GildenHub/` nach `World of Warcraft/<Forever-Ordner>/Interface/AddOns/` kopieren, im Spiel `/reload`.

## Befehle im Spiel
| Befehl | Wirkung |
|---|---|
| `/gh` | Fenster öffnen/schließen |
| `/gh debug` | Client-Version, Locale, DB, Libs und verfügbare APIs ausgeben |
| `/gh minimap` | Minimap-Button ein/aus |
| `/gh reset` | Fensterposition zurücksetzen |
| `/gh help` | Befehlsliste |

## Entwicklung
```
luacheck GildenHub tests
busted tests
```
`Model/` enthält reine Logik ohne WoW-API und wird mit busted getestet. `tests/smoke_spec.lua` lädt alle Dateien aus der .toc in einer Schein-Umgebung.

## Bibliotheken
Mitgeliefert in `GildenHub/Libs/`, unverändert übernommen:
- LibStub (Public Domain) und CallbackHandler-1.0 (BSD, Ace3), aus WoWUIDev/Ace3
- LibDataBroker-1.1 (tekkub/libdatabroker-1-1)
- LibDBIcon-1.0, Minor 55
