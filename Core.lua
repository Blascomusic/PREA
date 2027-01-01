-- SPDX-License-Identifier: GPL-3.0-only
-- Copyright (C) 2026 Blasco
-- Listing state, automatic delisting, invites and messages.
local ADDON, ns = ...
local L = ns.L
ns.VERSION = "0.5 beta"
ns.GITHUB = "https://github.com/Blascomusic/PREA-Your-All-in-one-PvP-Companion" -- shown in the About tab
local Comm = ns.Comm

ns.active = nil -- our own listing while queued

function ns.Print(text)
	print("|cffffd100PREA:|r " .. text)
end

function ns.Refresh()
	if ns.UI and ns.UI.Update then ns.UI.Update() end
end

function ns.IsShown()
	return ns.UI and ns.UI.frame and ns.UI.frame:IsShown() or false
end

function ns.GroupCount()
	return math.max(1, GetNumGroupMembers(LE_PARTY_CATEGORY_HOME) or 0)
end

local function InHomeGroup() return IsInGroup(LE_PARTY_CATEGORY_HOME) end
local function IsLeader() return not InHomeGroup() or UnitIsGroupLeader("player", LE_PARTY_CATEGORY_HOME) end
local function InBattleground()
	local _, kind = IsInInstance()
	return kind == "pvp"
end

-- Everyone must be in the same level bracket to enter a battleground together.
local function OutsideBracket(bgs)
	if not InHomeGroup() then return end
	local prefix = IsInRaid(LE_PARTY_CATEGORY_HOME) and "raid" or "party"
	for i = 1, ns.GroupCount() do
		local level = UnitLevel(prefix .. i) or 0 -- 0 or less when unknown
		if level > 0 and ns.SharedBGs(bgs, level, ns.Level()) ~= bgs then return (UnitName(prefix .. i)), level end
	end
end

----------------------------------------------------------------------
-- Group composition: roles wanted in the full group, and roles already there
----------------------------------------------------------------------
-- Names reach us with different separators between first name and surname.
function ns.NameKey(name) return (name:gsub("[%s%-]", ""):lower()) end
local NameKey = ns.NameKey

local knownRoles = {} -- roles that players announced in the queue
function ns.RememberRoles(name, roles) knownRoles[NameKey(name)] = roles end

local ASSIGNED = { TANK = "T", HEALER = "H", DAMAGER = "D" }
local function MemberRoles(unit)
	local assigned = ASSIGNED[UnitGroupRolesAssigned(unit)]
	if assigned then return assigned end
	if UnitIsUnit(unit, "player") then
		local _, _, role = ns.GetPlayerSpec()
		return role
	end
	local name, second = UnitName(unit)
	return name and (knownRoles[NameKey(name .. (second or ""))] or knownRoles[NameKey(name)])
end

-- Counts each member once. A player with several roles fills the first one still missing.
function ns.CountRoles(need)
	local have, flexible, unknown = { T = 0, H = 0, D = 0 }, {}, 0
	local function Count(unit)
		local roles = MemberRoles(unit)
		if not roles then
			unknown = unknown + 1
		elseif #roles > 1 then
			flexible[#flexible + 1] = roles
		else
			have[roles] = have[roles] + 1
		end
	end
	local raid = IsInRaid(LE_PARTY_CATEGORY_HOME)
	if not raid then Count("player") end
	for i = 1, raid and ns.GroupCount() or ns.GroupCount() - 1 do Count((raid and "raid" or "party") .. i) end
	for _, roles in ipairs(flexible) do
		local role
		for key in roles:gmatch(".") do
			if not role and have[key] < need[key] then role = key end
		end
		role = role or roles:sub(1, 1)
		have[role] = have[role] + 1
	end
	return have, unknown
end

-- What is still missing: role keys, then wanted classes.
function ns.Want(l)
	local want = ""
	for _, role in ipairs(ns.ROLES) do
		if l.need[role.key] > l.have[role.key] then want = want .. role.key end
	end
	return want .. l.classes
end

function ns.PackRoles(need, have)
	return ("%d.%d.%d.%d.%d.%d"):format(need.T, need.H, need.D, have.T, have.H, have.D)
end

function ns.UnpackRoles(text)
	local n = { text:match("^(%d%d?)%.(%d%d?)%.(%d%d?)%.(%d%d?)%.(%d%d?)%.(%d%d?)$") }
	if #n ~= 6 then return end
	for i = 1, 6 do
		n[i] = tonumber(n[i])
		if n[i] > 40 then return end
	end
	return { T = n[1], H = n[2], D = n[3] }, { T = n[4], H = n[5], D = n[6] }
end

----------------------------------------------------------------------
-- Queue
----------------------------------------------------------------------
-- Each returns true, or false and the reason.
function ns.QueueSolo(form)
	if InHomeGroup() then return false, L["You are already in a group."] end
	if InBattleground() then return false, L["You can't queue from inside a battleground."] end
	if ns.Level() < ns.MIN_LEVEL then return false, L["Battlegrounds open at level 10."] end
	local bgs = ns.BGKeys(form.bgs)
	if bgs == "" then return false, L["Select at least one battleground."] end
	local class, spec = ns.GetPlayerSpec()
	ns.active = { kind = "solo", class = class.code, spec = spec, roles = form.roles, level = ns.Level(), lang = PREACharDB.lang,
		bgs = bgs, comment = form.comment }
	Comm.UnlistOnBlizzard() -- left over when switching from a group listing
	Comm.Join(Comm.Broadcast)
	return true
end

function ns.QueueGroup(form)
	if not IsLeader() then return false, L["Only the group leader can list the group."] end
	if InBattleground() then return false, L["You can't queue from inside a battleground."] end
	if ns.GroupCount() >= form.size then
		return false, L["Your group already has %d players. Choose a bigger size."]:format(ns.GroupCount())
	end
	local bgs = ns.BGKeys(form.bgs, form.size)
	if bgs == "" then return false, L["Select at least one battleground."] end
	local outsider, level = OutsideBracket(bgs)
	if outsider then
		return false, L["%s is level %d, outside your %s bracket."]:format(outsider, level, ns.BracketText(ns.Level()))
	end
	local classes = ""
	for _, class in ipairs(ns.CLASSES) do if form.want[class.code] then classes = classes .. class.code end end
	local need = { T = form.need.T, H = form.need.H, D = form.need.D }
	local class, spec = ns.GetPlayerSpec()
	ns.active = { kind = "group", class = class.code, spec = spec, level = ns.Level(), lang = PREACharDB.lang, playstyle = form.playstyle or 3,
		bgs = bgs, count = ns.GroupCount(), size = form.size,
		need = need, have = ns.CountRoles(need), classes = classes,
		voice = form.voice, voiceText = form.voice and form.voiceText or "", comment = form.comment }
	ns.active.want = ns.Want(ns.active)
	if form.blizzard then Comm.ListOnBlizzard(bgs) else Comm.UnlistOnBlizzard() end
	Comm.Join(Comm.Broadcast)
	return true
end

function ns.Unqueue(reason)
	if not ns.active then return end
	ns.active = nil
	Comm.SendDelist()
	Comm.UnlistOnBlizzard()
	ns.ClearAlerts()
	wipe(ns.alerted)
	if reason then ns.Print(reason) end
	if not ns.IsShown() then Comm.LeaveSoon() end
	ns.Refresh()
end

function ns.CheckListing()
	local active = ns.active
	if not active then return end
	if InBattleground() then
		ns.Unqueue(L["You entered a battleground: you left the premade queue."])
	elseif active.kind == "solo" then
		if InHomeGroup() and IsLeader() then
			ns.Unqueue(L["Your group has started: use Create a group to find more players."])
			ns.UI.StartGroup(active.bgs)
		elseif InHomeGroup() then
			ns.Unqueue(L["You joined a group: you left the premade queue."])
		end
	elseif not IsLeader() then
		ns.Unqueue(L["You are no longer the group leader: the group left the premade queue."])
	elseif ns.GroupCount() >= active.size then
		ns.Unqueue(L["Your group is complete: it left the premade queue."])
	else
		local have = ns.CountRoles(active.need)
		if ns.GroupCount() ~= active.count or ns.PackRoles(active.need, have) ~= ns.PackRoles(active.need, active.have) then
			active.count, active.have = ns.GroupCount(), have
			active.want = ns.Want(active)
			Comm.Broadcast()
		end
	end
end

----------------------------------------------------------------------
-- Alerts: a red dot on the minimap button, a chat line and a sound
----------------------------------------------------------------------
local SOUND_GAP = 30

-- The sounds to choose from, all from the game, the discreet ones first
ns.TONES = {
	{ "MAP_PING", L["Map ping"] }, { "TELL_MESSAGE", L["Whisper"] }, { "UI_BNET_TOAST", L["Friend online"] },
	{ "IG_PLAYER_INVITE", L["Group invite"] }, { "AUCTION_WINDOW_OPEN", L["Auction house"] }, { "IG_QUEST_LIST_COMPLETE", L["Quest complete"] },
	{ "IG_PVP_UPDATE", L["PvP update"] }, { "READY_CHECK", L["Ready check"] }, { "ALARM_CLOCK_WARNING_3", L["Alarm clock"] }, { "RAID_WARNING", L["Raid warning"] },
}

function ns.PlayAlert() PlaySound(SOUNDKIT[PREADB.alertTone] or SOUNDKIT.MAP_PING) end

local lastSound = -1000
ns.alerted = {} -- names already announced during this queue
ns.news = {}    -- names since the window was last open

function ns.IsIgnored(name)
	return C_FriendList and C_FriendList.IsIgnored and C_FriendList.IsIgnored(name) or false
end

local function Interesting(l)
	local active = ns.active
	if not active or l.kind == active.kind or l.kind == "group" and l.count < 2 or ns.IsIgnored(l.name) then return false end
	local common = false
	for key in ns.SharedBGs(l.bgs, l.level, ns.Level()):gmatch(".") do common = common or active.bgs:find(key, 1, true) ~= nil end
	return common and (active.kind == "solo" or active.want == "" or ns.Score(l, active.want) > 0)
end

function ns.OnArrival(l)
	if ns.alerted[l.name] or not Interesting(l) then return end
	ns.alerted[l.name] = true
	if ns.IsShown() then return end -- already on screen
	ns.news[#ns.news + 1] = l.name
	ns.UI.UpdateDot()
	if PREADB.chatAlerts then
		if l.kind == "solo" then
			ns.Print(L["%s (%s) is looking for a group."]:format(l.name, ns.SpecClassText(ns.CLASS[l.class], l.spec)))
		else
			ns.Print(L["%s's group is looking for players for %s."]:format(l.name, ns.BGNames(l.bgs)))
		end
	end
	if PREADB.alertSound and GetTime() - lastSound >= SOUND_GAP then
		lastSound = GetTime()
		ns.PlayAlert()
	end
end

function ns.ClearAlerts()
	wipe(ns.news)
	ns.UI.UpdateDot()
end

----------------------------------------------------------------------
-- What the lists show
----------------------------------------------------------------------
-- How well does this player fit? One point for a wanted role, one for a wanted class.
function ns.Score(listing, want)
	local score = want:find(listing.class, 1, true) and 1 or 0
	for role in listing.roles:gmatch(".") do
		if want:find(role, 1, true) then return score + 1 end
	end
	return score
end

-- What the player chose in the Filters window. In each part, nothing ticked means everything.
function ns.PassesFilters(l, filters)
	if next(filters.bgs) and l.bgs == "" then return false end -- another PvP activity
	local function Any(ticked, keys, pattern)
		for key in keys:gmatch(pattern or ".") do if ticked[key] then return true end end
		return false
	end
	if next(filters.langs) and l.lang and not Any(filters.langs, l.lang, "..") then return false end
	if l.kind == "solo" then
		return (not next(filters.roles) or Any(filters.roles, l.roles)) and (not next(filters.classes) or filters.classes[l.class] or false)
	end
	if not l.need then return true end -- the game's finder doesn't tell who a group is looking for
	local missing, chosen = "", false
	for _, role in ipairs(ns.ROLES) do
		chosen = chosen or l.need[role.key] > 0
		if l.need[role.key] > l.have[role.key] then missing = missing .. role.key end
	end
	return (not next(filters.roles) or not chosen or Any(filters.roles, missing))
		and (not next(filters.classes) or l.classes == "" or Any(filters.classes, l.classes))
end

-- Our own listing, to show it in the lists
function ns.OwnListing()
	local active = ns.active
	if not active then return end
	local name = GetUnitName and GetUnitName("player", true) or UnitName("player")
	return setmetatable({ own = true, name = name, comment = ns.Clean(active.comment), voiceText = ns.Clean(active.voiceText) }, { __index = active })
end

-- bgs: battleground keys to keep, or nil for all. want: puts matching players first.
function ns.GetListings(kind, bgs, want, filters)
	local out = {}
	local function Add(listing)
		if listing.kind ~= kind or ns.IsIgnored(listing.name) then return end
		if kind == "group" and listing.count < 2 then return end -- a leader still alone is not a group yet
		local keys = listing.bgs
		if listing.level > 0 and ns.Bracket(listing.level) ~= ns.Bracket(ns.Level()) then -- 0 when the game doesn't tell
			keys = ns.SharedBGs(keys, listing.level, ns.Level())
			if keys == "" then return end
		end
		if bgs and keys ~= "" then
			local common = false
			for key in keys:gmatch(".") do common = common or bgs:find(key, 1, true) ~= nil end
			if not common then return end
		end
		if filters and not ns.PassesFilters(listing, filters) then return end
		out[#out + 1] = listing
	end
	local known = {}
	for name, listing in pairs(Comm.listings) do
		known[NameKey(name)] = true
		Add(listing)
	end
	for name, listing in pairs(Comm.blizzard) do
		if not known[NameKey(name)] then Add(listing) end
	end
	table.sort(out, function(a, b)
		if (a.bgs == "") ~= (b.bgs == "") then return b.bgs == "" end -- other PvP activities last
		if want then
			local ma, mb = ns.Score(a, want), ns.Score(b, want)
			if ma ~= mb then return ma > mb end
		end
		return a.name < b.name
	end)
	return out
end

----------------------------------------------------------------------
-- Actions (all called from clicks)
----------------------------------------------------------------------
function ns.SendMessage(name)
	ChatFrameUtil.SendTell(name)
end

-- Messages to other players are in English, unless the player chose the language of the game.
-- A default text is always saved in English, so it follows this choice.
ns.ASK_TEXT = "Hello, {spec} available for {bg}"
ns.PRIORITY_TEXT = "Focus {name}"

function ns.Say(text)
	return PREADB.sendLanguage == "game" and L[text] or text
end

function ns.KeepText(text, default)
	if not text:find("%S") or text == L[default] then return default end
	return text
end

function ns.SentText(key, default)
	return PREADB[key] == default and ns.Say(default) or PREADB[key]
end

function ns.InvitationText(bgKey, other)
	local class, spec = ns.GetPlayerSpec()
	local bg = ns.BG[bgKey]
	local words = { spec = ns.SpecClassText(class, spec), bg = bg and bg.name or other }
	if PREADB.sendLanguage ~= "game" then
		words = { spec = ns.EnglishSpecClass(class, spec), bg = bg and bg.en or other }
	end
	return (ns.SentText("askText", ns.ASK_TEXT):gsub("[%c|]", ""):gsub("{(%l+)}", words))
end

-- Uses the battleground both sides picked.
function ns.AskInvitation(listing)
	local key = listing.bgs:sub(1, 1)
	for k in listing.bgs:gmatch(".") do
		if ns.active and ns.active.bgs:find(k, 1, true) then key = k break end
	end
	C_ChatInfo.SendChatMessage(ns.InvitationText(key, listing.other), "WHISPER", nil, listing.name)
end

local waitingForRaid = {}
function ns.Invite(name)
	if InHomeGroup() and not (UnitIsGroupLeader("player", LE_PARTY_CATEGORY_HOME) or UnitIsGroupAssistant("player", LE_PARTY_CATEGORY_HOME)) then
		ns.Print(L["Only the group leader or an assistant can invite."])
		return
	end
	-- A party holds 5 players: it must become a raid before the sixth.
	if InHomeGroup() and not IsInRaid(LE_PARTY_CATEGORY_HOME) and ns.GroupCount() >= 5 then
		waitingForRaid[#waitingForRaid + 1] = { name = name, time = GetTime() }
		C_PartyInfo.ConvertToRaid()
		return
	end
	C_PartyInfo.InviteUnit(name)
end

local function SendWaitingInvites()
	if #waitingForRaid == 0 or not IsInRaid(LE_PARTY_CATEGORY_HOME) then return end
	local names = waitingForRaid
	waitingForRaid = {}
	for _, wait in ipairs(names) do
		-- An old click must not invite someone much later.
		if GetTime() - wait.time < 15 then C_PartyInfo.InviteUnit(wait.name) end
	end
end

-- Must be called from a click, because it also searches Blizzard's Group Finder.
function ns.RefreshQueue()
	Comm.Join(Comm.Query)
	Comm.SearchBlizzard()
end

----------------------------------------------------------------------
-- Events
----------------------------------------------------------------------
local events = CreateFrame("Frame")
ns.events = events
for _, event in ipairs({ "ADDON_LOADED", "PLAYER_ENTERING_WORLD", "PLAYER_LEVEL_UP", "PVP_TYPES_ENABLED", "GROUP_ROSTER_UPDATE", "PARTY_LEADER_CHANGED",
	"CHAT_MSG_ADDON", "CHAT_MSG_ADDON_LOGGED", "CHANNEL_ROSTER_UPDATE", "CHAT_MSG_CHANNEL_JOIN",
	"CHAT_MSG_CHANNEL_LEAVE", "CHAT_MSG_CHANNEL_LIST", "CHAT_MSG_SYSTEM", "CALENDAR_UPDATE_EVENT_LIST", "LFG_LIST_SEARCH_RESULTS_RECEIVED", "LFG_LIST_SEARCH_FAILED", "LFG_LIST_SEARCH_RESULT_UPDATED",
	"LFG_LIST_ENTRY_CREATION_FAILED", "IGNORELIST_UPDATE", "PLAYER_ROLES_ASSIGNED", "FRIENDLIST_UPDATE", "BN_FRIEND_LIST_SIZE_CHANGED", "BN_FRIEND_INFO_CHANGED" }) do
	events:RegisterEvent(event)
end
events:SetScript("OnEvent", function(_, event, ...)
	if event == "CHAT_MSG_ADDON" or event == "CHAT_MSG_ADDON_LOGGED" then
		Comm.OnMessage(...)
	elseif event == "CHANNEL_ROSTER_UPDATE" then
		Comm.OnRoster(...)
	elseif event == "CHAT_MSG_CHANNEL_JOIN" or event == "CHAT_MSG_CHANNEL_LEAVE" or event == "CHAT_MSG_CHANNEL_LIST" then
		Comm.OnChannelEvent(event, ...)
	elseif event == "CHAT_MSG_SYSTEM" then
		Comm.OnSystemMessage(...)
	elseif event == "GROUP_ROSTER_UPDATE" or event == "PARTY_LEADER_CHANGED" or event == "PLAYER_ROLES_ASSIGNED" then
		SendWaitingInvites()
		ns.CheckListing()
		if event == "GROUP_ROSTER_UPDATE" then ns.RecordGroup() end
		ns.Refresh()
	elseif event == "LFG_LIST_SEARCH_RESULTS_RECEIVED" then
		Comm.OnSearchResults()
	elseif event == "LFG_LIST_SEARCH_RESULT_UPDATED" then
		Comm.OnResultUpdated(...)
	elseif event == "LFG_LIST_ENTRY_CREATION_FAILED" then
		Comm.OnBlizzardFailed()
	elseif event == "IGNORELIST_UPDATE" then
		ns.Refresh()
	elseif event == "FRIENDLIST_UPDATE" or event == "BN_FRIEND_LIST_SIZE_CHANGED" or event == "BN_FRIEND_INFO_CHANGED" then
		ns.UI.UpdateRecent()
	elseif event == "LFG_LIST_SEARCH_FAILED" then
		Comm.OnSearchFailed()
	elseif event == "CALENDAR_UPDATE_EVENT_LIST" or event == "PVP_TYPES_ENABLED" then
		ns.weekly = ns.GetWeeklyBG()
		ns.Refresh()
	elseif event == "PLAYER_ENTERING_WORLD" then
		ns.UI.UpdateFaction() -- the faction can be unknown while the addon loads
		ns.weekly = ns.GetWeeklyBG()
		if RequestPVPOptionsEnabled then RequestPVPOptionsEnabled() end
		if C_Calendar and C_Calendar.OpenCalendar then C_Calendar.OpenCalendar() end
		ns.CheckListing()
		ns.RecordGroup()
		-- After /reload the PREA listing is gone, but Blizzard's is still there.
		if not ns.active then Comm.UnlistOnBlizzard() end
	elseif event == "PLAYER_LEVEL_UP" then
		ns.newLevel = ...
		if ns.active then
			ns.active.level = ns.Level()
			Comm.Broadcast()
		end
		ns.Refresh()
	elseif event == "ADDON_LOADED" and ... == ADDON then
		PREADB = PREADB or {}
		if type(PREADB.enemyPercent) == "string" then PREADB.enemyPercent = PREADB.enemyPercent ~= "none" end -- from 0.9.2
		PREACharDB = PREACharDB or {}
		PREACharDB.recent = PREACharDB.recent or {}
		for key, value in pairs({ scale = "medium", alertSound = true, alertTone = "TELL_MESSAGE", askText = ns.ASK_TEXT, sendLanguage = "en", chatAlerts = true, uiSounds = true, minimap = true, enemyList = true, enemy10 = true, enemy15 = true, enemySize = 1, enemyOpacity = 75, enemyPercent = true, timers = true, timerSize = 1, timerOpacity = 75, buffs = true, buffSize = 1, buffOpacity = 75, calls = true, callSize = 1, callOpacity = 75, priorityText = ns.PRIORITY_TEXT }) do
			if PREADB[key] == nil then PREADB[key] = value end
		end
		Comm.Init()
		ns.weekly = ns.GetWeeklyBG()
		ns.Enemies.Init()
		ns.Timers.Init()
		ns.Buffs.Init()
		ns.Calls.Init()
		ns.UI.Init()
	end
end)

-- Shown in the About tab and by /preacommands
ns.COMMANDS = {
	{ "/prea", L["Open or close the addon."] },
	{ "/preafriends", L["Open your recent players."] },
	{ "/preaen", L["Show or hide the enemy health bars in a battleground."] },
	{ "/preatimer", L["Show or hide the battleground timers."] },
	{ "/preabuff", L["Show or hide the buffs you miss before a battleground."] },
	{ "/preacalls", L["Show or hide the battleground calls."] },
	{ "/prea status", L["Show how many PREA users you can reach."] },
	{ "/preacommands", L["List these commands in the chat."] },
}

function ns.CommandText(command)
	return "|cffffd100" .. command[1] .. "|r - " .. command[2]
end

SLASH_PREACOMMANDS1, SLASH_PREACOMMANDS2 = "/preacommands", "/preacommand"
SlashCmdList.PREACOMMANDS = function()
	ns.Print(L["Commands"])
	for _, command in ipairs(ns.COMMANDS) do print(ns.CommandText(command)) end
end
SLASH_PREA1 = "/prea"
SlashCmdList.PREA = function(text)
	if (text or ""):lower():match("^%s*status%s*$") then Comm.PrintStatus() else ns.UI.Toggle() end
end
SLASH_PREAFRIENDS1 = "/preafriends"
SlashCmdList.PREAFRIENDS = function() ns.UI.ToggleRecent() end
SLASH_PREAEN1 = "/preaen"
SlashCmdList.PREAEN = function() ns.Enemies.Toggle() end
SLASH_PREATIMER1, SLASH_PREATIMER2 = "/preatimer", "/preatimers"
SlashCmdList.PREATIMER = function() ns.Timers.Toggle() end
SLASH_PREABUFF1, SLASH_PREABUFF2 = "/preabuff", "/preabuffs"
SlashCmdList.PREABUFF = function() ns.Buffs.Toggle() end
SLASH_PREACALLS1, SLASH_PREACALLS2 = "/preacalls", "/preacall"
SlashCmdList.PREACALLS = function() ns.Calls.Toggle() end
function PREA_OnCompartmentClick() ns.UI.Toggle() end
