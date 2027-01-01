-- SPDX-License-Identifier: GPL-3.0-only
-- Copyright (C) 2026 Blasco
-- Battleground tools: the enemy team in a small window, with health bars. A click targets the player.
local _, ns = ...
local L = ns.L
local W = ns.W
local Enemies = {}
ns.Enemies = Enemies

local WIDTH, ROW_HEIGHT, TOP = 142, 18, 22
local PERCENT = 36 -- added to the width when the health is also written
local MAX_ROWS = 15 -- not for Alterac Valley: 40 players are too many
local SEEN, FORGET = 2, 30 -- seconds: the bar gets darker, then full again
local frame, menu
local inside, preview = false, false
local percent = false -- is the window drawn with the health in percent?
local size -- 10 or 15 players, nil when this battleground has no list
local choice -- what the player asked for in this battleground, over the settings
local roster = {}  -- who the scoreboard shows: { name, class }, sorted
local current = {} -- the same, by name
local seen = {}    -- name -> when we last saw this player
local rowOf = {}   -- name -> row
local carriers = {}
local pending = false -- something must wait for the end of the fight

local function Secret(value) return issecretvalue and issecretvalue(value) or false end
local function Readable(value) return not Secret(value) and value ~= nil end

function Enemies.FullName(unit)
	local name, surname = UnitName(unit)
	if not Readable(name) then return end
	if Readable(surname) and surname ~= "" then
		name = name .. (Constants and Constants.CharacterNameSeparatorConsts.CHARACTERNAME_SURNAME_SEPARATOR or " ") .. surname
	end
	return name
end

local function NameOf(unit)
	local name = Enemies.FullName(unit)
	return name and ns.NameKey(name)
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
local function PaintName(row)
	local items = { { row.enemy.name, 1, 1, 1, gap = 3, keep = row.carrier and 14 or 0 } }
	if row.carrier then items[2] = { file = "Interface\\WorldStateFrame\\" .. ns.enemyFlag } end
	row.text:Set(items, 14)
end

-- The game turns the health into this number. A living player never shows 0%: the last half percent is written 1%.
local toPercent = C_CurveUtil.CreateCurve()
toPercent:SetType(Enum.LuaCurveType.Linear)
toPercent:AddPoint(0, 0.51)
toPercent:AddPoint(1, 100)

-- Health may be a secret value: an addon can show it in a bar and in a text, but not read it.
-- Returns true when there was something to show. "text" is optional.
function Enemies.ShowHealth(unit, bar, text)
	local dead = UnitIsDeadOrGhost(unit)
	if Readable(dead) and dead then
		bar:SetValue(0)
		if text then text:SetText(L["Dead"]) end
		return true, true
	end
	local ok, health = pcall(UnitHealthPercent, unit, true)
	if not ok or not Secret(health) and health == nil then return false end
	bar:SetValue(health)
	if text then pcall(function() text:SetFormattedText("%.0f%%", UnitHealthPercent(unit, true, toPercent)) end) end
	return true
end

local function Paint()
	if not frame:IsShown() then return end
	local target, now = NameOf("target"), GetTime()
	for key, row in pairs(rowOf) do
		local age = preview and 0 or now - (seen[key] or -FORGET)
		if age >= FORGET then
			row.bar:SetValue(1)
			row.percent:SetText("") -- unknown
		end
		row.percent:SetAlpha(age < SEEN and 1 or 0.5)
		local r, g, b = W.ClassColor(row.enemy.class)
		local light = age < SEEN and 0.85 or 0.4
		row.bar:SetStatusBarColor(r * light, g * light, b * light)
		row.back:SetColorTexture(r * 0.15, g * 0.15, b * 0.15, frame.strength)
		row.target:SetShown(target == key)
		row:SetAlpha((preview or current[key]) and 1 or 0.35) -- left during the fight
		local carrier = carriers[key] or false
		if carrier ~= row.carrier then
			row.carrier = carrier
			PaintName(row)
		end
	end
end

-- Only the leader and the assistants of the battleground group can set a target for everyone.
local function CanSend()
	local instance = LE_PARTY_CATEGORY_INSTANCE
	if not IsInGroup(instance) then return false end
	return UnitIsGroupLeader("player", instance) or UnitIsGroupAssistant("player", instance)
end

local function PriorityText(name)
	local text = ns.SentText("priorityText", ns.PRIORITY_TEXT):gsub("[%c|]", "")
	if not text:find("{name}", 1, true) then text = text .. " {name}" end
	return (text:gsub("{name}", function() return name end))
end

-- What each choice of the right-click menu does for this player
local function SetActions(row, enemy)
	local name = enemy and not preview and enemy.name
	local target = name and "/targetexact " .. name
	row:SetAttribute("macrotext1", target or nil)
	row:SetAttribute("enemy", enemy and enemy.name or nil)
	row:SetAttribute("do-target", target or "")
	-- The focus is set through the target, so that only the exact name can match.
	row:SetAttribute("do-focus", name and "/cleartarget\n" .. target .. "\n/focus [@target,exists]\n/targetlasttarget" or "")
	row:SetAttribute("do-send", name and (SLASH_INSTANCE_CHAT1 or "/i") .. " " .. PriorityText(name) or "")
end

local function Wanted()
	if preview then return true end
	if not inside or not size then return false end
	if choice ~= nil then return choice end
	return PREADB.enemyList and PREADB["enemy" .. size]
end

local function Apply()
	if InCombatLockdown() then
		pending = true
		Paint()
		return
	end
	pending = false
	if frame.size ~= PREADB.enemySize then frame:Resize() end
	percent = PREADB.enemyPercent
	local width = WIDTH + (percent and PERCENT or 0)
	local count = math.min(#roster, MAX_ROWS)
	wipe(rowOf)
	menu:Hide()
	menu.send:SetEnabled(preview or CanSend())
	for i, row in ipairs(frame.rows) do
		local enemy = roster[i]
		row.enemy = enemy
		SetActions(row, enemy)
		row:SetShown(enemy ~= nil)
		row:SetWidth(width)
		row.target:SetWidth(width - 17)
		row.bar:SetWidth(width - 19)
		row.percent:SetShown(percent)
		row.percent:SetText("")
		if enemy then
			rowOf[ns.NameKey(enemy.name)] = row
			row.carrier = carriers[ns.NameKey(enemy.name)] or false
			row.class:Set({ { icon = enemy.class } }, 14)
			row.bar:SetValue(enemy.health or 1) -- the next look, a moment later, gives the real one
			if enemy.health then row.percent:SetText(enemy.health > 0 and ("%d%%"):format(100 * enemy.health + 0.5) or L["Dead"]) end
			PaintName(row)
		end
	end
	frame:SetSize(width + 8, TOP + math.max(1, count) * ROW_HEIGHT + 5)
	frame.title:SetText(L["Enemies (%d)"]:format(count))
	frame.empty:SetShown(count == 0)
	frame:SetShown(Wanted() and true or false)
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

-- Health is a secret value during a match: an addon may display it in a bar, but not read it.
local function Look(unit)
	local key = NameOf(unit)
	if not key or not current[key] then return end
	local row = rowOf[key]
	local visible = UnitIsVisible(unit)
	if row and Readable(visible) and visible then
		if Enemies.ShowHealth(unit, row.bar, percent and row.percent) then seen[key] = GetTime() end
	end
	return key
end

-- Only enemies that someone of the team sees or targets have a health we can show.
local function Scan()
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
	Look("mouseover") Look("target")
	Paint()
end

local ticks, running = 0, false
local function Tick()
	running = inside and size ~= nil
	if not running then return end
	C_Timer.After(0.25, Tick)
	ticks = ticks + 1
	if ticks % 20 == 1 then RequestBattlefieldScoreData() end
	if frame:IsShown() then Scan() end
end

local MATCH_EVENTS = { "UPDATE_BATTLEFIELD_SCORE", "PLAYER_TARGET_CHANGED", "ARENA_OPPONENT_UPDATE", "GROUP_ROSTER_UPDATE", "PARTY_LEADER_CHANGED" }

function Enemies.CheckZone()
	local _, kind, _, _, players, _, _, map = GetInstanceInfo()
	local now = kind == "pvp"
	if now == inside then return end
	inside, preview, choice, size = now, false, nil, nil
	roster, current = {}, {}
	wipe(seen)
	wipe(carriers)
	if inside then
		for _, bg in ipairs(ns.BGS) do
			if bg.maps[map] then players = bg.key == "V" and 40 or bg.max end
		end
		size = players <= 10 and 10 or players <= 15 and 15 or nil
	end
	for _, event in ipairs(MATCH_EVENTS) do
		if size then frame:RegisterEvent(event) else frame:UnregisterEvent(event) end
	end
	Apply()
	if size and not running then
		ticks = 0
		Tick()
	end
end

----------------------------------------------------------------------
-- Window
----------------------------------------------------------------------
local EXAMPLE = { { "Aldren Brightshield", "b", 1 }, { "Mirelle Dawnfield", "e", 0.35 }, { "Torvin Stonebeard", "a", 0.8 }, { "Kessa Nightwhisper", "d", 0.55 },
	{ "Oswin Frostvale", "g", 0.2 }, { "Lyra Moonbrook", "i", 0.7 }, { "Garrick Ashdown", "h", 0 }, { "Nessa Longbow", "c", 1 }, { "Brom Ironfist", "a", 0.45 }, { "Elowen Starleaf", "i", 0.9 } }

-- In a battleground: shows or hides the list. Elsewhere: an example, to choose its place.
function Enemies.Toggle()
	if InCombatLockdown() then
		ns.Print(L["The game doesn't allow this during a fight."])
		return
	end
	if inside then
		if not size then
			ns.Print(L["There is no enemy list in Alterac Valley."])
			return
		end
		choice = not frame:IsShown()
	else
		preview = not preview
		roster = {}
		wipe(carriers)
		if preview then
			for i, example in ipairs(EXAMPLE) do roster[i] = { name = example[1], class = example[2], health = example[3] } end
			carriers[ns.NameKey(EXAMPLE[6][1])] = true
		end
	end
	Apply()
end

Enemies.Apply, Enemies.Resize = Apply, Apply -- in a fight, the new size waits for its end

-- A setting changed
function Enemies.OnSetting()
	choice = nil
	Apply()
end

ns.enemyFlag = "HordeFlag"

-- The right-click menu. Targeting is only allowed to secure buttons, and only the game's own
-- restricted code may open a menu of such buttons during a fight: hence these small scripts.
local OPEN = [[
	if button ~= "RightButton" then
		owner:Hide()
		return
	end
	local name = self:GetAttribute("enemy")
	if not name or owner:IsShown() and owner:GetAttribute("enemy") == name then
		owner:Hide()
		return false
	end
	owner:SetAttribute("enemy", name)
	owner:GetFrameRef("target"):SetAttribute("macrotext1", self:GetAttribute("do-target"))
	owner:GetFrameRef("focus"):SetAttribute("macrotext1", self:GetAttribute("do-focus"))
	owner:GetFrameRef("send"):SetAttribute("macrotext1", self:GetAttribute("do-send"))
	owner:ClearAllPoints()
	owner:SetPoint("TOPLEFT", self, "BOTTOMLEFT", 18, 2)
	owner:Show()
	owner:UnregisterAutoHide()
	owner:RegisterAutoHide(1.5)
	owner:AddToAutoHide(self)
	owner:CallMethod("ShowName")
	return false
]]

local function CreateMenu()
	menu = CreateFrame("Frame", "PREAEnemyMenu", frame, "SecureHandlerBaseTemplate")
	Enemies.menu = menu
	menu:SetFrameStrata("DIALOG")
	menu:SetClampedToScreen(true)
	menu:EnableMouse(true)
	menu:SetSize(136, 92)
	local back = CreateFrame("Frame", nil, menu, "BackdropTemplate")
	back:SetAllPoints(menu)
	back:SetBackdrop(W.BOX)
	back:SetBackdropColor(0.03, 0.03, 0.03, 1)
	back:SetBackdropBorderColor(0.6, 0.6, 0.6)
	local title = W.Text(back, "GameFontNormalSmall", 9, 8, 118)
	function menu:ShowName() title:SetText(self:GetAttribute("enemy")) end
	for i, choice in ipairs({ { "target", L["Target"] }, { "focus", L["Set Focus"] }, { "send", L["Send target priority"] }, { "cancel", L["Cancel"] } }) do
		local b = CreateFrame("Button", "PREAEnemyMenu" .. i, menu, "SecureActionButtonTemplate")
		menu[choice[1]] = b
		b:SetPoint("TOPLEFT", 5, -(22 + (i - 1) * 16))
		b:SetSize(126, 16)
		b:SetFrameLevel(menu:GetFrameLevel() + 5)
		b:RegisterForClicks("LeftButtonUp")
		b:SetAttribute("useOnKeyDown", false)
		b:SetAttribute("type1", choice[1] ~= "cancel" and "macro" or nil)
		b:SetNormalFontObject("GameFontHighlightSmall")
		b:SetDisabledFontObject("GameFontDisableSmall")
		b:SetText(choice[2])
		b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
		b:GetHighlightTexture():SetBlendMode("ADD")
		menu:SetFrameRef(choice[1], b)
		menu:WrapScript(b, "OnClick", "return nil, true", "owner:Hide()") -- closes after the action
	end
	menu:Hide()
end

function Enemies.Init()
	frame = W.Floating("PREAEnemies", "enemy", { 20, -220 }, L["Enemies"], WIDTH + 8, Enemies.Toggle)
	Enemies.frame = frame
	frame.empty = W.Text(frame, "GameFontDisableSmall", 8, TOP + 2, WIDTH - 8)
	frame.empty:SetText(L["Waiting for scores..."])
	frame.OnFade = Paint -- the dark part of the bars fades with the window

	CreateMenu()
	frame.rows = {}
	for i = 1, MAX_ROWS do
		local row = CreateFrame("Button", "PREAEnemy" .. i, frame, "SecureActionButtonTemplate")
		frame.rows[i] = row
		row:SetPoint("TOPLEFT", 4, -(TOP + (i - 1) * ROW_HEIGHT))
		row:SetSize(WIDTH, ROW_HEIGHT)
		row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
		row:SetAttribute("useOnKeyDown", false)
		row:SetAttribute("type1", "macro")
		row.class = W.Strip(row, "GameFontHighlightSmall", 1, ROW_HEIGHT / 2, 16)
		row.target = W.Texture(row, "BACKGROUND", nil, 17, 0, WIDTH - 17, ROW_HEIGHT) -- a golden edge around the bar
		row.target:SetColorTexture(1, 0.82, 0, 1)
		row.target:Hide()
		local bar = CreateFrame("StatusBar", nil, row)
		row.bar = bar
		bar:SetPoint("TOPLEFT", 18, -1)
		bar:SetSize(WIDTH - 19, ROW_HEIGHT - 2)
		bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
		bar:SetMinMaxValues(0, 1)
		bar:SetValue(1)
		row.back = bar:CreateTexture(nil, "BACKGROUND")
		row.back:SetAllPoints(bar)
		row.text = W.Strip(bar, "GameFontHighlightSmallOutline", 4, ROW_HEIGHT / 2 - 1, WIDTH - 25)
		row.percent = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmallOutline")
		row.percent:SetPoint("RIGHT", -3, 0)
		row.percent:SetWidth(PERCENT)
		row.percent:SetJustifyH("RIGHT")
		row.percent:SetWordWrap(false)
		local glow = bar:CreateTexture(nil, "OVERLAY")
		glow:SetAllPoints(bar)
		glow:SetColorTexture(1, 1, 1, 0.15)
		glow:Hide()
		row:SetScript("OnEnter", function() glow:Show() end)
		row:SetScript("OnLeave", function() glow:Hide() end)
		menu:WrapScript(row, "OnClick", OPEN)
		row:Hide()
	end
	frame:RegisterEvent("PLAYER_ENTERING_WORLD")
	frame:RegisterEvent("PLAYER_REGEN_ENABLED")
	frame:SetScript("OnEvent", function(_, event)
		if event == "PLAYER_ENTERING_WORLD" then
			-- An enemy carries the flag of our own faction.
			ns.enemyFlag = UnitFactionGroup("player") == "Alliance" and "AllianceFlag" or "HordeFlag"
			Enemies.CheckZone()
		elseif event == "PLAYER_REGEN_ENABLED" then
			if pending then Apply() end
		elseif event == "UPDATE_BATTLEFIELD_SCORE" then
			ReadScores()
		elseif event == "PLAYER_TARGET_CHANGED" then
			Look("target")
			Paint()
		elseif event == "GROUP_ROSTER_UPDATE" or event == "PARTY_LEADER_CHANGED" then
			if InCombatLockdown() then pending = true else menu.send:SetEnabled(CanSend()) end
		else
			Scan()
		end
	end)
end
