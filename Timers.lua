-- SPDX-License-Identifier: GPL-3.0-only
-- Copyright (C) 2026 Blasco
-- Battleground tools: who holds each base, captures in progress, and who wins when.
local _, ns = ...
local L = ns.L
local W = ns.W
local Timers = {}
ns.Timers = Timers

local WIDTH, ROW_HEIGHT, TOP = 190, 20, 23
local CELL = 18 -- the icons of the map are squares of 18 pixels, 14 in a row, in an image of 256 x 512
local MAX_ROWS = 12
local SCORE_WIDGET = 7467 -- the score bars at the top of the screen
local FLAG_BACK = 23 -- seconds before the flag returns after a capture
local COLORS = { A = { 0.4, 0.65, 1 }, H = { 1, 0.35, 0.3 }, N = { 0.75, 0.75, 0.75 } }
local SIDES = { A = "Alliance", H = "Horde" }

-- rates: points per second with 1, 2, 3... bases. tick: points given at once.
local GAMES = {
	A = { capture = 60, rates = { 10 / 12, 10 / 9, 10 / 6, 10 / 3, 30 }, tick = { 10, 10, 10, 10, 30 } },
	D = { capture = 60, rates = { 1, 1.5, 2, 25 }, tick = { 2, 3, 4, 50 }, flag = true },
	V = { capture = 301, attacksOnly = true, bosses = true }, -- graveyards and towers
}

-- What the icons of the game's map mean, by their place in Minimap/POIIcons
local ICONS = {}
local function Icons(game, neutral, allianceAttack, alliance, hordeAttack, horde)
	local order = neutral
	ICONS[neutral] = { game = game, order = order }
	ICONS[allianceAttack] = { game = game, order = order, side = "A", attack = true }
	ICONS[alliance] = { game = game, order = order, side = "A" }
	ICONS[hordeAttack] = { game = game, order = order, side = "H", attack = true }
	ICONS[horde] = { game = game, order = order, side = "H" }
end
for first = 16, 36, 5 do Icons("AD", first, first + 1, first + 2, first + 3, first + 4) end -- mine, mill, smith, farm, stables
Icons("D", 145, 147, 146, 149, 148) -- cove
Icons("D", 150, 152, 151, 154, 153) -- tower
Icons("D", 217, 218, 215, 219, 216) -- ruins
Icons("V", 8, 4, 15, 14, 13)        -- graveyards
Icons("V", 6, 9, 11, 12, 10)        -- towers and bunkers

-- The bosses of Alterac Valley. During a match the game hides the names of creatures from addons, but not
-- their level: only the generals are elites of level 62, and only the captains are elites of level 61.
local BOSSES = {
	{ side = "A", level = 62, name = "Vanndar" }, { side = "A", level = 61, name = "Balinda" },
	{ side = "H", level = 62, name = "Drek'Thar" }, { side = "H", level = 61, name = "Galvangar" },
}
local BOSS_OLD, BOSS_FORGET = 2, 60 -- seconds: the last known health gets darker, then it is unknown again

local frame
local bg, game                 -- the battleground we are in, and its rules when it has timers
local preview = false
local choice                   -- what the player asked for in this battleground, over the setting
local bases = {}               -- name -> { name, icon, side, attack, ends }
local known = false            -- false until the first look at the map
local score, scored = nil, {}  -- last score, and when each side last got points
local holding = {}             -- how many bases each side had at the last look
local flagBack, carrier, carrierSide
local bossSeen, bossDead = {}, {} -- by place in BOSSES: when we last saw it, and is it dead?

local function Readable(value) return value ~= nil and not (issecretvalue and issecretvalue(value)) end
local function Clock(seconds)
	seconds = math.max(0, math.ceil(seconds - 0.01))
	return ("%d:%02d"):format(seconds / 60, seconds % 60)
end

----------------------------------------------------------------------
-- Who wins if nothing changes? Captures in progress are expected to succeed.
-- Returns the side (nil for a draw), the seconds left and both final scores.
----------------------------------------------------------------------
function Timers.Predict(points, goal, held, captures, rates)
	local a, h, basesA, basesH, now = points[1], points[2], held[1], held[2], 0
	table.sort(captures, function(x, y) return x.left < y.left end)
	for i = 1, #captures + 1 do
		local rateA, rateH = rates[math.min(basesA, #rates)] or 0, rates[math.min(basesH, #rates)] or 0
		local endA = a >= goal and 0 or rateA > 0 and (goal - a) / rateA or math.huge
		local endH = h >= goal and 0 or rateH > 0 and (goal - h) / rateH or math.huge
		local capture = captures[i]
		local span = capture and math.max(0, capture.left - now) or math.huge
		local finish = math.min(endA, endH)
		if finish <= span then
			if finish == math.huge then return end
			local winner = math.abs(endA - endH) > 0.05 and (endA < endH and "A" or "H") or nil
			return winner, now + finish, math.min(goal, a + rateA * finish), math.min(goal, h + rateH * finish)
		end
		a, h, now = a + rateA * span, h + rateH * span, now + span
		if capture.side == "A" then basesA = basesA + 1 else basesH = basesH + 1 end
	end
end

----------------------------------------------------------------------
-- What the game tells
----------------------------------------------------------------------
local function ReadBases()
	local map = C_Map.GetBestMapForUnit("player")
	local ids = map and C_AreaPoiInfo.GetAreaPOIForMap(map)
	if not ids or #ids == 0 then return end
	local now, found = GetTime(), {}
	for _, id in ipairs(ids) do
		local info = C_AreaPoiInfo.GetAreaPOIInfo(map, id)
		local icon = info and Readable(info.name) and Readable(info.textureIndex) and info.textureIndex
		local state = icon and ICONS[icon]
		if state and state.game:find(bg.key, 1, true) then
			local base = bases[info.name]
			if not base or base.icon ~= icon then
				base = { name = info.name, icon = icon, side = state.side, attack = state.attack, order = state.order }
				if state.attack and known then
					base.ends = now + game.capture
				elseif state.attack then -- it started before we came
					local left = C_AreaPoiInfo.GetAreaPOISecondsLeft(id)
					base.ends = Readable(left) and left > 0 and now + left or nil
				end
			end
			found[info.name] = base
		end
	end
	known = true
	bases = found
end

local function ReadScore()
	if not game.rates then return end
	local info = C_UIWidgetManager.GetDoubleStatusBarWidgetVisualizationInfo(SCORE_WIDGET)
	if not (info and Readable(info.leftBarValue) and Readable(info.rightBarValue) and Readable(info.leftBarMax)) or info.leftBarMax <= 0 then
		score = nil
		return
	end
	local now, new = GetTime(), { info.leftBarValue, info.rightBarValue, goal = info.leftBarMax }
	for side = 1, 2 do
		local gain = score and new[side] - score[side] or 0
		if not score or gain ~= 0 then scored[side] = now end
		if game.flag and gain > 65 then flagBack = now + FLAG_BACK end -- bases never give that much at once
	end
	score = new
end

-- The game gives the units arena1 to arena4 to the flag carriers.
local function ReadFlag()
	carrier, carrierSide = nil, nil
	if not game.flag then return end
	for i = 1, 4 do
		local name = ns.Enemies.FullName("arena" .. i)
		if name and name ~= UNKNOWNOBJECT then
			local faction = UnitFactionGroup("arena" .. i)
			carrier = name
			carrierSide = Readable(faction) and (faction == "Alliance" and "A" or faction == "Horde" and "H") or nil
			flagBack = nil
			return
		end
	end
end

----------------------------------------------------------------------
-- Drawing
----------------------------------------------------------------------
local function WinText(now)
	if not game.rates then return "", COLORS.N end
	if not score then return L["Waiting for the score"], COLORS.N end
	local held, captures = { 0, 0 }, {}
	for _, base in pairs(bases) do
		if base.attack then
			if base.ends then captures[#captures + 1] = { side = base.side, left = math.max(0, base.ends - now) } end
		elseif base.side then
			local side = base.side == "A" and 1 or 2
			held[side] = held[side] + 1
		end
	end
	-- Points come in steps: count what is already on its way, one step at most.
	local points = {}
	for side = 1, 2 do
		if held[side] ~= holding[side] then holding[side], scored[side] = held[side], now end -- a new pace starts now
		local count = math.min(held[side], #game.rates)
		local coming = count > 0 and math.min(game.tick[count], game.rates[count] * (now - (scored[side] or now))) or 0
		points[side] = score[side] >= score.goal and score.goal or math.min(score.goal - 0.01, score[side] + coming)
	end
	local winner, left, a, h = Timers.Predict(points, score.goal, held, captures, game.rates)
	if not left then return L["Nobody is scoring"], COLORS.N end
	local final = ("|cff66a6ff%d|r - |cffff594d%d|r"):format(a + 0.5, h + 0.5)
	if left == 0 then return winner and L["%s wins!"]:format(L[SIDES[winner]]) or L["Draw!"], COLORS[winner or "N"], final end
	return winner and L["%s wins in %s"]:format(L[SIDES[winner]], Clock(left)) or L["Draw in %s"]:format(Clock(left)), COLORS[winner or "N"], final
end

-- Which boss is this unit?
local function BossOf(unit)
	local exists, kind, level = UnitExists(unit), UnitClassification(unit), UnitLevel(unit)
	if not (Readable(exists) and exists and Readable(kind) and Readable(level)) or kind ~= "elite" and kind ~= "worldboss" then return end
	if level == -1 and UnitLevel("player") > 51 then level = 62 end -- "??": too high for the player to know
	local side = UnitFactionGroup(unit)
	if not Readable(side) then
		local enemy, mine = UnitCanAttack("player", unit), UnitFactionGroup("player")
		if not Readable(enemy) then return end
		side = enemy and (mine == "Alliance" and "Horde" or "Alliance") or mine
	end
	for i, boss in ipairs(BOSSES) do
		if boss.level == level and SIDES[boss.side] == side then return i end
	end
end

local function LookAtBoss(unit)
	local i = BossOf(unit)
	if not i or bossDead[i] then return end
	local visible = UnitIsVisible(unit)
	if not (Readable(visible) and visible) then return end
	local row = frame.bosses[i]
	local shown, dead = ns.Enemies.ShowHealth(unit, row.bar, row.time)
	if shown then bossSeen[i], bossDead[i] = GetTime(), dead end
end

-- We only know the health of a boss while someone of the team is next to it and looks at it.
local function ReadBosses()
	if not game.bosses or not frame:IsShown() then return end
	for i = 1, GetNumGroupMembers() do LookAtBoss("raid" .. i .. "target") end
	for _, plate in ipairs(C_NamePlate.GetNamePlates()) do
		local unit = plate.namePlateUnitToken
		if Readable(unit) then LookAtBoss(unit) end
	end
	LookAtBoss("mouseover")
	LookAtBoss("target")
end

local function PaintBosses(now)
	for i, row in ipairs(frame.bosses) do
		row:SetShown(game.bosses or false)
		local age = now - (bossSeen[i] or -BOSS_FORGET)
		local known = bossDead[i] or age < BOSS_FORGET
		if not known then row.time:SetText("-") end
		row.bar:SetShown(known)
		row:SetAlpha((bossDead[i] or known and age >= BOSS_OLD) and 0.6 or 1)
	end
end

local function Fill(row, icon, text, color, time, part)
	local x, y = icon % 14 * CELL, math.floor(icon / 14) * CELL
	row.icon:SetTexCoord(x / 256, (x + CELL) / 256, y / 512, (y + CELL) / 512)
	row.text:SetText(text)
	row.text:SetTextColor(color[1], color[2], color[3])
	row.time:SetText(time)
	row.bar:SetShown(part ~= nil)
	if part then
		row.bar:SetStatusBarColor(color[1] * 0.6, color[2] * 0.6, color[3] * 0.6)
		row.bar:SetValue(part)
	end
	row:Show()
end

local function Paint()
	if not frame:IsShown() then return end
	local now, list = GetTime(), {}
	for _, base in pairs(bases) do
		if base.attack or not game.attacksOnly then list[#list + 1] = base end
	end
	table.sort(list, function(x, y)
		if game.attacksOnly and x.ends ~= y.ends then return (x.ends or 0) < (y.ends or 0) end
		if x.order ~= y.order then return x.order < y.order end
		return x.name < y.name
	end)
	local count = math.min(#list, MAX_ROWS - 1)
	for i = 1, count do
		local base = list[i]
		local left = base.ends and math.max(0, base.ends - now)
		Fill(frame.rows[i], base.icon, base.name, COLORS[base.side or "N"],
			base.attack and (left and Clock(left) or "?") or "", base.attack and (left and left / game.capture or 1) or nil)
	end
	if game.flag then
		count = count + 1
		if flagBack and now >= flagBack then flagBack = nil end
		Fill(frame.rows[count], carrierSide == "A" and 43 or carrierSide == "H" and 44 or 45, carrier and L["Flag"] .. ": " .. carrier or L["Flag"],
			COLORS[carrierSide or "N"], flagBack and Clock(flagBack - now) or "", flagBack and (flagBack - now) / FLAG_BACK or nil)
	end
	for i = count + 1, MAX_ROWS do frame.rows[i]:Hide() end

	local text, color, final = WinText(now)
	if game.attacksOnly then text = count == 0 and L["Nothing under attack"] or L["Under attack"] end
	frame.win:SetText(text)
	frame.win:SetTextColor(color[1], color[2], color[3])
	frame.final:SetText(final and L["Final score:"] .. " " .. final or "")
	local top = TOP + (game.attacksOnly and 19 or 36)
	PaintBosses(now)
	local first = game.bosses and #BOSSES * ROW_HEIGHT + 4 or 0 -- the bosses come before the rest
	top = top + first
	frame.win:ClearAllPoints()
	frame.win:SetPoint("TOPLEFT", 8, -(TOP + first))
	for i = 1, count do
		frame.rows[i]:ClearAllPoints()
		frame.rows[i]:SetPoint("TOPLEFT", 5, -(top + (i - 1) * ROW_HEIGHT))
	end
	frame:SetSize(WIDTH + 10, top + count * ROW_HEIGHT + 6)
end

----------------------------------------------------------------------
-- When to show it
----------------------------------------------------------------------
local function Wanted()
	if preview then return true end
	if not game then return false end
	if choice ~= nil then return choice end
	return PREADB.timers
end

local running = false
local function Tick()
	running = game ~= nil
	if not running then return end
	C_Timer.After(0.2, Tick)
	if not preview then
		ReadBases()
		ReadScore()
		ReadFlag()
		ReadBosses()
	end
	Paint()
end

local function Apply()
	frame:SetShown(Wanted() and true or false)
	if game and not running then Tick() else Paint() end
end

local function Reset(newGame)
	game, known, score, scored = newGame, false, nil, {}
	bossSeen, bossDead = {}, {}
	bases, holding, flagBack, carrier, carrierSide = {}, {}, nil, nil, nil
end

local function CheckZone()
	local name, kind, _, _, _, _, _, map = GetInstanceInfo()
	local now
	if kind == "pvp" then
		for _, battleground in ipairs(ns.BGS) do
			if battleground.maps[map] then now = battleground end
		end
		now = now or ns.BG[ns.BGFromText(name) or ""]
	end
	if now == bg and not (now and preview) then return end
	bg, preview, choice = now, false, nil
	Reset(bg and GAMES[bg.key])
	if game then frame:RegisterEvent("AREA_POIS_UPDATED") else frame:UnregisterEvent("AREA_POIS_UPDATED") end
	Apply()
end

-- An example, to choose the place and the size of the window
local function StartPreview()
	Reset(GAMES.D)
	local now = GetTime()
	for name, example in pairs({ Camp = { 33 }, Ruins = { 216 }, ["Abandoned Tower"] = { 152, 42 }, ["Shipwreck Cove"] = { 148 } }) do
		local state = ICONS[example[1]]
		bases[name] = { name = L[name], icon = example[1], side = state.side, attack = state.attack, order = state.order, ends = example[2] and now + example[2] }
	end
	score, scored = { 1240, 1310, goal = 2000 }, { now, now }
	carrier, carrierSide = "Lyra Moonbrook", "A"
end

function Timers.Toggle()
	if bg and not game then
		ns.Print(L["There is nothing to time in Warsong Gulch: the flag carrier is in the enemy list (/preaen)."])
		return
	end
	if bg then
		choice = not frame:IsShown()
	else
		preview = not preview
		if preview then StartPreview() else Reset(nil) end
	end
	Apply()
end

-- Screen pixels in one unit of a frame
local function Pixels(of)
	local _, height = GetPhysicalScreenSize()
	return of:GetEffectiveScale() * height / 768
end

-- These icons are tiny: they are only sharp when each of their pixels covers a whole number of screen pixels.
local function FitIcons()
	local pixels = Pixels(frame)
	local size = math.max(1, math.floor((ROW_HEIGHT + 0.5) * pixels / CELL)) * CELL / pixels
	for _, rows in ipairs({ frame.rows, frame.bosses }) do
		for _, row in ipairs(rows) do
			row.icon:SetSize(size, size)
			row.icon:SetPoint("TOPLEFT", (ROW_HEIGHT - size) / 2, -(ROW_HEIGHT - size) / 2)
		end
	end
end

function Timers.Resize()
	frame:Resize()
	FitIcons()
end

-- A setting changed
function Timers.OnSetting()
	choice = nil
	Apply()
end

function Timers.Init()
	frame = W.Floating("PREATimers", "timer", { 190, -220 }, L["Timers"], WIDTH + 10, Timers.Toggle)
	-- The smallest window is drawn around icons of exactly 18 pixels.
	function frame.smallest() return math.min(1.5, 1 / Pixels(UIParent)) end
	Timers.frame = frame
	frame.win = W.Text(frame, "GameFontHighlightOutline", 8, TOP, WIDTH - 6)
	frame.final = W.Text(frame, "GameFontHighlightOutline", 8, TOP + 16, WIDTH - 6)
	frame.rows, frame.bosses = {}, {}
	for i = 1, MAX_ROWS + #BOSSES do
		local row = CreateFrame("Frame", nil, frame)
		if i <= MAX_ROWS then frame.rows[i] = row else frame.bosses[i - MAX_ROWS] = row end
		row:SetSize(WIDTH, ROW_HEIGHT)
		row.icon = W.Texture(row, "ARTWORK", "Interface\\Minimap\\POIIcons", 0, 0, CELL, CELL)
		row.icon:SetTexture("Interface\\Minimap\\POIIcons", nil, nil, "NEAREST")
		local bar = CreateFrame("StatusBar", nil, row)
		row.bar = bar
		bar:SetPoint("TOPLEFT", 22, -2)
		bar:SetSize(WIDTH - 22, ROW_HEIGHT - 4)
		bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
		bar:SetMinMaxValues(0, 1)
		local over = CreateFrame("Frame", nil, row) -- the texts stay above the bar
		over:SetAllPoints(row)
		over:SetFrameLevel(bar:GetFrameLevel() + 1)
		row.text = W.Text(over, "GameFontHighlightOutline", 25, 3, WIDTH - 64)
		row.time = W.Text(over, "GameFontHighlightOutline", WIDTH - 41, 3, 38, "RIGHT")
		row:Hide()
	end
	for i, row in ipairs(frame.bosses) do
		local boss = BOSSES[i]
		row:SetPoint("TOPLEFT", 5, -(TOP + (i - 1) * ROW_HEIGHT))
		Fill(row, boss.side == "A" and 43 or 44, L[boss.name], COLORS[boss.side], "", 1)
		row:Hide()
	end
	-- Without a background, only the texts and the icons are left.
	function frame:OnFade(strength)
		for _, rows in ipairs({ self.rows, self.bosses }) do
			for _, row in ipairs(rows) do row.bar:SetAlpha(strength) end
		end
	end
	frame:Fade()
	Timers.Resize()
	frame:RegisterEvent("UI_SCALE_CHANGED")
	frame:RegisterEvent("DISPLAY_SIZE_CHANGED")
	frame:RegisterEvent("PLAYER_ENTERING_WORLD")
	frame:SetScript("OnEvent", function(_, event)
		if event == "PLAYER_ENTERING_WORLD" then
			CheckZone()
			Timers.Resize()
		elseif event == "UI_SCALE_CHANGED" or event == "DISPLAY_SIZE_CHANGED" then
			Timers.Resize()
		elseif game and not preview then
			ReadBases()
			Paint()
		end
	end)
end
