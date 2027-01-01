-- SPDX-License-Identifier: GPL-3.0-only
-- Copyright (C) 2026 Blasco
-- Battleground tools: one click tells the battleground chat who needs help and what is safe.
-- Addons may not write in the chat during a match, but a click on a secure button may run "/i ...",
-- like a macro. Nothing is ever sent without a click.
local _, ns = ...
local L = ns.L
local W = ns.W
local Calls = {}
ns.Calls = Calls

local WIDTH, ROW_HEIGHT, TOP = 218, 21, 23
local FLAG = { "Flag carrier", "FC" }
-- What the window shows, and the short English name for the chat when there is one.
-- "inc" and "safe" are the same in every language: players know them. Only the names are translated.
local PLACES = {
	W = { FLAG },
	A = { { "Stables" }, { "Lumber Mill" }, { "Blacksmith" }, { "Gold Mine" }, { "Farm" } },
	D = { { "Camp" }, { "Ruins" }, { "Abandoned Tower" }, { "Shipwreck Cove" }, FLAG },
}
local MAX_ROWS = 5

local frame
local bg             -- the battleground we are in
local inside, preview = false, false
local choice         -- what the player asked for in this battleground, over the setting
local pending = false -- something must wait for the end of the fight

local function Wanted()
	if preview then return true end
	if not bg or not PLACES[bg.key] then return false end
	if choice ~= nil then return choice end
	return PREADB.calls
end

local function SetCall(button, text)
	button.call = text
	button:SetAttribute("macrotext1", not preview and text and (SLASH_INSTANCE_CHAT1 or "/i") .. " " .. text or nil)
end

-- The buttons are secure: the game forbids addons to show, hide, move or change them during a fight.
local function Apply()
	if InCombatLockdown() then
		pending = true
		return
	end
	pending = false
	if frame.size ~= PREADB.callSize then frame:Resize() end
	local places = PLACES[preview and "D" or bg and bg.key] or {}
	for i, row in ipairs(frame.rows) do
		local place = places[i]
		row:SetShown(place ~= nil)
		if place then
			local name = ns.Say(place[1])
			local short = name == place[1] and place[2]
			row.text:SetText(L[place[1]])
			SetCall(row.inc, short and "inc on " .. short or "inc " .. name)
			SetCall(row.safe, (short or name) .. " safe")
		else
			SetCall(row.inc)
			SetCall(row.safe)
		end
	end
	frame:SetSize(WIDTH + 8, TOP + math.max(1, #places) * ROW_HEIGHT + 5)
	frame:SetShown(Wanted() and true or false)
end
Calls.Resize = Apply

function Calls.CheckZone()
	local _, kind, _, _, _, _, _, map = GetInstanceInfo()
	local now = kind == "pvp"
	if now == inside then return end
	inside, preview, choice, bg = now, false, nil, nil
	if inside then
		for _, battleground in ipairs(ns.BGS) do
			if battleground.maps[map] then bg = battleground end
		end
	end
	Apply()
end

-- In a battleground: shows or hides the window. Elsewhere: an example, to choose its place.
function Calls.Toggle()
	if InCombatLockdown() then
		ns.Print(L["The game doesn't allow this during a fight."])
		return
	end
	if inside then
		if not bg or not PLACES[bg.key] then
			ns.Print(L["There are no calls for this battleground."])
			return
		end
		choice = not frame:IsShown()
	else
		preview = not preview
	end
	Apply()
end

-- A setting changed
function Calls.OnSetting()
	choice = nil
	Apply()
end

local function CreateCall(row, text, x, width)
	local b = W.Button(row, text, x, 1, width, 19, function(self)
		if preview then ns.Print(L["Example, nothing was sent:"] .. " " .. self.call) end
	end, "SecureActionButtonTemplate")
	b:RegisterForClicks("LeftButtonUp")
	b:SetAttribute("useOnKeyDown", false)
	b:SetAttribute("type1", "macro")
	return b
end

function Calls.Init()
	frame = W.Floating("PREACalls", "call", { 400, -330 }, L["Calls"], WIDTH + 8, Calls.Toggle)
	Calls.frame = frame
	frame.rows = {}
	for i = 1, MAX_ROWS do
		local row = CreateFrame("Frame", nil, frame)
		frame.rows[i] = row
		row:SetPoint("TOPLEFT", 4, -(TOP + (i - 1) * ROW_HEIGHT))
		row:SetSize(WIDTH, ROW_HEIGHT)
		row.text = W.Text(row, "GameFontHighlightSmallOutline", 4, 5, 102)
		row.inc = CreateCall(row, "Call inc", 108, 62)
		row.safe = CreateCall(row, "|cff40ff40Safe|r", 172, 44)
		row:Hide()
	end
	frame:RegisterEvent("PLAYER_ENTERING_WORLD")
	frame:RegisterEvent("PLAYER_REGEN_ENABLED")
	frame:SetScript("OnEvent", function(_, event)
		if event == "PLAYER_ENTERING_WORLD" then Calls.CheckZone() elseif pending then Apply() end
	end)
end
