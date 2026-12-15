std = "lua51"
max_line_length = 140
exclude_files = { "GildenHub/Libs/**" }

-- Globale Namen, die wir selbst setzen
globals = {
  "GildenHub", "GildenHubDB", "GildenHub_OnAddonCompartmentClick",
  "SLASH_GILDENHUB1", "SLASH_GILDENHUB2", "SlashCmdList", "UISpecialFrames",
}

-- WoW-API, die wir lesen
read_globals = {
  "LibStub", "CreateFrame", "UIParent", "GetLocale", "GetBuildInfo", "print",
  "C_AddOns", "InCombatLockdown", "IsInGuild",
}

files["tests/**"] = { std = "+busted" }
