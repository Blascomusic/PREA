-- SPDX-License-Identifier: GPL-3.0-only
-- Copyright (C) 2026 Blasco
-- Shares listings between players through a hidden chat channel.
local _, ns = ...

local PREFIX = "PREABG"
local VERSION = "3"
local MAX_BYTES = 250
local HEARTBEAT = 75     -- a listing is sent again this often
local EXPIRE = 200       -- and forgotten when not heard for this long
local REPLY_GAP = 20     -- minimum time between two sends of the same listing on request
local QUERY_GAP = 5
local MAX_LISTINGS = 400
local LEAVE_DELAY = 120  -- leave the channel when unlisted and closed for this long

local Comm = { listings = {} }
ns.Comm = Comm

-- Marks our own messages, because the channel echoes them back to us.
local nonce = ("%04x"):format(math.random(0, 65535))
local lastSent, replyPending, lastQuery = -1000, false, -1000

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
		return table.concat({ "S", VERSION, nonce, l.class, l.spec, l.roles, l.level, l.bgs, text }, "~")
	end
	return table.concat({ "G", VERSION, nonce, l.class, l.spec, l.level, l.bgs, l.count, l.size,
		ns.PackRoles(l.need, l.have), l.classes, l.voice and "1" or "0", text }, "~")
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
	if f[1] == "S" and #f == 9 then
		local l = { kind = "solo", class = f[4], spec = Int(f[5], 0, 3), roles = Keys(f[6], IsRole), level = Int(f[7], 1, 99),
			bgs = Keys(f[8], IsBG), comment = "" }
		if ns.CLASS[l.class] and l.spec and l.roles ~= "" and #l.roles <= 2 and l.level and l.bgs ~= "" then return l, f[9] == "1" end
	elseif f[1] == "G" and #f == 13 then
		local l = { kind = "group", class = f[4], spec = Int(f[5], 0, 3), level = Int(f[6], 1, 99),
			bgs = Keys(f[7], IsBG), count = Int(f[8], 1, 40), size = Int(f[9], 2, 15),
			classes = Keys(f[11], IsClass), voice = f[12] == "1", voiceText = "", comment = "" }
		l.need, l.have = ns.UnpackRoles(f[10])
		if l.need and ns.CLASS[l.class] and l.spec and l.level and #l.bgs == 1 and l.count and l.size
			and l.size <= ns.BG[l.bgs].max and l.count < l.size then
			l.want = ns.Want(l)
			return l, f[13] == "1"
		end
	end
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
		if callback then callback() end
		return
	end
	JoinTemporaryChannel(Comm.ChannelName())
	local tries = 0
	local function Check()
		tries = tries + 1
		if Comm.ChannelID() then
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
		end
	end)
end

local function Send(message, retries)
	if C_ChatInfo.InChatMessagingLockdown and C_ChatInfo.InChatMessagingLockdown() then return end
	local id = Comm.ChannelID()
	if not id then return end
	local send = message:match("^C~") and C_ChatInfo.SendAddonMessageLogged or C_ChatInfo.SendAddonMessage
	local result = send(PREFIX, message, "CHANNEL", id)
	local R = Enum.SendAddonMessageResult
	if (result == R.AddonMessageThrottle or result == R.ChannelThrottle) and (retries or 0) < 3 then
		C_Timer.After(2 + math.random() * 2, function()
			-- A listing may have changed or been removed while waiting.
			if message:match("^[SG]~") then
				if not ns.active then return end
				message = Comm.Encode(ns.active)
			elseif message:match("^C~") then
				if not ns.active or not HasText(ns.active) then return end
				message = Comm.EncodeText(ns.active)
			elseif message:match("^X~") and ns.active then
				return
			end
			Send(message, (retries or 0) + 1)
		end)
	end
	return result
end

function Comm.Broadcast()
	if not ns.active then return end
	lastSent = GetTime()
	Send(Comm.Encode(ns.active))
	if HasText(ns.active) then Send(Comm.EncodeText(ns.active)) end
end

function Comm.SendDelist()
	Send("X~" .. VERSION .. "~" .. nonce)
end

-- Asks everyone listed to send their listing again. Returns false when asked too often.
function Comm.Query()
	if GetTime() - lastQuery < QUERY_GAP then return false end
	lastQuery = GetTime()
	Send("Q~" .. VERSION .. "~" .. nonce)
	return true
end

local function Reply()
	if not ns.active or replyPending then return end
	replyPending = true
	-- Random delay so that all listed players do not answer in the same second.
	local wait = math.max(0, REPLY_GAP - (GetTime() - lastSent))
	C_Timer.After(wait + math.random() * 3, function()
		replyPending = false
		Comm.Broadcast()
	end)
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

function Comm.OnMessage(prefix, text, channel, sender, channelName)
	if prefix ~= PREFIX or channel ~= "CHANNEL" then return end
	if issecretvalue and (issecretvalue(text) or issecretvalue(sender)) then return end
	if (channelName or ""):lower() ~= Comm.ChannelName():lower() then return end
	local kind, version, from = text:match("^(%u)~(%w+)~(%w+)")
	if version ~= VERSION or from == nonce then return end
	if kind == "Q" then
		Reply()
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
		if isNew then ns.OnArrival(listing) end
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
function Comm.ListOnBlizzard(bgKey)
	if not (C_LFGList and C_LFGList.CreateListing) then return end
	local exists = C_LFGList.HasActiveEntryInfo()
	if exists and not PREACharDB.blizzardListed then
		ns.Print("You already have a listing in Blizzard's Group Finder, so PREA left it as it is.")
		return
	end
	local best, bestLevel
	for _, id in ipairs(C_LFGList.GetAvailableActivities(PVP_CATEGORY) or {}) do
		if ActivityBG(id) == bgKey then
			local level = C_LFGList.GetActivityInfoTable(id).minLevel or 0
			if level <= ns.Level() and (not best or level > bestLevel) then best, bestLevel = id, level end
		end
	end
	if not best then
		ns.Print("Blizzard's Group Finder has no activity for this battleground.")
		return
	end
	-- Blizzard's own form requires a role and a play style.
	local roles = C_LFGListRoles.GetRoles()
	if not roles or not (roles.tank or roles.healer or roles.dps) then
		local _, _, role = ns.GetPlayerSpec()
		C_LFGListRoles.SetRoles({ tank = role == "T", healer = role == "H", dps = role == "D" })
	end
	local data = { activityIDs = { best }, generalPlaystyle = Enum.LFGEntryGeneralPlaystyle.FunSerious }
	PREACharDB.blizzardListed = true
	if exists then
		C_LFGList.UpdateListing(data)
	elseif C_LFGList.CreateListing(data) == false then
		Comm.OnBlizzardFailed()
	end
end

function Comm.OnBlizzardFailed()
	if not PREACharDB.blizzardListed or C_LFGList.HasActiveEntryInfo() then return end
	PREACharDB.blizzardListed = nil
	ns.Print("Blizzard's Group Finder refused the listing. Your PREA listing is not affected.")
end

function Comm.UnlistOnBlizzard()
	if not PREACharDB.blizzardListed then return end
	if C_LFGList.HasActiveEntryInfo() then
		C_LFGList.RemoveListing()
		C_Timer.After(3, function()
			if not ns.active and C_LFGList.HasActiveEntryInfo() then
				ns.Print("Your group is still in Blizzard's Group Finder. Please remove it there.")
			end
		end)
	end
	PREACharDB.blizzardListed = nil
end

-- Must be called from a click.
function Comm.SearchBlizzard()
	if not (C_LFGList and C_LFGList.Search) then return end
	local ids = {}
	for _, id in ipairs(C_LFGList.GetAvailableActivities(PVP_CATEGORY) or {}) do
		if ActivityBG(id) then ids[#ids + 1] = id end
	end
	if #ids == 0 then return end
	searching = true
	C_LFGList.Search(PVP_CATEGORY, 0, 0, nil, false, nil, ids)
end

local function ReadResult(id)
	local info = C_LFGList.GetSearchResultInfo(id)
	if not info or info.isDelisted or info.hasSelf then return end
	if issecretvalue and issecretvalue(info.leaderName) then return end
	if not info.leaderName then return end
	local leader
	for i = 1, info.numMembers do
		local member = C_LFGList.GetSearchResultPlayerInfo(id, i)
		if member and (member.isLeader or info.numMembers == 1) then leader = member break end
	end
	local class = leader and ns.CLASS_BY_FILE[leader.classFilename]
	if not class then return end
	local bgs = ""
	for _, activityID in ipairs(info.activityIDs) do
		local key = ActivityBG(activityID)
		if key and not bgs:find(key, 1, true) then bgs = bgs .. key end
	end
	if bgs == "" then return end
	local lfg, roles = leader.lfgRoles, ""
	if lfg then roles = (lfg.tank and "T" or "") .. (lfg.healer and "H" or "") .. (lfg.dps and "D" or "") end
	return {
		blizzard = true, name = info.leaderName, seen = GetTime(),
		kind = info.numMembers > 1 and "group" or "solo",
		class = class.code, spec = 0, specText = leader.specName, level = leader.level or 0,
		roles = roles ~= "" and roles or "D",
		bgs = bgs, count = info.numMembers, want = "",
		comment = info.comment, -- protected text: may be displayed, never inspected
	}
end

function Comm.OnSearchResults()
	if not searching then return end
	searching = false
	wipe(Comm.blizzard)
	local _, results = C_LFGList.GetSearchResults()
	for _, id in ipairs(results or {}) do
		local ok, listing = pcall(ReadResult, id)
		if ok and listing then Comm.blizzard[listing.name] = listing end
	end
	ns.Refresh()
end

function Comm.OnSearchFailed() searching = false end

function Comm.Init()
	C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
	C_Timer.NewTicker(5, Comm.Tick)
end
