-- luacheck для make lint. Lua 5.1, как в WoW 3.3.5
std = "lua51"
max_line_length = false
ignore = { "212" }
globals = { "SLASH_OLORUN1", "SlashCmdList" }
read_globals = {
	"CreateFrame", "UIParent", "DEFAULT_CHAT_FRAME", "TomTom", "DongleStub", "GetTime",
	"GetSpellInfo", "TomTomCrazyArrow", "LOOT_ITEM_SELF", "LOOT_ITEM_SELF_MULTIPLE",
}
