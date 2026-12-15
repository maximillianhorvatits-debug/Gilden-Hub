-- Englische Texte. Basis: jeder Schlüssel muss hier stehen.
local _, GH = ...
GH.locales = GH.locales or {}

GH.locales.enUS = {
  ADDON_TITLE = "GildenHub",
  LOADED = "Version %s loaded. Type /gh for the window, /gh help for commands.",
  WINDOW_PLACEHOLDER = "Nothing here yet. Members, professions, recipes and orders follow in the next milestones.",
  STATUS_PLACEHOLDER = "Not synchronised yet",
  HELP_HEADER = "Commands:",
  HELP_TOGGLE = "/gh - open or close the window",
  HELP_DEBUG = "/gh debug - print raw data for troubleshooting",
  HELP_MINIMAP = "/gh minimap - show or hide the minimap button",
  HELP_RESET = "/gh reset - reset window position",
  HELP_HELP = "/gh help - this list",
  UNKNOWN_COMMAND = "Unknown command \"%s\". Type /gh help.",
  MINIMAP_SHOWN = "Minimap button shown.",
  MINIMAP_HIDDEN = "Minimap button hidden.",
  WINDOW_RESET = "Window position reset.",
  TOOLTIP_LEFTCLICK = "Left-click: open or close",
  DEBUG_HEADER = "Debug report",
}
