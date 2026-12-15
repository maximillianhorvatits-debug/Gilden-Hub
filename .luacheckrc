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
  "C_GuildInfo", "GetNumGuildMembers", "GetGuildRosterInfo", "GetGuildRosterLastOnline", "GetGuildInfo",
  "C_Timer", "GetServerTime", "GetTime", "C_ChatInfo", "GetItemCount", "Auctionator", "AucAdvanced", "TSM_API", "GetCoinTextureString", "GetCurrentGuildBankTab", "GetNumGuildBankTabs", "GetGuildBankTabInfo", "GetGuildBankItemLink", "GetGuildBankItemInfo", "GetGuildBankMoney", "QueryGuildBankTab", "time", "UnitName", "UnitFullName", "GetRealmName",
  "C_ClassColor", "LOCALIZED_CLASS_NAMES_MALE", "GameTooltip",
  "GetProfessions", "GetProfessionInfo", "C_TradeSkillUI", "date",
  "C_Spell", "TooltipDataProcessor", "Enum", "ItemRefTooltip",
  "C_Texture", "PanelTemplates_SelectTab", "PanelTemplates_DeselectTab", "PanelTemplates_TabResize",
  "C_Item", "C_PlayerInfo", "UnitLevel", "IsModifiedClick", "GetCVarBool", "GameTooltip_ShowCompareItem",
}

files["tests/**"] = { std = "+busted" }
