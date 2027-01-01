-- SPDX-License-Identifier: GPL-3.0-only
-- Copyright (C) 2026 Blasco
-- Battleground tools: the enemy team in a small window. A click targets the player.
local _, ns = ...
local W = ns.W
local Enemies = {}
ns.Enemies = Enemies

local WIDTH, ROW_HEIGHT, TOP = 140, 16, 22
local MAX_ROWS, PER_COLUMN = 40, 20 -- 40 players in Alterac Valley
local frame
local inside, preview, closed = false, false, false
local roster = {}  -- who the scoreboard shows: { name, class }, sorted
local current = {} -- the same, by name
local levels = {}  -- name -> level, once seen
local carriers = {}
local pending = false -- something must wait for the end of the fight

local function Readable(value)
	return value ~= nil and not (issecretvalue and issecretvalue(value))
end

local function NameOf(unit)
	local name, surname = UnitName(unit)
	if not Readable(name) then return end
	if Readable(surname) and surname ~= "" then
		name = name .. (Constants and Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR or " ") .. surname
	end
	return ns.NameKey(name)
end

local function MyFaction()
	local faction = GetBattlefieldArenaFaction and GetBattlefieldArenaFaction()
	if Readable(faction) then return faction end
	return UnitFactionGroup("player") == "Alliance" and 1 or 0
end

----------------------------------------------------------------------
-- Drawing. Rows are secure buttons: the game forbids addons to show, hide, move
-- or reassign them during a fight, so each one keeps its player until it ends.
----------------------------------------------------------------------
local function Paint()
	if not frame:IsShown() then return end
	local target = NameOf("target")
	for _, row in ipairs(frame.rows) do
		local enemy = row.enemy
		if enemy then
			local key = ns.NameKey(enemy.name)
			local r, g, b = W.ClassColor(enemy.class)
			-- A bracket with a single level needs no look at the player.
			local level = levels[key] or ns.Level() >= 60 and ns.enemyMap ~= "V" and 60
			row.text:Set({ { enemy.name, r, g, b, gap = 4, keep = 17 }, { level and tostring(level) or "?", 0.6, 0.6, 0.6 } })
			row.class:Set(carriers[key] and {} or { { icon = enemy.class } }, 13) -- the flag takes its place
			row.flag:SetShown(carriers[key] or false)
			row.target:SetShown(target == key)
			row:SetAlpha((preview or current[key]) and 1 or 0.35) -- faded: left during the fight
		end
	end
end

local function Apply()
	if InCombatLockdown() then
		pending = true
		Paint()
		return
	end
	pending = false
	local show = preview or inside and not closed and PREADB.enemyList
	local count = math.min(#roster, MAX_ROWS)
	for i, row in ipairs(frame.rows) do
		local enemy = roster[i]
		row.enemy = enemy
		row:SetAttribute("macrotext1", enemy and not preview and "/targetexact " .. enemy.name or nil)
		row:SetShown(enemy ~= nil)
	end
	local columns = math.max(1, math.ceil(count / PER_COLUMN))
	frame:SetSize(columns * WIDTH + 8, TOP + math.max(1, math.min(count, PER_COLUMN)) * ROW_HEIGHT + 5)
	frame.title:SetText(("Enemies (%d)"):format(count))
	frame.empty:SetShown(count == 0)
	frame:SetShown(show and true or false)
	Paint()
end

----------------------------------------------------------------------
-- What the game tells
----------------------------------------------------------------------
local function ReadScores()
	local mine, list, byName = MyFaction(), {}, {}
	for i = 1, GetNumBattlefieldScores() do
		local info = C_PvP.GetScoreInfo(i)
		if info and Readable(info.name) and Readable(info.faction) and Readable(info.classToken) and info.faction ~= mine
			and info.name ~= "" and not info.name:find("[%c;/%[%]|]") then
			for _, class in ipairs(ns.CLASSES) do
				if class.file == info.classToken then
					list[#list + 1] = { name = info.name, class = class.code }
					byName[ns.NameKey(info.name)] = true
				end
			end
		end
	end
	if #list == 0 then return end -- the player is looking at his own team in the scoreboard
	table.sort(list, function(a, b)
		if a.class ~= b.class then return a.class < b.class end
		return a.name < b.name
	end)
	local changed = #list ~= #roster
	for i, enemy in ipairs(list) do changed = changed or enemy.name ~= roster[i].name end
	roster, current = list, byName
	if changed then Apply() end
end

local function Look(unit)
	local key = NameOf(unit)
	if not key or not current[key] then return end
	local level = UnitLevel(unit)
	if Readable(level) and level > 0 then levels[key] = level end
	return key
end

-- Levels come from the enemies that someone of the team sees or targets.
local function Scan()
	Look("target") Look("mouseover")
	for i = 1, GetNumGroupMembers() do Look("raid" .. i .. "target") end
	for _, plate in ipairs(C_NamePlate.GetNamePlates()) do
		local unit = plate.namePlateUnitToken
		if Readable(unit) then Look(unit) end
	end
	-- In battlegrounds, the game gives these units to the flag carriers of both teams.
	wipe(carriers)
	for i = 1, 4 do
		local key = Look("arena" .. i)
		if key then carriers[key] = true end
	end
	Paint()
end

local ticks = 0
local function Tick()
	if not inside then return end
	C_Timer.After(1, Tick)
	ticks = ticks + 1
	if ticks % 5 == 1 then RequestBattlefieldScoreData() end
	Scan()
end

local MATCH_EVENTS = { "UPDATE_BATTLEFIELD_SCORE", "PLAYER_TARGET_CHANGED", "ARENA_OPPONENT_UPDATE" }

function Enemies.CheckZone()
	local _, kind, _, _, _, _, _, map = GetInstanceInfo()
	local now = kind == "pvp"
	if now == inside then return end
	inside, preview, closed = now, false, false
	roster, current = {}, {}
	wipe(levels)
	wipe(carriers)
	ns.enemyMap = nil
	for _, bg in ipairs(ns.BGS) do if bg.maps[map] then ns.enemyMap = bg.key end end
	for _, event in ipairs(MATCH_EVENTS) do
		if inside then frame:RegisterEvent(event) else frame:UnregisterEvent(event) end
	end
	Apply()
	if inside then
		ticks = 0
		Tick()
	end
end

----------------------------------------------------------------------
-- Window
----------------------------------------------------------------------
local EXAMPLE = { { "Aldren Brightshield", "b" }, { "Mirelle Dawnfield", "e" }, { "Torvin Stonebeard", "a" }, { "Kessa Nightwhisper", "d" }, { "Oswin Frostvale", "g" },
	{ "Lyra Moonbrook", "i" }, { "Garrick Ashdown", "h" }, { "Nessa Longbow", "c" }, { "Brom Ironfist", "a" }, { "Elowen Starleaf", "i" } }

-- In a battleground: shows or hides the list. Elsewhere: an example, to choose its place.
function Enemies.Toggle()
	if InCombatLockdown() then
		ns.Print("The game doesn't allow this during a fight.")
		return
	end
	if inside then
		closed = frame:IsShown()
		if not closed then PREADB.enemyList = true end
	else
		preview = not preview
		roster = {}
		wipe(carriers)
		if preview then
			for i, example in ipairs(EXAMPLE) do roster[i] = { name = example[1], class = example[2] } end
			carriers[ns.NameKey(EXAMPLE[6][1])] = true
		end
	end
	Apply()
	ns.Refresh()
end

function Enemies.Apply() Apply() end

function Enemies.Init()
	frame = CreateFrame("Frame", "PREAEnemies", UIParent, "BackdropTemplate")
	Enemies.frame = frame
	frame:SetFrameStrata("MEDIUM")
	frame:SetClampedToScreen(true)
	frame:SetMovable(true)
	frame:EnableMouse(true)
	frame:SetBackdrop(W.BOX)
	frame:SetBackdropColor(0, 0, 0, 0.75)
	frame:SetBackdropBorderColor(0.6, 0.6, 0.6)
	local place = PREADB.enemyPlace or { 20, -220 }
	frame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", place[1], place[2])
	frame:Hide()
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", function(self)
		if not InCombatLockdown() then self:StartMoving() end
	end)
	frame:SetScript("OnDragStop", function(self)
		if InCombatLockdown() then return end
		self:StopMovingOrSizing()
		PREADB.enemyPlace = { self:GetLeft(), self:GetTop() - UIParent:GetHeight() }
	end)
	frame.title = W.Text(frame, "GameFontNormalSmall", 8, 7, WIDTH - 24)
	frame.empty = W.Text(frame, "GameFontDisableSmall", 8, TOP + 2, WIDTH - 8)
	frame.empty:SetText("Waiting for scores...")
	local close = W.CloseButton(frame, 20, Enemies.Toggle)
	close:SetPoint("TOPRIGHT", -2, -2)

	frame.rows = {}
	for i = 1, MAX_ROWS do
		local row = CreateFrame("Button", "PREAEnemy" .. i, frame, "SecureActionButtonTemplate")
		frame.rows[i] = row
		row:SetPoint("TOPLEFT", 4 + math.floor((i - 1) / PER_COLUMN) * WIDTH, -(TOP + (i - 1) % PER_COLUMN * ROW_HEIGHT))
		row:SetSize(WIDTH, ROW_HEIGHT)
		row:RegisterForClicks("LeftButtonUp")
		row:SetAttribute("useOnKeyDown", false)
		row:SetAttribute("type1", "macro")
		row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
		row:GetHighlightTexture():SetBlendMode("ADD")
		row.target = row:CreateTexture(nil, "BACKGROUND")
		row.target:SetAllPoints(row)
		row.target:SetColorTexture(1, 0.82, 0, 0.25)
		row.text = W.Strip(row, "GameFontHighlightSmall", 19, ROW_HEIGHT / 2, WIDTH - 20)
		row.class = W.Strip(row, "GameFontHighlightSmall", 3, ROW_HEIGHT / 2, 14)
		row.flag = W.Texture(row, "OVERLAY", "Interface\\WorldStateFrame\\AllianceFlag", 1, 0, 16, 16)
		row.flag:Hide()
		row:Hide()
	end
	frame:RegisterEvent("PLAYER_ENTERING_WORLD")
	frame:RegisterEvent("PLAYER_REGEN_ENABLED")
	frame:SetScript("OnEvent", function(_, event)
		if event == "PLAYER_ENTERING_WORLD" then
			-- An enemy carries the flag of our own faction.
			local flag = UnitFactionGroup("player") == "Alliance" and "AllianceFlag" or "HordeFlag"
			for _, row in ipairs(frame.rows) do row.flag:SetTexture("Interface\\WorldStateFrame\\" .. flag) end
			Enemies.CheckZone()
		elseif event == "PLAYER_REGEN_ENABLED" then
			if pending then Apply() end
		elseif event == "UPDATE_BATTLEFIELD_SCORE" then
			ReadScores()
		elseif event == "PLAYER_TARGET_CHANGED" then
			Look("target")
			Paint()
		else
			Scan()
		end
	end)
end
