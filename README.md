# GildenHub

WoW-Addon für **World of Warcraft: Forever**: Gildencharaktere, Berufe, Rezepte und ein einfaches Auftragssystem.
Spezifikation und Meilensteine stehen in der Projektbeschreibung (SPEC.md).

## Stand
- M0: Grundgerüst mit Fenster, `/gh debug`, Minimap-Button.
- M1: Gildenliste. Der Mitglieder-Tab zeigt alle Mitglieder (auch offline, aus dem Cache in `GildenHubDB`), sortierbar per Klick auf die Spaltenköpfe und filterbar nach Name, online, Addon, Klasse und Rang.
- M2: Eigene Berufe mit Skill werden beim Login gespeichert, gelernte Rezepte beim Öffnen des Berufsfensters (mit Teil-Scan-Schutz). Die Gesamtliste aller Rezepte eines Berufs (gelernt und ungelernt) wird als Grundlage für „fehlend“ gemerkt.
- M3: Tab „Berufe“ (Charaktere je Beruf nach Skill), Tab „Rezepte“ mit Suche „Wer kann X?“ nach Rezept oder Charakter und Berufsfilter, Item-Tooltip „Herstellbar von“, Berufe im Tooltip der Mitgliederliste. Rezeptnamen und hergestellte Gegenstände werden beim Scan in `GildenHubDB.recipeInfo` gemerkt.
- Rezepte-Tab im Auktionshaus-Stil: Kategorie-Leiste links (Beruf, Gegenstandsart), Suchleiste, Filter-Menü (Stufenreichweite, Nur nutzbare, Seltenheit), sortierbare Spalten Stufe und Gegenstandsstufe, Item-Tooltip mit Vergleich (Umschalt) und benötigten Materialien.
- 0.4.0: Gegenstandsarten-Baum wie im Auktionshaus (Waffen, Rüstung nach Material und Platz, Behälter, Verbrauchbares, Handwerkswaren, …; nur ein Zweig offen, leere Knoten ausgeblendet) statt Berufsfilter. Ganzes Fenster in Blizzard-Optik: Porträtrahmen, Reiter unten, Suchfeld mit Lupe, Filter-Knöpfe, dunkle Listen mit Streifen, sortierbaren Spaltenköpfen und Scrollleiste. Fehlt eine Vorlage im Client, wird eine einfache Ersatzoptik genutzt (`/gh debug ui`).
- M4 (0.5.0): Sync über Addon-Nachrichten im Gildenkanal. Beim Login sendet jeder HELLO mit seinem Datenstand; wer Neueres kennt, schickt den Berufs-Schnappschuss (Berufe, Skill, Rezept-IDs) nach zufälliger Pause, Daten von Offline-Mitgliedern werden weitergeleitet. Eigene Änderungen nach einem Scan werden automatisch verteilt. Warteschlange mit Drosselung (max. 1 Nachricht/s nach kurzem Guthaben), Teilung in 255-Byte-Stücke mit Prüfsumme. Fremde Rezeptnamen werden über die Rezept-ID nachgeladen.
- 0.5.1: Klick auf ein Rezept klappt darunter die Materialien mit „Vorhanden / Benötigt“ auf (grün genug, rot fehlt), Filter „Material vorhanden“, Aktualisierung bei `BAG_UPDATE_DELAYED`. Der Tooltip zeigt die Taschenmenge ebenfalls.
- M5 (0.6.2): Umschalter „Vorhanden / Fehlend“ im Rezepte-Reiter. Fehlend = mitgelieferte Referenzliste (`Data/Recipes.lua`, 2175 Forever-Rezepte in 12 Berufen: mit Quelle, automatisch oder mit Forever-eigener ID, ohne nie eingeführte; dazu alles, was jemand in der Gilde gelernt hat) minus alles, was jemand in der Gilde kann. Filter nach benötigter Fertigkeit und Quelle (Lehrer, Händler, Quest, Behälter, Beute, automatisch). Die Gesamtliste aus dem Berufsfenster taugt nicht als Referenz: Sie enthält Hunderte nie eingeführte Rezepte.
- 0.7.0: AH-Preise im Rezepte-Reiter (Wunsch von Max, abweichend von SPEC §7): Detailansicht mit Stückpreis und Summe je Material, Materialkosten, AH-Preis des Ergebnisses und Gewinn/Verlust; auch im Tooltip. GildenHub scannt nicht selbst, sondern liest Auctionator, Auctioneer oder TSM (erste mit Preis gewinnt). Ohne Preis-Addon steht „Kein AH-Preis“. Weitere Quellen über `GH.Prices.Register`.
- 0.8.0 (M6): Aufträge. Reiter mit den Ansichten Herstellen, Bestellt und Offen, Dialog „Neuer Auftrag“ (Rezeptsuche, Menge, Material, Hersteller oder „Irgendwer“, Notiz), Aktionen Annehmen → Hergestellt → Erhalten, Bearbeiten, Abbrechen, Neu zuweisen (Offiziere). Im Rezepte-Reiter legt „» Auftrag anlegen“ in der Detailansicht direkt einen Auftrag an. Änderungen gehen sofort als ORDER-Nachricht an alle, die online sind; Nachholen für Offline-Spieler folgt mit M7.
- 0.8.1: Auftragsdialog wie der Rezepte-Reiter: Item-Tooltip (mit Umschalt-Vergleich, Materialien, AH-Preisen) an Suchergebnissen, gewähltem Rezept und Auftragszeilen; Materialien „Vorhanden / Benötigt“ für die eingegebene Menge, aktualisiert bei Taschenänderung. Rechtsklick auf ein Rezept im Rezepte-Reiter legt direkt einen Auftrag an (Rezept, Gegenstand, Menge = Ertrag, Suche und – wenn eindeutig – Hersteller vorbelegt).
- 0.9.0 (M7 + Extras): Aufträge werden für Offline-Spieler nachgeholt (HELLO trägt eine Prüfsumme der Auftragsstände; bei Abweichung tauschen OSUM/OREQ/ORDER nur das Fehlende aus, eine Antwort reicht, Weiterleitungen werden geprüft). Einkaufsliste im Aufträge-Reiter (Material, das ich für laufende Aufträge stellen muss, mit Vorhanden / Benötigt und AH-Kosten). Rezept-Wunschliste: Rechtsklick auf ein fehlendes Rezept; die Gilde sieht „Gesucht: N“ und im Tooltip von Rezept-Gegenständen („Muster: …“), wer es sucht. Beim Login eine Auftragsübersicht im Chat (`/gh notice` schaltet sie ab). Abgeschlossene Aufträge werden nach 60 Tagen gelöscht.
- 0.10.0 (Gildenleben): Reiter „Termine“ (Terminplaner: Termine mit Datum, Art, Plätzen und Notiz; Zusagen/Vielleicht/Absagen mit Rolle Tank/Heiler/Schaden; Ersteller und Offiziere bearbeiten oder sagen ab; Chat-Hinweis bei neuen Terminen und beim Login für Termine der nächsten 3 Tage ohne Anmeldung). Reiter „Gildenbank“: wer die Bank öffnet, scannt die sichtbaren Fächer; der Stand wird geteilt, ist durchsuchbar und steht im Item-Tooltip („Gildenbank: N“). Twinks: SavedVariables sind accountweit, darum erkennt das Addon eigene Charaktere automatisch; andere gelten als verknüpft, wenn sich beide nennen. Mitgliederliste zeigt den Hauptcharakter, Aufträge von Twinks erscheinen auf allen eigenen Charakteren. `/gh main` legt den Hauptcharakter fest. Sync-Abgleich für alle Datensätze (Aufträge, Termine, Anmeldungen, Gildenbank) über dieselbe Prüfsumme.

## Installation zum Testen
Ordner `GildenHub/` nach `World of Warcraft/<Forever-Ordner>/Interface/AddOns/` kopieren, im Spiel `/reload`.

## Befehle im Spiel
| Befehl | Wirkung |
|---|---|
| `/gh` | Fenster öffnen/schließen |
| `/gh debug` | Client-Version, Locale, DB, Libs und verfügbare APIs ausgeben |
| `/gh debug prof` | Rohdaten zu Berufen, offenem Berufsfenster, Rezepten und Scan-Log |
| `/gh debug prices` | Angemeldete und verfügbare Preisquellen, Beispielpreise |
| `/gh debug missing` | Referenzliste, verworfene Retail-Rezepte, Kategorien und fehlende Rezepte je Beruf |
| `/gh debug orders` | Alle Aufträge mit Status, Beteiligten und möglichen Aktionen |
| `/gh debug sync` | Sync-Aktivität: gesendet, empfangen, Warteschlange, Drosselung, Mitglieder mit Addon, letzte Ereignisse |
| `/gh sync` | Datenabgleich mit der Gilde sofort anstoßen |
| `/gh debug items` | Gegenstandsart (Klasse, Unterklasse, Platz) je Rezept und der Knoten im Filterbaum |
| `/gh debug ui` | Welche Blizzard-Vorlagen und Grafiken gefunden wurden bzw. fehlen |
| `/gh debug roster` | Rohdaten der Gildenliste (Namen mit Byte-Analyse, Ränge, zuletzt online) |
| `/gh main` | Aktuellen Charakter als Hauptcharakter festlegen |
| `/gh debug events` | Termine und Anmeldungen |
| `/gh debug bank` | Gildenbank-Stand je Fach und Scan-Protokoll |
| `/gh debug alts` | Eigene Charaktere und verknüpfte Twinks |
| `/gh notice` | Auftragsübersicht beim Login ein/aus |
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

## Danksagung

`GildenHub/Data/Recipes.lua` wird mit `tools/build_recipes.lua` aus den Forever-Daten von
[LibProfessionDB](https://www.curseforge.com/wow/addons/libprofessiondb) erzeugt
(MIT License, Copyright (c) 2026 Pimptasty). Die Liste nie eingeführter Rezepte stammt dort aus
[AllTheThings](https://github.com/ATTWoWAddon/AllTheThings) (MIT). Der Lizenztext steht im Kopf der Datei.
Quellenangaben (Lehrer, Quest, Beute, …) sind Vanilla-Daten und für Forever unbestätigt; Händler sind eigene Forever-Daten.

Neu erzeugen: `lua5.1 tools/build_recipes.lua <ProfessionDB/Data/Forever/_core> "<Version>" > GildenHub/Data/Recipes.lua`
