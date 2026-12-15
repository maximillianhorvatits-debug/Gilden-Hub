-- Deutsche Texte. Fehlende Schlüssel fallen auf enUS zurück.
local _, GH = ...
GH.locales = GH.locales or {}

GH.locales.deDE = {
  ADDON_TITLE = "GildenHub",
  LOADED = "Version %s geladen. /gh öffnet das Fenster, /gh help zeigt die Befehle.",
  WINDOW_PLACEHOLDER = "Hier ist noch nichts. Mitglieder, Berufe, Rezepte und Aufträge folgen in den nächsten Meilensteinen.",
  STATUS_PLACEHOLDER = "Noch nicht synchronisiert",
  HELP_HEADER = "Befehle:",
  HELP_TOGGLE = "/gh - Fenster öffnen oder schließen",
  HELP_DEBUG = "/gh debug - Rohdaten zur Fehlersuche ausgeben",
  HELP_MINIMAP = "/gh minimap - Minimap-Button ein- oder ausblenden",
  HELP_RESET = "/gh reset - Fensterposition zurücksetzen",
  HELP_HELP = "/gh help - diese Liste",
  UNKNOWN_COMMAND = "Unbekannter Befehl \"%s\". Tippe /gh help.",
  MINIMAP_SHOWN = "Minimap-Button eingeblendet.",
  MINIMAP_HIDDEN = "Minimap-Button ausgeblendet.",
  WINDOW_RESET = "Fensterposition zurückgesetzt.",
  TOOLTIP_LEFTCLICK = "Linksklick: öffnen oder schließen",
  DEBUG_HEADER = "Debug-Bericht",
}
