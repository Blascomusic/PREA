-- SPDX-License-Identifier: GPL-3.0-only
-- Copyright (C) 2026 Blasco
-- Battleground tools: the buffs you still miss, among those the classes of your team can give.
-- Only before the battleground starts.
local _, ns = ...
local L = ns.L
local W = ns.W
local Buffs = {}
ns.Buffs = Buffs

local WIDTH, ROW_HEIGHT, TOP = 166, 19, 23
-- Long buffs that every player of the class can give to everyone. "spells": any of them will do,
-- whatever its rank, because the game is asked for the name. The first one gives the icon.
local LIST = {
	{ class = "PRIEST", spells = { 1243, 21562 } },  -- Power Word: Fortitude, Prayer of Fortitude
	{ class = "MAGE", spells = { 1459, 23028 } },    -- Arcane Intellect, Arcane Brilliance
	{ class = "DRUID", spells = { 1126, 21849 } },   -- Mark of the Wild, Gift of the Wild
	{ class = "PALADIN", label = L["Paladin blessing"], -- Might, Wisdom, Kings, Light, Sanctuary and the greater ones
		spells = { 19740, 19742, 20217, 19977, 20911, 25782, 25894, 25898, 25890, 25899 } },
}
local EXAMPLE = { PRIEST = true, MAGE = true, PALADIN = true }

local frame
local lobby, preview = false, false
local choice -- what the player asked for in this battleground, over the setting

local function Secret(value) return issecretvalue and issecretvalue(value) or false end

-- In a battleground that has not started yet?
local function InLobby()
	local _, kind = GetInstanceInfo()
	if kind ~= "pvp" then return false end
	local state = C_PvP.GetActiveMatchState()
	return not Secret(state) and state < Enum.PvPMatchState.Engaged
end

-- The classes of the team, the player included
local function Classes()
	local found = {}
	local function Add(unit)
		local _, file = UnitClass(unit)
		if not Secret(file) and file then found[file] = true end
	end
	Add("player")
	local raid = IsInRaid()
	for i = 1, GetNumGroupMembers() do Add((raid and "raid" or "party") .. i) end
	return found
end

-- true, false, or nil when the game hides the answer
local function Has(buff)
	local hidden = false
	for _, id in ipairs(buff.spells) do
		local name = C_Spell.GetSpellName(id)
		if name then
			local ok, aura = pcall(C_UnitAuras.GetAuraDataBySpellName, "player", name, "HELPFUL")
			if ok and (Secret(aura) or aura ~= nil) then return true end
			if not ok or C_Secrets and C_Secrets.ShouldSpellAuraBeSecret(id) then hidden = true end
		end
	end
	if hidden then return nil end
	return false
end

local function Wanted()
	if preview then return true end
	if not lobby then return false end
	if choice ~= nil then return choice end
	return PREADB.buffs
end

local function Paint()
	frame:SetShown(Wanted() and true or false)
	if not frame:IsShown() then return end
	local classes, count, hidden = preview and EXAMPLE or Classes(), 0, false
	for _, buff in ipairs(LIST) do
		local name = C_Spell.GetSpellName(buff.spells[1]) -- nothing when the game has no such spell
		if name and classes[buff.class] then
			local has = not preview and Has(buff)
			if preview then has = false end
			if has == nil then hidden = true end
			if has == false then
				count = count + 1
				local row = frame.rows[count]
				row.icon:SetTexture(C_Spell.GetSpellTexture(buff.spells[1]))
				row.text:SetText(buff.label or name)
				row.text:SetTextColor(W.ClassColor(ns.CLASS_BY_FILE[buff.class].code))
				row:Show()
			end
		end
	end
	for i = count + 1, #frame.rows do frame.rows[i]:Hide() end
	frame.empty:SetShown(count == 0)
	frame.empty:SetText(hidden and L["Hidden by the game for now"] or L["Nothing missing"])
	frame:SetSize(WIDTH + 8, TOP + math.max(1, count) * ROW_HEIGHT + 5)
end

local running = false
local function Tick()
	running = lobby
	if not running then return end
	C_Timer.After(1, Tick)
	lobby = InLobby()
	Paint()
end

function Buffs.CheckZone()
	local now = InLobby()
	if now and not lobby then preview, choice = false, nil end
	lobby = now
	if lobby and not running then Tick() else Paint() end
end

-- Before a battleground: shows or hides the window. Elsewhere: an example, to choose its place.
function Buffs.Toggle()
	local _, kind = GetInstanceInfo()
	if lobby then
		choice = not frame:IsShown()
	elseif kind == "pvp" and not preview then
		ns.Print(L["Missing buffs are only shown before the battleground starts."])
		return
	else
		preview = not preview
	end
	Paint()
end

function Buffs.Resize() frame:Resize() end

-- A setting changed
function Buffs.OnSetting()
	choice = nil
	Paint()
end

function Buffs.Init()
	frame = W.Floating("PREABuffs", "buff", { 400, -220 }, L["Missing buffs"], WIDTH + 8, Buffs.Toggle)
	Buffs.frame = frame
	frame.empty = W.Text(frame, "GameFontHighlightSmallOutline", 8, TOP + 3, WIDTH - 8)
	frame.rows = {}
	for i = 1, #LIST do
		local row = CreateFrame("Frame", nil, frame)
		frame.rows[i] = row
		row:SetPoint("TOPLEFT", 6, -(TOP + (i - 1) * ROW_HEIGHT))
		row:SetSize(WIDTH - 4, ROW_HEIGHT)
		row.icon = W.Texture(row, "ARTWORK", nil, 0, 1, 16, 16, 0.08, 0.92, 0.08, 0.92)
		row.text = W.Text(row, "GameFontHighlightSmallOutline", 21, 4, WIDTH - 28)
		row:Hide()
	end
	frame:RegisterEvent("PLAYER_ENTERING_WORLD")
	frame:RegisterEvent("PVP_MATCH_STATE_CHANGED")
	frame:RegisterUnitEvent("UNIT_AURA", "player")
	frame:SetScript("OnEvent", function(_, event)
		if event ~= "UNIT_AURA" then Buffs.CheckZone() elseif lobby then Paint() end
	end)
end
