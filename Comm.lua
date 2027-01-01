-- SPDX-License-Identifier: GPL-3.0-only
-- Copyright (C) 2026 Blasco
-- Shares listings between players. WoW: Forever does not deliver addon messages sent to
-- a chat channel, so a hidden channel only tells who uses PREA right now, and listings
-- are sent to each of them by addon whisper. Both work across layers.
local _, ns = ...
local L = ns.L

local PREFIX = "PREABG"
local VERSION = "5"
local MAX_BYTES = 250
local HEARTBEAT = 180    -- a listing is sent again this often
local EXPIRE = 420       -- and forgotten when not heard for this long
local ROSTER_EVERY = 120 -- the list of PREA users is read again this often
local REPLY_GAP = 5      -- minimum time between two answers to the same player
local QUERY_GAP = 5
local MAX_LISTINGS = 400
local MAX_MEMBERS = 500
local LEAVE_DELAY = 120  -- leave the channel when unlisted and closed for this long

local Comm = { listings = {}, members = {} } -- members: PREA users online, by name key
ns.Comm = Comm

-- Marks our own messages, in case the game lists us among the others.
local nonce = ("%04x"):format(math.random(0, 65535))
local lastSent, lastQuery, lastRoster = -1000, -1000, -1000

----------------------------------------------------------------------
-- Text helpers
----------------------------------------------------------------------
-- Removes the field separator, UI escape codes and control characters.
function ns.Clean(text)
	return (tostring(text or ""):gsub("[%c~|]", ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Cuts to a number of bytes without splitting a UTF-8 character.
function ns.Cut(text, bytes)
	if #text <= bytes then return text end
	while bytes > 0 do
		local nextByte = text:byte(bytes + 1)
		if nextByte < 128 or nextByte >= 192 then break end
		bytes = bytes - 1
	end
	return text:sub(1, bytes)
end

----------------------------------------------------------------------
-- Message format
----------------------------------------------------------------------
-- Listings hold only fixed codes and numbers. What players typed travels apart, in a
-- "logged" message: the kind Blizzard provides for readable text, so it can be moderated.
local function Restricted(name)
	local api = C_SocialRestrictions
	return api and api[name] and api[name]() or false
end

local function MayWrite()
	local api = C_SocialRestrictions
	if api and api.CanSendChat and not api.CanSendChat() then return false end
	return not (Restricted("IsMuted") or Restricted("IsSilenced") or Restricted("IsSquelched"))
end

local function MayRead()
	local api = C_SocialRestrictions
	return not (api and api.CanReceiveChat) or api.CanReceiveChat()
end

local function HasText(l)
	return MayWrite() and (ns.Clean(l.comment) ~= "" or ns.Clean(l.voiceText) ~= "")
end

function Comm.Encode(l)
	local text = HasText(l) and "1" or "0"
	if l.kind == "solo" then
		return table.concat({ "S", VERSION, nonce, l.class, l.spec, l.roles, l.level, l.bgs, l.lang, text }, "~")
	end
	return table.concat({ "G", VERSION, nonce, l.class, l.spec, l.level, l.bgs, l.count, l.size,
		-- The playstyle follows the languages ("enfr_2"): older versions skip what they don't know there.
		ns.PackRoles(l.need, l.have), l.classes, l.voice and "1" or "0", l.lang .. (l.playstyle and "_" .. l.playstyle or ""), text }, "~")
end

function Comm.EncodeText(l)
	local head = table.concat({ "C", VERSION, nonce, ns.Cut(ns.Clean(l.voiceText), 60), "" }, "~")
	return head .. ns.Cut(ns.Clean(l.comment), MAX_BYTES - #head)
end

local function Keys(text, valid)
	local out, seen = {}, {}
	for key in text:gmatch(".") do
		if valid(key) and not seen[key] then
			seen[key] = true
			out[#out + 1] = key
		end
	end
	return table.concat(out)
end

local function Int(text, low, high)
	local n = tonumber(text)
	return n and n == math.floor(n) and n >= low and n <= high and n or nil
end

local function IsBG(key) return ns.BG[key] end
local function IsRole(key) return ns.ROLE[key] end
local function IsClass(key) return ns.CLASS[key] end

-- Everything here comes from other players: anything unexpected drops the message.
function Comm.Decode(text)
	local f = {}
	for field in (text .. "~"):gmatch("([^~]*)~") do f[#f + 1] = ns.Clean(field) end
	if f[2] ~= VERSION then return end
	if f[1] == "S" and #f == 10 then
		local l = { kind = "solo", class = f[4], spec = Int(f[5], 0, 3), roles = Keys(f[6], IsRole), level = Int(f[7], 1, 99),
			bgs = Keys(f[8], IsBG), lang = ns.Languages(f[9]), comment = "" }
		if ns.CLASS[l.class] and l.spec and l.roles ~= "" and l.level and l.bgs ~= "" then return l, f[10] == "1" end
	elseif f[1] == "G" and #f == 14 then
		local l = { kind = "group", class = f[4], spec = Int(f[5], 0, 3), level = Int(f[6], 1, 99),
			bgs = Keys(f[7], IsBG), count = Int(f[8], 1, 40), size = Int(f[9], 2, 15),
			classes = Keys(f[11], IsClass), voice = f[12] == "1", lang = ns.Languages(f[13]), playstyle = Int(f[13]:match("_(%d)$"), 1, 4), voiceText = "", comment = "" }
		l.need, l.have = ns.UnpackRoles(f[10])
		if l.need and ns.CLASS[l.class] and l.spec and l.level and l.bgs ~= "" and l.count and l.size
			and l.size <= ns.MaxSize(l.bgs) and l.count < l.size then
			l.want = ns.Want(l)
			return l, f[14] == "1"
		end
	end
end

-- Redraws at most five times a second, so a flood of messages can't slow the game down.
local refreshPending = false
local function RefreshSoon()
	if refreshPending then return end
	refreshPending = true
	C_Timer.After(0.2, function()
		refreshPending = false
		ns.Refresh()
	end)
end

----------------------------------------------------------------------
-- Channel
----------------------------------------------------------------------
function Comm.ChannelName()
	return "PREAPremade" .. (UnitFactionGroup("player") == "Horde" and "H" or "A")
end

function Comm.ChannelID()
	local id = GetChannelName(Comm.ChannelName())
	return id and id > 0 and id or nil
end

function Comm.Join(callback)
	if Comm.ChannelID() then
		Comm.ReadRoster()
		if callback then callback() end
		return
	end
	JoinTemporaryChannel(Comm.ChannelName())
	local tries = 0
	local function Check()
		tries = tries + 1
		if Comm.ChannelID() then
			Comm.ReadRoster()
			if callback then callback() end
		elseif tries < 10 then
			C_Timer.After(0.5, Check)
		end
		ns.Refresh()
	end
	C_Timer.After(0.5, Check)
end

local leaveToken = 0
function Comm.LeaveSoon()
	leaveToken = leaveToken + 1
	local token = leaveToken
	C_Timer.After(LEAVE_DELAY, function()
		if token == leaveToken and not ns.active and not ns.IsShown() and Comm.ChannelID() then
			LeaveChannelByName(Comm.ChannelName())
			wipe(Comm.members)
			wipe(Comm.listings)
		end
	end)
end

----------------------------------------------------------------------
-- Sending: one queue, ten messages a second at most
----------------------------------------------------------------------
-- Kinds: L listing, C its typed text, X no longer listed, Q please send me your listing.
local queue, queued, whispered, answered = {}, {}, {}, {}
local pausedUntil = 0

local function Push(name, kind, first)
	local id = kind .. ns.NameKey(name)
	if queued[id] then return end
	queued[id] = true
	table.insert(queue, first and 1 or #queue + 1, { id = id, name = name, kind = kind, tries = 0 })
end

local function PushAll(kind)
	for _, name in pairs(Comm.members) do Push(name, kind) end
end

-- Written at the last moment, so a listing that changed or ended is never sent.
local function Write(kind)
	if kind == "L" then return ns.active and Comm.Encode(ns.active) end
	if kind == "C" then return ns.active and HasText(ns.active) and Comm.EncodeText(ns.active) end
	if kind == "X" and ns.active then return end
	return kind .. "~" .. VERSION .. "~" .. nonce
end

local function Pump()
	if #queue == 0 or GetTime() < pausedUntil then return end
	if C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then return end
	local R = Enum.SendAddonMessageResult
	for _ = 1, 2 do
		local item = table.remove(queue, 1)
		if not item then return end
		queued[item.id] = nil
		local message = Write(item.kind)
		if message then
			local key = ns.NameKey(item.name)
			whispered[key] = GetTime()
			local send = item.kind == "C" and C_ChatInfo.SendAddonMessageLogged or C_ChatInfo.SendAddonMessage
			local result = send(PREFIX, message, "WHISPER", item.name)
			Comm.lastResult = result
			if result == R.AddonMessageThrottle or result == R.ChannelThrottle then
				pausedUntil = GetTime() + 1
				item.tries = item.tries + 1
				if item.tries < 5 and not queued[item.id] then
					queued[item.id] = true
					table.insert(queue, 1, item)
				end
				return
			elseif result == R.TargetOffline then
				Comm.RemoveMember(item.name)
			elseif item.kind == "L" then
				answered[key] = GetTime()
				Push(item.name, "C", true)
			end
		end
	end
end

function Comm.Broadcast()
	if not ns.active then return end
	lastSent = GetTime()
	PushAll("L")
end

function Comm.SendDelist() PushAll("X") end

-- Asks everyone listed to send their listing. Returns false when asked too often.
function Comm.Query()
	if GetTime() - lastQuery < QUERY_GAP then return false end
	lastQuery = GetTime()
	PushAll("Q")
	return true
end

----------------------------------------------------------------------
-- Who uses PREA right now: the members of the hidden channel
----------------------------------------------------------------------
local function IsSelf(key)
	local name, second = UnitName("player")
	return key == ns.NameKey(name) or key == ns.NameKey(name .. (second or ""))
end

function Comm.MemberCount()
	local n = 0
	for _ in pairs(Comm.members) do n = n + 1 end
	return n
end

function Comm.AddMember(name)
	if type(name) ~= "string" or name == "" then return end
	local key = ns.NameKey(name)
	if Comm.members[key] or IsSelf(key) or Comm.MemberCount() >= MAX_MEMBERS then return end
	Comm.members[key] = name
	if ns.active then Push(name, "L") end
	if GetTime() - lastQuery < 30 then Push(name, "Q") end
end

function Comm.RemoveMember(name)
	local key = ns.NameKey(name)
	Comm.members[key] = nil
	for other in pairs(Comm.listings) do
		if ns.NameKey(other) == key then
			Comm.listings[other] = nil
			ns.Refresh()
		end
	end
end

local function DisplayIndex()
	local id = Comm.ChannelID()
	for i = 1, id and GetNumDisplayChannels() or 0 do
		local _, header, _, number, count = GetChannelDisplayInfo(i)
		if not header and number == id then return i, count end
	end
end

-- The game answers with CHANNEL_ROSTER_UPDATE, or with a list of names as a second way.
function Comm.ReadRoster()
	if not Comm.ChannelID() then return end
	local asked = GetTime()
	lastRoster = asked
	Comm.rosterRead = nil
	-- Selecting a channel would disturb the game's own channel window.
	local index = not (ChannelFrame and ChannelFrame:IsShown()) and DisplayIndex()
	if index then SetSelectedDisplayChannel(index) end
	C_Timer.After(2, function()
		if Comm.rosterRead or lastRoster ~= asked or not Comm.ChannelID() then return end
		local i, count = DisplayIndex()
		if i then Comm.OnRoster(i, count) end
		if not Comm.rosterRead then ListChannelByName(Comm.ChannelName()) end
	end)
end

function Comm.OnRoster(index, count)
	if index ~= DisplayIndex() then return end
	local seen, complete = {}, (count or 0) > 0
	for i = 1, count or 0 do
		local name = C_ChatInfo.GetChannelRosterInfo(index, i)
		if name then
			seen[ns.NameKey(name)] = true
			Comm.AddMember(name)
		else
			complete = false
		end
	end
	if not complete then return end
	Comm.rosterRead = true
	if count < 100 then -- a very long list could be cut by the game
		for key in pairs(Comm.members) do
			if not seen[key] then Comm.members[key] = nil end
		end
	end
	RefreshSoon()
end

local function IsOurChannel(name)
	return type(name) == "string" and name:lower() == Comm.ChannelName():lower()
end

function Comm.OnChannelEvent(event, text, player, _, channel, _, _, _, _, base)
	if issecretvalue and (issecretvalue(text) or issecretvalue(player)) then return end
	if not IsOurChannel(base) and not IsOurChannel((channel or ""):gsub("^%d+%. ", "")) then return end
	if event == "CHAT_MSG_CHANNEL_JOIN" then
		Comm.AddMember(player)
	elseif event == "CHAT_MSG_CHANNEL_LEAVE" then
		Comm.RemoveMember(player)
	else -- "*Owner Name, @Moderator, Someone"
		for name in text:gsub("|H.-|h%[?(.-)%]?|h", "%1"):gmatch("[^,]+") do
			Comm.AddMember((name:gsub("^[%s%*@#]+", ""):gsub("%s+$", "")))
		end
		Comm.rosterRead = true
	end
end

-- "No player named X": someone logged out before we heard of it. Hidden from the chat
-- when it answers one of our own automatic messages.
local function MissingPlayer(text)
	if issecretvalue and issecretvalue(text) then return end
	local before, after = (ERR_CHAT_PLAYER_NOT_FOUND_S or ""):match("^(.-)%%s(.*)$")
	if not before or #text <= #before + #after then return end
	if text:sub(1, #before) ~= before or text:sub(-#after) ~= after and after ~= "" then return end
	local name = text:sub(#before + 1, #text - #after)
	local time = whispered[ns.NameKey(name)]
	return time and GetTime() - time < 10 and name or nil
end

function Comm.OnSystemMessage(text)
	local name = MissingPlayer(text)
	if name then Comm.RemoveMember(name) end
end

function Comm.OnMessage(prefix, text, channel, sender)
	if prefix ~= PREFIX or channel ~= "WHISPER" then return end
	if issecretvalue and (issecretvalue(text) or issecretvalue(sender)) then return end
	local kind, version, from = text:match("^(%u)~(%w+)~(%w+)")
	if version ~= VERSION or from == nonce then return end
	if not Comm.ChannelID() or ns.IsIgnored(sender) then return end
	Comm.AddMember(sender)
	if kind == "Q" then
		if ns.active and GetTime() - (answered[ns.NameKey(sender)] or -1000) >= REPLY_GAP then Push(sender, "L", true) end
	elseif kind == "X" then
		if Comm.listings[sender] then
			Comm.listings[sender] = nil
			RefreshSoon()
		end
	elseif kind == "C" then
		local listing = Comm.listings[sender]
		local voice, comment = text:match("^C~%w+~%w+~([^~]*)~([^~]*)$")
		if listing and comment and MayRead() then
			listing.voiceText, listing.comment = ns.Clean(voice), ns.Clean(comment)
			RefreshSoon()
		end
	else
		local listing, hasText = Comm.Decode(text)
		if not listing then return end
		local old = Comm.listings[sender]
		local isNew = not old
		if old and hasText then -- keep the text on screen until the new one arrives
			listing.comment, listing.voiceText = old.comment, old.voiceText or ""
		end
		if isNew then
			local n = 0
			for _ in pairs(Comm.listings) do n = n + 1 end
			if n >= MAX_LISTINGS then return end
		end
		listing.name, listing.seen = sender, GetTime()
		Comm.listings[sender] = listing
		if listing.kind == "solo" then ns.RememberRoles(sender, listing.roles) end
		if isNew or listing.kind == "group" then ns.OnArrival(listing) end -- a group counts from its second player
		RefreshSoon()
	end
end

function Comm.Tick()
	local now, changed = GetTime(), false
	for name, listing in pairs(Comm.listings) do
		if now - listing.seen > EXPIRE then
			Comm.listings[name] = nil
			changed = true
		end
	end
	if Comm.ChannelID() and now - lastRoster >= ROSTER_EVERY then Comm.ReadRoster() end
	if ns.active and now - lastSent >= HEARTBEAT then
		if Comm.ChannelID() then Comm.Broadcast() else Comm.Join(Comm.Broadcast) end
	end
	if changed then ns.Refresh() end
end

----------------------------------------------------------------------
-- Blizzard Group Finder: read-only, so players without the addon show up too
----------------------------------------------------------------------
local PVP_CATEGORY = 118
Comm.blizzard = {}
local searching = false
local lastSearch = -1000
local resultNames = {} -- names by result id, for the last search made by PREA
Comm.found = 0         -- how many listings the game said it found

-- WoW: Forever allows one protected call per click. Listing or unlisting the group uses
-- it, so no search is made in the same click.
local clickUsed = -1
local function UseClick() clickUsed = GetTime() end

local function ActivityBG(activityID)
	local info = C_LFGList.GetActivityInfoTable(activityID)
	if not info then return end
	for _, bg in ipairs(ns.BGS) do
		if bg.maps[info.mapID] then return bg.key end
	end
	return ns.BGFromText(info.fullName or "")
end

-- Our own entry in Blizzard's finder. PREACharDB.blizzardListed marks it as ours, so
-- that an entry the player made by hand is never touched.
-- Must be called from a click.
function Comm.ListOnBlizzard(bgs)
	if not (C_LFGList and C_LFGList.CreateListing) then return end
	local exists = C_LFGList.HasActiveEntryInfo()
	if exists and not PREACharDB.blizzardListed then
		ns.Print(L["You already have a listing in Blizzard's Group Finder, so PREA left it as it is."])
		return
	end
	local best, bestLevel, activities = {}, {}, {}
	for _, id in ipairs(C_LFGList.GetAvailableActivities(PVP_CATEGORY) or {}) do
		local key = ActivityBG(id)
		if key and bgs:find(key, 1, true) then
			local level = C_LFGList.GetActivityInfoTable(id).minLevel or 0
			if level <= ns.Level() and (not best[key] or level > bestLevel[key]) then best[key], bestLevel[key] = id, level end
		end
	end
	for key in bgs:gmatch(".") do activities[#activities + 1] = best[key] end
	if #activities == 0 then
		ns.Print(L["Blizzard's Group Finder has no activity for these battlegrounds."])
		return
	end
	-- Blizzard's own form requires a role and a play style.
	local roles = C_LFGListRoles.GetRoles()
	if not roles or not (roles.tank or roles.healer or roles.dps) then
		local _, _, role = ns.GetPlayerSpec()
		C_LFGListRoles.SetRoles({ tank = role == "T", healer = role == "H", dps = role == "D" })
	end
	local data = { activityIDs = activities, generalPlaystyle = ns.active.playstyle }
	PREACharDB.blizzardListed = true
	UseClick()
	if exists then
		C_LFGList.UpdateListing(data)
	elseif C_LFGList.CreateListing(data) == false then
		Comm.OnBlizzardFailed()
	end
end

function Comm.OnBlizzardFailed()
	if not PREACharDB.blizzardListed or C_LFGList.HasActiveEntryInfo() then return end
	PREACharDB.blizzardListed = nil
	ns.Print(L["Blizzard's Group Finder refused the listing. Your PREA listing is not affected."])
end

function Comm.UnlistOnBlizzard()
	if not PREACharDB.blizzardListed then return end
	if C_LFGList.HasActiveEntryInfo() then
		UseClick()
		C_LFGList.RemoveListing()
		C_Timer.After(3, function()
			if not ns.active and C_LFGList.HasActiveEntryInfo() then
				ns.Print(L["Your group is still in Blizzard's Group Finder. Please remove it there."])
			end
		end)
	end
	PREACharDB.blizzardListed = nil
end

-- Must be called from a click. maxAge: do nothing when the last search is more recent.
function Comm.SearchBlizzard(maxAge)
	if not (C_LFGList and C_LFGList.Search) or clickUsed == GetTime() then return end
	if GetTime() - lastSearch < (maxAge or 2) then return end
	local ids = C_LFGList.GetAvailableActivities(PVP_CATEGORY)
	if not ids or #ids == 0 then return end
	-- The game only searches its own language unless the others are asked for. It doesn't tell
	-- the language of a listing, so the language filter has to apply here.
	local languages
	if C_LFGList.GetAvailableLanguageSearchFilter then
		languages = {}
		local wanted = PREACharDB.filters.langs
		for _, language in ipairs(C_LFGList.GetAvailableLanguageSearchFilter()) do
			if not next(wanted) or wanted[ns.Lang(language)] then languages[language] = true end
		end
	end
	searching = true
	lastSearch = GetTime()
	UseClick()
	C_LFGList.Search(PVP_CATEGORY, 0, 0, languages, false, nil, ids)
end

local function ReadResult(id)
	local info = C_LFGList.GetSearchResultInfo(id)
	if not info or info.isDelisted or info.hasSelf then return end
	if issecretvalue and issecretvalue(info.leaderName) then return end
	if not info.leaderName then return end
	local leader
	for i = 1, info.numMembers do
		local member = C_LFGList.GetSearchResultPlayerInfo(id, i)
		if member and (member.isLeader or not leader) then leader = member end
	end
	local class = leader and ns.CLASS_BY_FILE[leader.classFilename]
	if not class then return end
	local bgs, other = "", nil
	for _, activityID in ipairs(info.activityIDs) do
		local key = ActivityBG(activityID)
		if key and not bgs:find(key, 1, true) then bgs = bgs .. key end
		if not key and not other then
			local activity = C_LFGList.GetActivityInfoTable(activityID)
			other = activity and (activity.shortName ~= "" and activity.shortName or activity.fullName)
		end
	end
	if bgs == "" and not other then return end
	local lfg, roles = leader.lfgRoles, ""
	if lfg then roles = (lfg.tank and "T" or "") .. (lfg.healer and "H" or "") .. (lfg.dps and "D" or "") end
	return {
		blizzard = true, name = info.leaderName, seen = GetTime(),
		kind = info.numMembers > 1 and "group" or "solo",
		class = class.code, spec = 0, specText = leader.specName, level = leader.level or 0,
		roles = roles ~= "" and roles or "D",
		bgs = bgs, other = bgs == "" and other or nil, count = info.numMembers, want = "", playstyle = info.generalPlaystyle,
		comment = info.comment, -- protected text: may be displayed, never inspected
	}
end

local function StoreResult(id)
	local ok, listing = pcall(ReadResult, id)
	local old = resultNames[id]
	if old then Comm.blizzard[old] = nil end
	resultNames[id] = ok and listing and listing.name or false
	if ok and listing then Comm.blizzard[listing.name] = listing end
end

function Comm.OnSearchResults()
	wipe(resultNames)
	if not searching then return end -- a search made in the game's own window
	searching = false
	wipe(Comm.blizzard)
	local total, results = C_LFGList.GetSearchResults()
	Comm.found = total or 0
	for _, id in ipairs(results or {}) do StoreResult(id) end
	ns.Refresh()
end

-- Details can arrive after the results, and listings change or end.
function Comm.OnResultUpdated(id)
	if resultNames[id] == nil then return end
	StoreResult(id)
	RefreshSoon()
end

function Comm.OnSearchFailed()
	searching = false
	lastSearch = -1000
end

-- /prea status: to check that players can reach each other
function Comm.PrintStatus()
	local function Count(list)
		local solo, group = 0, 0
		for _, l in pairs(list) do
			if l.kind == "solo" then solo = solo + 1 else group = group + 1 end
		end
		return L["%d solo, %d groups"]:format(solo, group)
	end
	ns.Print(L["version %s, channel %s"]:format(ns.VERSION, Comm.ChannelID() and L["connected"] or L["not connected"]))
	ns.Print(L["PREA users online now: %d"]:format(Comm.MemberCount()))
	ns.Print(L["Listings from PREA: %s"]:format(Count(Comm.listings)))
	ns.Print(L["Listings from Blizzard's Group Finder: %s (the game found %d)"]:format(Count(Comm.blizzard), Comm.found))
	ns.Print(L["Messages waiting: %d, last result: %s"]:format(#queue, tostring(Comm.lastResult)))
end

function Comm.Init()
	C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
	C_Timer.NewTicker(5, Comm.Tick)
	C_Timer.NewTicker(0.2, Pump)
	ChatFrameUtil.AddMessageEventFilter("CHAT_MSG_SYSTEM", function(_, _, text) return MissingPlayer(text) ~= nil end)
end
