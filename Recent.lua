-- SPDX-License-Identifier: GPL-3.0-only
-- Copyright (C) 2026 Blasco
-- The last players we grouped with, and adding them as friends.
-- This list stays on this computer: it is never sent to anyone.
local _, ns = ...
local L = ns.L

local MAX = 20
local waiting = false

local function Readable(value)
	return value ~= nil and not (issecretvalue and issecretvalue(value))
end

local function FullName(unit)
	if NameUtil and NameUtil.GetUnmodifiedUnitFullName then return NameUtil.GetUnmodifiedUnitFullName(unit) end
	return GetUnitName(unit, true)
end

local function Forget(name)
	local recent, key = PREACharDB.recent, ns.NameKey(name)
	for i = #recent, 1, -1 do
		if ns.NameKey(recent[i].name) == key then table.remove(recent, i) end
	end
end

function ns.ForgetRecent(name)
	Forget(name)
	ns.Refresh()
end

-- Battleground teams are made by the game: they would push out the players we chose.
local function RandomTeam()
	local _, kind = IsInInstance()
	return kind == "pvp" or LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE)
end

-- Returns false when the game doesn't know some members yet.
local function Record()
	if not IsInGroup(LE_PARTY_CATEGORY_HOME) or RandomTeam() then return true end
	local raid, complete = IsInRaid(LE_PARTY_CATEGORY_HOME), true
	for i = raid and ns.GroupCount() or ns.GroupCount() - 1, 1, -1 do
		local unit = (raid and "raid" or "party") .. i
		if not UnitIsUnit(unit, "player") then
			local name, level, guid = FullName(unit), UnitLevel(unit), UnitGUID(unit)
			local _, file = UnitClass(unit)
			local class
			if Readable(file) then
				for _, known in ipairs(ns.CLASSES) do if known.file == file then class = known.code end end
			end
			if class and Readable(name) and name ~= "" and name ~= UNKNOWNOBJECT then
				Forget(name)
				table.insert(PREACharDB.recent, 1, { name = name, class = class, time = time(),
					level = Readable(level) and level > 0 and level or nil, guid = Readable(guid) and guid or nil })
			else
				complete = false
			end
		end
	end
	for i = #PREACharDB.recent, MAX + 1, -1 do PREACharDB.recent[i] = nil end
	return complete
end

-- Waits a little, because names arrive after the group itself.
function ns.RecordGroup(tries)
	if waiting then return end
	waiting = true
	C_Timer.After(2, function()
		waiting = false
		if not Record() and (tries or 0) < 3 then ns.RecordGroup((tries or 0) + 1) end
		ns.Refresh()
	end)
end

-- Newest first, without ignored players
function ns.RecentPlayers()
	local out = {}
	for _, player in ipairs(PREACharDB.recent) do
		if not ns.IsIgnored(player.name) then out[#out + 1] = player end
	end
	return out
end

----------------------------------------------------------------------
-- Friends. Forever has "WoW friends", who must accept the request.
----------------------------------------------------------------------
local function WoWFriends()
	return C_BattleNet and C_BattleNet.AreTitleFriendsEnabled and C_BattleNet.AreTitleFriendsEnabled()
end

local function CharacterFriends()
	return C_FriendList.IsLegacyFriendSystemEnabled and C_FriendList.IsLegacyFriendSystemEnabled()
end

function ns.IsFriend(player)
	if player.guid and C_BattleNet and C_BattleNet.GetAccountInfoByGUID then
		local account = C_BattleNet.GetAccountInfoByGUID(player.guid)
		if account and account.isFriend then return true end
	end
	return CharacterFriends() and C_FriendList.GetFriendInfo(player.name) ~= nil or false
end

-- Must be called from a click. Blizzard's own window asks to confirm before anything is sent.
function ns.AddFriend(name)
	if WoWFriends() then
		if not BattleNetInviteFrame and C_AddOns then C_AddOns.LoadAddOn("Blizzard_AddFriend") end
		if BNFeaturesEnabledAndConnected() and BattleNetInviteFrame then
			EventRegistry:TriggerEvent("BattleNetInviteFrame.TitleFriendInviteByNameRequested", name)
			if BattleNetInviteFrame:IsShown() then return end
		end
	elseif CharacterFriends() then
		C_FriendList.AddFriend(name)
		return
	end
	ns.Print(L["The game can't add friends right now. Try again later, or use its own friends window."])
end
