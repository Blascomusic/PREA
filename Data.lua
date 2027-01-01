-- SPDX-License-Identifier: GPL-3.0-only
-- Copyright (C) 2026 Blasco
-- Static data: battlegrounds, classes, specs, and the battleground of the week.
local _, ns = ...
local L = ns.L

-- "en" is the English name, used in the messages sent to other players. "name" is the one on screen.
-- "max" is the biggest group that can queue together: 5 in Alterac Valley, though 40 play on each side.
ns.BGS = {
	{ key = "W", en = "Warsong Gulch",     short = "WSG", max = 10, minLevel = 10, maps = { [489] = true, [2106] = true }, match = { "warsong", "chanteguerre", "kriegshymnen" } },
	{ key = "A", en = "Arathi Basin",      short = "AB",  max = 15, minLevel = 20, maps = { [529] = true, [2107] = true }, match = { "arathi" } },
	{ key = "D", en = "Darkspear Islands", short = "DI",  max = 15, minLevel = 30, maps = { [2997] = true }, match = { "darkspear", "sombrelance", "dunkelspeer", "lanza negra" } },
	{ key = "V", en = "Alterac Valley",    short = "AV",  max = 5,  minLevel = 51, maps = { [30] = true }, match = { "alterac", "альтерак", "Альтерак" } },
}
ns.BG = {}
for _, bg in ipairs(ns.BGS) do
	ns.BG[bg.key] = bg
	bg.name = L[bg.en]
	if ns.translated then -- the game knows its own names best
		for map in pairs(bg.maps) do
			local name = GetRealZoneText(map)
			if name and name ~= "" then bg.name = name end
		end
		bg.match[#bg.match + 1] = bg.name:lower()
		bg.match[#bg.match + 1] = L[bg.en]:lower()
	end
end

ns.ROLES = {
	{ key = "T", name = L["Tank"],   coords = { 0, 67, 67, 134 } },
	{ key = "H", name = L["Healer"], coords = { 67, 134, 0, 67 } },
	{ key = "D", name = L["DPS"],    coords = { 67, 134, 67, 134 } },
}
ns.ROLE = {}
for _, role in ipairs(ns.ROLES) do ns.ROLE[role.key] = role end

-- "code" is the letter used in addon messages. Never reuse or reorder codes.
-- Specs are listed in talent-tree order, each with the role it usually plays.
ns.CLASSES = {
	{ code = "a", file = "WARRIOR", en = "Warrior", roles = "TD", icon = { 0, 64, 0, 64 },       specs = { { "Arms", "D" }, { "Fury", "D" }, { "Protection", "T" } } },
	{ code = "b", file = "PALADIN", en = "Paladin", roles = "THD", icon = { 0, 64, 128, 192 },    specs = { { "Holy", "H" }, { "Protection", "T" }, { "Retribution", "D" } } },
	{ code = "c", file = "HUNTER",  en = "Hunter",  roles = "D", icon = { 0, 64, 64, 128 },     specs = { { "Beast Mastery", "D" }, { "Marksmanship", "D" }, { "Survival", "D" } } },
	{ code = "d", file = "ROGUE",   en = "Rogue",   roles = "D", icon = { 127, 190, 0, 64 },    specs = { { "Assassination", "D" }, { "Combat", "D" }, { "Subtlety", "D" } } },
	{ code = "e", file = "PRIEST",  en = "Priest",  roles = "HD", icon = { 127, 190, 64, 128 },  specs = { { "Discipline", "H" }, { "Holy", "H" }, { "Shadow", "D" } } },
	{ code = "f", file = "SHAMAN",  en = "Shaman",  roles = "HD", icon = { 64, 127, 64, 128 },   specs = { { "Elemental", "D" }, { "Enhancement", "D" }, { "Restoration", "H" } } },
	{ code = "g", file = "MAGE",    en = "Mage",    roles = "D", icon = { 64, 127, 0, 64 },     specs = { { "Arcane", "D" }, { "Fire", "D" }, { "Frost", "D" } } },
	{ code = "h", file = "WARLOCK", en = "Warlock", roles = "D", icon = { 190, 253, 64, 128 },  specs = { { "Affliction", "D" }, { "Demonology", "D" }, { "Destruction", "D" } } },
	{ code = "i", file = "DRUID",   en = "Druid",   roles = "THD", icon = { 190, 253, 0, 64 },    specs = { { "Balance", "D" }, { "Feral", "D" }, { "Restoration", "H" } } },
}
-- "roles": what the class can do, whatever its talents.
ns.CLASS, ns.CLASS_BY_FILE = {}, {}
for _, class in ipairs(ns.CLASSES) do
	class.name = ns.translated and LOCALIZED_CLASS_NAMES_MALE[class.file] or class.en
	ns.CLASS[class.code] = class
	ns.CLASS_BY_FILE[class.file] = class
end

----------------------------------------------------------------------
-- Level brackets: 10-19, 20-29, 30-39, 40-49, 50-59 and 60
----------------------------------------------------------------------
ns.MIN_LEVEL = 10

-- Returns 1 to 6, or 0 below level 10.
function ns.Bracket(level)
	return math.max(0, math.min(6, math.floor(level / 10)))
end

function ns.BracketText(level)
	local low = ns.Bracket(level) * 10
	return low >= 60 and "60" or low .. "-" .. low + 9
end

-- Keys of the ticked battlegrounds that the player can enter, for groups up to this size.
function ns.BGKeys(ticked, size)
	local keys = ""
	for _, bg in ipairs(ns.BGS) do
		if ticked[bg.key] and ns.CanPlay(bg) and (size or 0) <= bg.max then keys = keys .. bg.key end
	end
	return keys
end

function ns.BGNames(keys)
	local names = {}
	for key in keys:gmatch(".") do names[#names + 1] = ns.BG[key].name end
	return table.concat(names, ", ")
end

-- The biggest group that can enter all of these battlegrounds
function ns.MaxSize(keys)
	local size = 40
	for key in keys:gmatch(".") do size = math.min(size, ns.BG[key].max) end
	return size
end

----------------------------------------------------------------------
-- Languages, as two letters: "fr" for a frFR game client
----------------------------------------------------------------------
ns.LANGUAGES = { en = L["English"], fr = L["French"], de = L["German"], es = L["Spanish"], it = L["Italian"], pt = L["Portuguese"],
	ru = L["Russian"], ko = L["Korean"], zh = L["Chinese"] }

function ns.Lang(locale) return locale:sub(1, 2):lower() end

-- Several languages are saved and sent as their codes in a row: "enfr". This keeps the known
-- ones, each once, and returns nothing when there is none.
function ns.Languages(text)
	local out, seen = {}, {}
	for lang in text:gmatch("..") do
		if ns.LANGUAGES[lang] and not seen[lang] then
			seen[lang] = true
			out[#out + 1] = lang
		end
	end
	return out[1] and table.concat(out) or nil
end

-- "English, French", or in short "EN, FR". Short, above three: "EN, FR +2".
function ns.LanguageText(langs, short)
	if #langs == 2 then return ns.LANGUAGES[langs] end
	local names, count = {}, #langs / 2
	for lang in langs:gmatch("..") do
		if not short or count <= 3 or #names < 2 then
			names[#names + 1] = short and lang:upper() or ns.LANGUAGES[lang]
		end
	end
	return table.concat(names, ", ") .. (#names < count and " +" .. count - #names or "")
end

-- The battlegrounds among these keys where players of both levels meet. Everywhere the level
-- brackets apply, except in Alterac Valley: levels 51 to 60 play together there.
function ns.SharedBGs(keys, levelA, levelB)
	if ns.Bracket(levelA) == ns.Bracket(levelB) then return keys end
	local open = math.min(levelA, levelB) >= ns.BG.V.minLevel
	return open and keys:find("V", 1, true) and "V" or ""
end

-- During PLAYER_LEVEL_UP, UnitLevel can still return the old level.
function ns.Level()
	return math.max(UnitLevel("player"), ns.newLevel or 0)
end

function ns.CanPlay(bg)
	return ns.Level() >= bg.minLevel
end

-- Which battleground does this (localized) text talk about?
function ns.BGFromText(text)
	text = text:lower()
	for _, bg in ipairs(ns.BGS) do
		for _, word in ipairs(bg.match) do
			if text:find(word, 1, true) then return bg.key end
		end
	end
end

----------------------------------------------------------------------
-- Player class, talent tree, role
----------------------------------------------------------------------
local function SpecFromTraits(class)
	if not (C_Traits and C_Traits.GetGroupDisplayInfoByTreeID and C_Traits.GetGroupCurrencyInfo) then return end
	local configID = C_ClassTalents and C_ClassTalents.GetActiveConfigID and C_ClassTalents.GetActiveConfigID()
	if not configID and C_SpecializationInfo.GetCombatConfigIDForSpecGroup then
		configID = C_SpecializationInfo.GetCombatConfigIDForSpecGroup(C_SpecializationInfo.GetActiveSpecGroup() or 1)
	end
	local config = configID and C_Traits.GetConfigInfo(configID)
	local treeID = config and config.treeIDs and config.treeIDs[1]
	if not treeID then return end

	local trees, ids = {}, {}
	for _, info in ipairs(C_Traits.GetGroupDisplayInfoByTreeID(treeID)) do
		trees[#trees + 1] = info
		ids[#ids + 1] = info.groupID
	end
	table.sort(trees, function(a, b) return a.orderIndex < b.orderIndex end)

	local spent = {}
	for _, info in ipairs(C_Traits.GetGroupCurrencyInfo(configID, ids)) do
		local currency = info.currencyInfos[1]
		spent[info.traitNodeGroupID] = currency and currency.spent or 0
	end

	local best, bestPoints = nil, 0
	for order, info in ipairs(trees) do
		local points = spent[info.groupID] or 0
		if points > bestPoints then
			bestPoints, best = points, order
			for i, spec in ipairs(class.specs) do -- the name is a safer key than the order
				if L[spec[1]] == info.displayName then best = i end
			end
		end
	end
	return best
end

local function SpecFromPoints()
	if not (C_SpecializationInfo and C_SpecializationInfo.GetSpecializationInfo) then return end
	local best, bestPoints = nil, 0
	for i = 1, 3 do
		local points = select(7, C_SpecializationInfo.GetSpecializationInfo(i)) or 0
		if points > bestPoints then best, bestPoints = i, points end
	end
	return best
end

-- Returns class table, spec index (0 when no talent point is spent), default role key.
function ns.GetPlayerSpec()
	local _, file = UnitClass("player")
	local class = ns.CLASS_BY_FILE[file] or ns.CLASSES[1]
	local ok, index = pcall(SpecFromTraits, class)
	if not ok or not index then
		ok, index = pcall(SpecFromPoints)
		if not ok then index = nil end
	end
	local spec = index and class.specs[index]
	return class, spec and index or 0, spec and spec[2] or "D"
end

function ns.SpecName(class, index)
	local spec = class.specs[index]
	return spec and L[spec[1]]
end

-- "Frost Mage", in the order of each language
function ns.SpecClassText(class, index, specText)
	local spec = specText or ns.SpecName(class, index)
	return spec and (L["{spec} {class}"]:gsub("{(%l+)}", { spec = spec, class = class.name })) or class.name
end

function ns.EnglishSpecClass(class, index)
	local spec = class.specs[index]
	return spec and spec[1] .. " " .. class.en or class.en
end

----------------------------------------------------------------------
-- Battleground of the week
----------------------------------------------------------------------
local WEEK = 7 * 24 * 3600
-- Tuesday 2026-12-01 08:00 realm time: a Warsong Gulch week. Cycle found in the
-- game data: Warsong Gulch, Darkspear Islands, Arathi Basin.
local ROTATION_START = 1796112000
local ROTATION = { "W", "D", "A" }

function ns.WeeklyFromRotation(realmTime)
	return ROTATION[math.floor((realmTime - ROTATION_START) / WEEK) % #ROTATION + 1]
end

local function Stamp(t)
	return t.year * 100000000 + t.month * 1000000 + t.monthDay * 10000 + t.hour * 100 + t.minute
end

-- The in-game calendar wins when it lists a battleground holiday running now.
function ns.WeeklyFromCalendar()
	if not (C_Calendar and C_Calendar.GetNumDayEvents) then return end
	local now = C_DateAndTime.GetCurrentCalendarTime()
	local shown = C_Calendar.GetMonthInfo and C_Calendar.GetMonthInfo(0)
	-- Offsets are relative to the month the player is looking at.
	local offset = shown and (now.year - shown.year) * 12 + now.month - shown.month or 0
	for i = 1, C_Calendar.GetNumDayEvents(offset, now.monthDay) do
		local event = C_Calendar.GetDayEvent(offset, now.monthDay, i)
		if event and event.calendarType == "HOLIDAY" then
			local key = ns.BGFromText(event.title)
			if key and Stamp(event.startTime) <= Stamp(now) and Stamp(now) < Stamp(event.endTime) then
				return key
			end
		end
	end
end

-- The battleground list of the game flags the one with the holiday bonus.
function ns.WeeklyFromGame()
	if not (C_PvP and C_PvP.GetBattlegroundInfo and GetNumBattlegroundTypes) then return end
	for i = 1, GetNumBattlegroundTypes() do
		local info = C_PvP.GetBattlegroundInfo(i)
		if info and info.isHoliday and not info.isRandom then
			for _, bg in ipairs(ns.BGS) do
				if bg.maps[info.mapID] then return bg.key end
			end
			local key = ns.BGFromText(info.name)
			if key then return key end
		end
	end
end

function ns.GetWeeklyBG()
	local ok, key = pcall(ns.WeeklyFromGame)
	if ok and key then return key end
	ok, key = pcall(ns.WeeklyFromCalendar)
	if ok and key then return key end
	return ns.WeeklyFromRotation(C_DateAndTime.GetServerTimeLocal())
end
