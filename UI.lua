-- SPDX-License-Identifier: GPL-3.0-only
-- Copyright (C) 2026 Blasco
-- The window: choice, two forms, and the lists.
local _, ns = ...
local W, Comm = ns.W, ns.Comm
local UI = {}
ns.UI = UI

local WIDTH, HEIGHT = 600, 512
local ROWS, ROW_HEIGHT = 8, 36
local ROW_WIDTH = 512
local pages, form, detected = {}, nil, nil
local listTab = "solo" -- which list is open in group mode
local offset = 0

local function BGLabel(bg)
	return bg.name .. (ns.weekly == bg.key and "  " .. W.STAR .. " |cffffd100Battleground of the week|r" or "")
end

-- Battlegrounds above the player's level are greyed out.
local function UpdateBGCheck(check, bg, checked)
	local open = ns.CanPlay(bg)
	check:SetLocked(not open)
	check.label:SetText(open and BGLabel(bg) or ("%s (level %d)"):format(bg.name, bg.minLevel))
	check:SetChecked(open and checked)
end

local function BGShort(keys)
	local out = {}
	for _, bg in ipairs(ns.BGS) do
		if keys:find(bg.key, 1, true) then
			out[#out + 1] = (ns.weekly == bg.key and "|cffffd100%s|r" or "%s"):format(bg.short)
		end
	end
	return table.concat(out, " ") .. (ns.weekly and keys:find(ns.weekly, 1, true) and " " .. W.STAR or "")
end

----------------------------------------------------------------------
-- Window
----------------------------------------------------------------------
local function CreateWindow()
	local f = CreateFrame("Frame", "PREAFrame", UIParent)
	UI.frame = f
	f:SetSize(WIDTH, HEIGHT)
	f:SetPoint("CENTER")
	f:SetHitRectInsets(10, 34, 12, 75)
	f:SetFrameStrata("HIGH")
	f:SetToplevel(true)
	f:SetMovable(true)
	f:SetClampedToScreen(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", f.StopMovingOrSizing)
	f:Hide()
	tinsert(UISpecialFrames, "PREAFrame") -- Escape closes it

	-- The character window art, with its plain middle part stretched to the width we need.
	local base = "Interface\\PaperDollInfoFrame\\UI-Character-General-"
	local middle = WIDTH - 160 - 128
	for i, side in ipairs({ "Top", "Bottom" }) do
		local y = (i - 1) * 256
		W.Texture(f, "BORDER", base .. side .. "Left", 0, y, 160, 256, 0, 0.625, 0, 1)
		W.Texture(f, "BORDER", base .. side .. "Left", 160, y, middle, 256, 0.625, 0.99, 0, 1)
		W.Texture(f, "BORDER", base .. side .. "Right", 160 + middle, y, 128, 256)
	end
	local portrait = W.Texture(f, "BACKGROUND", "Interface\\Icons\\INV_BannerPVP_01", 7, 6, 60, 60)
	local mask = f:CreateMaskTexture()
	mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
	mask:SetAllPoints(portrait)
	portrait:AddMaskTexture(mask)
	f.portrait = portrait

	f.title = W.Text(f, "GameFontNormalLarge", 74, 15, WIDTH - 140, "CENTER")
	f.title:SetText("PREA")
	f.weekly = W.Text(f, "GameFontHighlight", 80, 40, WIDTH - 170, "CENTER")
	f.bracket = W.Text(f, "GameFontNormalSmall", 80, 57, WIDTH - 170, "CENTER")
	W.IconButton(f, "Interface\\Buttons\\UI-OptionsButton", WIDTH - 72, 39, "About and settings", function()
		UI.ShowPage(UI.page == "settings" and UI.lastPage or "settings")
	end)

	local close = CreateFrame("Button", nil, f)
	close:SetPoint("TOPRIGHT", -30, -8)
	close:SetSize(32, 32)
	close:SetNormalTexture("Interface\\Buttons\\UI-Panel-MinimizeButton-Up")
	close:SetPushedTexture("Interface\\Buttons\\UI-Panel-MinimizeButton-Down")
	close:SetHighlightTexture("Interface\\Buttons\\UI-Panel-MinimizeButton-Highlight")
	close:GetHighlightTexture():SetBlendMode("ADD")
	close:SetScript("OnClick", function() f:Hide() end)

	f.error = W.Text(f, "GameFontRedSmall", 136, 400, 244, "CENTER")
	f.error:SetWordWrap(true)

	f:SetScript("OnShow", function()
		W.Sound(SOUNDKIT.IG_CHARACTER_INFO_OPEN)
		ns.weekly = ns.GetWeeklyBG()
		ns.ClearAlerts()
		Comm.Join(Comm.Query)
		UI.ShowPage(ns.active and "list" or "home")
	end)
	f:SetScript("OnHide", function()
		W.Sound(SOUNDKIT.IG_CHARACTER_INFO_CLOSE)
		if not ns.active then Comm.LeaveSoon() end
	end)
end

local function Page(name)
	local page = CreateFrame("Frame", nil, UI.frame)
	page:SetAllPoints(UI.frame)
	page:Hide()
	pages[name] = page
	return page
end

function UI.ShowPage(name)
	if name == "settings" and UI.page ~= "settings" then UI.lastPage = UI.page end
	UI.page = name
	UI.frame.error:SetText("")
	for key, page in pairs(pages) do page:SetShown(key == name) end
	offset = 0
	pages.list.scroll:SetValue(0)
	UI.Update()
end

-- "mode" is what the player came for: "solo" or "group".
local function Mode()
	return ns.active and ns.active.kind or form.mode
end

local function Submit(queue, data)
	local ok, reason = queue(data)
	if not ok then
		UI.frame.error:SetText(reason)
		return
	end
	listTab = "solo"
	ns.RefreshQueue()
	UI.ShowPage("list")
end

----------------------------------------------------------------------
-- Page 1: alone or with a group?
----------------------------------------------------------------------
local function CreateHome()
	local p = Page("home")
	local function Choice(y, title, text, mode, page)
		local head = W.Text(p, "GameFontNormalLarge", 40, y, WIDTH - 110, "CENTER")
		head:SetText(title)
		local body = W.Text(p, "GameFontHighlight", 40, y + 24, WIDTH - 110, "CENTER")
		body:SetText(text)
		p[mode] = W.Button(p, title, (WIDTH - 24 - 200) / 2, y + 48, 200, 28, function()
			form.mode = mode
			Comm.SearchBlizzard(20) -- ready by the time the list opens
			UI.ShowPage(page)
		end)
	end
	Choice(120, "Queue solo", "List yourself and wait for a premade group to invite you.", "solo", "soloForm")
	Choice(250, "Create a group", "List your group and pick the players you need.", "group", "groupForm")
end

----------------------------------------------------------------------
-- Page 2a: solo form
----------------------------------------------------------------------
-- form.roles holds one or two role keys, oldest first.
function UI.ToggleRole(key)
	local roles = form.roles
	if not roles:find(key, 1, true) then
		form.roles = roles:sub(-1) .. key
	elseif #roles > 1 then
		form.roles = roles:gsub(key, "")
	end
end

local function CreateSoloForm()
	local p = Page("soloForm")
	W.Text(p, "GameFontNormalLarge", 40, 89):SetText("Your character")
	p.classIcon = W.Texture(p, "ARTWORK", W.CLASS_SHEET, 40, 112, 36, 36)
	p.class = W.Text(p, "GameFontNormalLarge", 86, 112, 240)
	p.detected = W.Text(p, "GameFontDisableSmall", 86, 134, 230)

	W.Text(p, "GameFontNormalLarge", 340, 89):SetText("Your roles (up to 2)")
	p.roles = {}
	for i, role in ipairs(ns.ROLES) do
		local b = W.RoleToggle(p, role, 340 + (i - 1) * 62, 112, 36, function()
			UI.ToggleRole(role.key)
			UI.Update()
		end)
		b.label = W.Text(b, "GameFontHighlightSmall", -10, 39, 56, "CENTER")
		b.label:SetText(role.name)
		p.roles[role.key] = b
	end

	W.Text(p, "GameFontNormalLarge", 40, 179):SetText("Battlegrounds you want to play")
	p.bgs = {}
	for i, bg in ipairs(ns.BGS) do
		p.bgs[bg.key] = W.Check(p, "", 40, 200 + (i - 1) * 26, 400, function(on) form.solo.bgs[bg.key] = on or nil end)
	end

	W.Text(p, "GameFontNormalLarge", 40, 291):SetText("Comment")
	p.comment = W.Edit(p, "Rank, gear, availability...", 38, 312, WIDTH - 92, 120, function(text) form.solo.comment = text end)

	W.Button(p, "Back", 30, 400, 100, 24, function() UI.ShowPage("home") end)
	W.Button(p, "Find a group", WIDTH - 54 - 160, 400, 160, 24, function()
		Submit(ns.QueueSolo, { bgs = form.solo.bgs, roles = form.roles, comment = form.solo.comment })
	end)
end

----------------------------------------------------------------------
-- Page 2b: group form
----------------------------------------------------------------------
local function CreateGroupForm()
	local p = Page("groupForm")
	W.Text(p, "GameFontNormalLarge", 40, 89):SetText("Battleground")
	p.bgs = {}
	for i, bg in ipairs(ns.BGS) do
		p.bgs[bg.key] = W.Check(p, "", 40, 110 + (i - 1) * 26, 320, function()
			form.group.bg = bg.key
			Comm.SearchBlizzard(20)
			form.group.size = math.min(form.group.size, bg.max)
			UI.Update()
		end, true)
	end

	W.Text(p, "GameFontNormalLarge", 400, 89):SetText("Group size")
	p.size = W.Dropdown(p, 400, 108, 146, function()
		local items = {}
		for n = 2, ns.BG[form.group.bg].max do items[#items + 1] = { value = n, text = n .. " players" } end
		return items
	end, function(n) return form.group.size == n end, function(n)
		form.group.size = n
		UI.Update()
	end,
	function() return form.group.size .. " players" end)
	p.members = W.Text(p, "GameFontHighlightSmall", 404, 146, 142)

	W.Text(p, "GameFontNormalLarge", 40, 193):SetText("I'm looking for")
	W.Text(p, "GameFontDisableSmall", 172, 198):SetText("(optional - roles count the whole group, you included)")
	local function ToggleWant(key)
		form.group.want[key] = not form.group.want[key] or nil
		Comm.SearchBlizzard(20)
		UI.Update()
	end
	p.want = {}
	p.need = {}
	local roles = W.Box(p, "Roles", 38, 212, 198, 80)
	for i, role in ipairs(ns.ROLES) do
		p.need[role.key] = W.RoleCounter(roles, role, 10 + (i - 1) * 61, 24, function(delta)
			form.group.need[role.key] = form.group.need[role.key] + delta
			Comm.SearchBlizzard(20)
			UI.Update()
		end)
	end
	local classes = W.Box(p, "Classes", 242, 212, 304, 80)
	for i, class in ipairs(ns.CLASSES) do
		p.want[class.code] = W.ClassToggle(classes, class, 9 + (i - 1) * 32, 32, 28, function() ToggleWant(class.code) end)
	end

	p.voice = W.Check(p, "Voice chat", 38, 299, 90, function(on)
		form.group.voice = on
		UI.Update()
	end)
	p.voiceText = W.Edit(p, "Discord, TeamSpeak, in-game voice...", 160, 298, WIDTH - 214, 40, function(text) form.group.voiceText = text end)
	W.Text(p, "GameFontNormalLarge", 64, 333):SetText("Comment")
	p.comment = W.Edit(p, "Start time, strategy, requirements...", 160, 329, WIDTH - 214, 120, function(text) form.group.comment = text end)
	p.blizzard = W.Check(p, "Also list my group in Blizzard's Group Finder", 38, 362, 400, function(on) form.group.blizzard = on end)
	W.Tooltip(p.blizzard, function(_, tip)
		tip:AddLine("Blizzard's Group Finder")
		tip:AddLine("Players without PREA can find you too. Your comment and the roles you want are only visible in PREA.", 1, 1, 1, true)
	end)

	W.Button(p, "Back", 30, 400, 100, 24, function() UI.ShowPage("home") end)
	W.Button(p, "Find Players", WIDTH - 54 - 160, 400, 160, 24, function() Submit(ns.QueueGroup, form.group) end)
end

----------------------------------------------------------------------
-- Page 3: the lists
----------------------------------------------------------------------
local function RowTooltip(row, tip)
	local l = row.listing
	if not l then return false end
	tip:AddLine(l.name, W.ClassColor(l.class))
	local class = ns.CLASS[l.class]
	local spec = l.specText or ns.SpecName(class, l.spec)
	tip:AddLine((l.level > 0 and ("Level %d "):format(l.level) or "") .. (spec and spec .. " " or "") .. class.name, 1, 1, 1)
	for _, bg in ipairs(ns.BGS) do
		if l.bgs:find(bg.key, 1, true) then tip:AddLine(BGLabel(bg), 1, 1, 1) end
	end
	if l.other then tip:AddLine(l.other, 1, 1, 1) end
	if l.kind == "group" then
		tip:AddLine(l.size and ("Players: %d of %d"):format(l.count, l.size) or ("Players: %d"):format(l.count), 1, 1, 1)
		for _, role in ipairs(ns.ROLES) do
			if l.need and l.need[role.key] > 0 then
				tip:AddLine(("%s %s: %d of %d"):format(W.RoleMarkup(role.key, 14), role.name, l.have[role.key], l.need[role.key]), 1, 1, 1)
			end
		end
		if l.classes and l.classes ~= "" then
			tip:AddLine("Classes wanted:")
			for key in l.classes:gmatch(".") do tip:AddLine(W.ClassMarkup(key, 14) .. " " .. W.Colored(key, ns.CLASS[key].name), 1, 1, 1) end
		end
		if l.voice then tip:AddLine("Voice chat: " .. (l.voiceText ~= "" and l.voiceText or "yes"), 0.5, 0.8, 1, true) end
	end
	-- The comment from Blizzard's finder is protected text, so it is shown without being read.
	if l.blizzard then
		tip:AddLine(l.comment, 0.8, 0.8, 0.8, true)
		tip:AddLine("Listed in Blizzard's Group Finder", 0.5, 0.5, 0.5)
	elseif l.comment ~= "" then
		tip:AddLine(l.comment, 0.8, 0.8, 0.8, true)
	end
end

local function CanAsk(l)
	return not l.asked or GetTime() - l.asked >= 10
end

local function Ask(l)
	ns.AskInvitation(l)
	l.asked = GetTime()
	UI.Update()
	C_Timer.After(10, UI.Update)
end

-- Right click on a row: the same kind of menu as in the game's own lists.
local function OpenMenu(row, l)
	if not l then return end
	GameTooltip:Hide()
	local mode = Mode()
	MenuUtil.CreateContextMenu(row, function(_, root)
		root:CreateTitle(l.name)
		root:CreateButton("Send message", function() ns.SendMessage(l.name) end)
		if l.kind == "solo" then
			root:CreateButton("Invite", function() ns.Invite(l.name) end)
		elseif mode == "solo" then
			root:CreateButton("Ask for invitation", function() Ask(l) end):SetEnabled(CanAsk(l))
		end
		root:CreateButton("Ignore", function() C_FriendList.AddIgnore(l.name) end)
		root:CreateButton("Cancel", function() end)
	end)
end

local function CreateRow(p, i)
	local row = CreateFrame("Button", nil, p)
	row:SetPoint("TOPLEFT", 24, -(100 + (i - 1) * ROW_HEIGHT))
	row:SetSize(ROW_WIDTH, ROW_HEIGHT)
	if i % 2 == 0 then
		local stripe = row:CreateTexture(nil, "BACKGROUND")
		stripe:SetAllPoints(row)
		stripe:SetColorTexture(1, 1, 1, 0.05)
	end
	row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
	row:GetHighlightTexture():SetBlendMode("ADD")
	row.name = W.Text(row, "GameFontNormal", 6, 5, 136)
	row.comment = W.Text(row, "GameFontDisableSmall", 6, 21, 298)
	row.col1 = W.Text(row, "GameFontHighlightSmall", 146, 5, 110)
	row.col2 = W.Text(row, "GameFontHighlightSmall", 212, 5, 40)
	row.col3 = W.Text(row, "GameFontHighlightSmall", 256, 5, 92)
	row.message = W.Button(row, "Send message", 0, 8, 90, 20, function() ns.SendMessage(row.listing.name) end)
	row.invite = W.Button(row, "Invite", 0, 8, 66, 20, function(self)
		ns.Invite(row.listing.name)
		self:Disable()
		C_Timer.After(5, function() self:Enable() end)
	end)
	row.ask = W.Button(row, "Ask for invitation", 0, 8, 108, 20, function() Ask(row.listing) end)
	row:RegisterForClicks("RightButtonUp")
	row:SetScript("OnClick", function(self) OpenMenu(self, self.listing) end)
	W.Tooltip(row, RowTooltip)
	row:EnableMouseWheel(true)
	row:SetScript("OnMouseWheel", function(_, delta) p.scroll:SetValue(p.scroll:GetValue() - delta) end)
	return row
end

local function Place(button, right)
	button:ClearAllPoints()
	button:SetPoint("TOPLEFT", right - button:GetWidth(), -8)
	button:Show()
	return right - button:GetWidth() - 2
end

-- Name, then the three other columns: { x, width }
local COLUMNS = {
	solo = { { 6, 136 }, { 146, 108 }, { 254, 1 }, { 256, 92 } },
	group = { { 6, 132 }, { 140, 54 }, { 194, 30 }, { 226, 82 } },
}
local function PlaceColumn(text, col, y, x)
	text:ClearAllPoints()
	text:SetPoint("TOPLEFT", (x or 0) + col[1], -y)
	text:SetWidth(col[2])
end

local function FillRow(row, l, mode)
	row.listing = l
	row:Show()
	row.name:SetText(l.name)
	row.name:SetTextColor(W.ClassColor(l.class))
	row.comment:SetText(l.comment)
	row.message:Hide() row.invite:Hide() row.ask:Hide()
	local cols = COLUMNS[l.kind]
	for i, cell in ipairs({ row.col1, row.col2, row.col3 }) do PlaceColumn(cell, cols[i + 1], 5) end
	local right = ROW_WIDTH - 4
	if l.kind == "solo" then
		local spec = l.specText or ns.SpecName(ns.CLASS[l.class], l.spec) or ns.CLASS[l.class].name
		local icons = l.roles:gsub(".", function(key) return W.RoleMarkup(key, 15) end)
		row.col1:SetText(icons .. " " .. spec)
		row.col2:SetText("")
		row.col3:SetText(l.other or BGShort(l.bgs))
		right = Place(row.invite, right)
	else
		row.col1:SetText(l.other or BGShort(l.bgs))
		row.col2:SetText(l.size and l.count .. "/" .. l.size or tostring(l.count))
		-- Missing roles with their number, then classes while there is room.
		local icons, room, hidden = "", 76, 0
		for key in l.want:gmatch(".") do
			local missing = ns.ROLE[key] and l.need[key] - l.have[key]
			local width = missing and (missing > 9 and 29 or 23) or 14
			if hidden == 0 and room >= width then
				icons, room = icons .. W.WantMarkup(key, 14) .. (missing and missing .. " " or ""), room - width
			else
				hidden = hidden + 1
			end
		end
		row.col3:SetText(l.want == "" and "Anyone" or icons .. (hidden > 0 and "+" .. hidden or ""))
		if mode == "solo" then
			row.ask:SetEnabled(CanAsk(l))
			right = Place(row.ask, right)
		end
	end
	Place(row.message, right)
end

local function CreateList()
	local p = Page("list")
	p.headers = {}
	for i = 1, 4 do p.headers[i] = W.Text(p, "GameFontNormalSmall", 24, 82, 90) end
	p.all = W.Check(p, "All battlegrounds", 380, 76, 116, function(on)
		form.showAll = on
		Comm.SearchBlizzard(20)
		UI.Update()
	end)
	p.all.label:SetFontObject("GameFontHighlightSmall")
	p.rows = {}
	p.scroll = W.ScrollBar(p, 24 + ROW_WIDTH, 100, ROWS * ROW_HEIGHT, function(value)
		if value ~= offset then
			offset = value
			UI.Update()
		end
	end)
	for i = 1, ROWS do p.rows[i] = CreateRow(p, i) end
	p.empty = W.Text(p, "GameFontDisable", 40, 220, WIDTH - 110, "CENTER")
	p.online = W.Text(p, "GameFontDisableSmall", 40, 242, WIDTH - 110, "CENTER")

	p.edit = W.Button(p, "Back", 24, 402, 90, 24, function()
		UI.ShowPage(Mode() == "solo" and "soloForm" or "groupForm")
	end)
	p.leave = W.Button(p, "Leave queue", 116, 402, 110, 24, function()
		local mode = Mode()
		ns.Unqueue()
		UI.ShowPage(mode == "solo" and "soloForm" or "groupForm")
	end)
	p.status = W.Text(p, "GameFontHighlightSmall", 240, 408, 306, "RIGHT")
	p.refresh = W.IconButton(p, "Interface\\Buttons\\UI-RefreshButton", 526, 73, "Refresh the queue", function(self)
		ns.RefreshQueue()
		self:Disable()
		C_Timer.After(5, function() self:Enable() end)
	end)

	p.tabSolo = W.Tab(p, 24, 433, 140, function() listTab = "solo" Comm.SearchBlizzard(20) UI.ShowPage("list") end)
	p.tabGroup = W.Tab(p, 160, 433, 140, function() listTab = "group" Comm.SearchBlizzard(20) UI.ShowPage("list") end)
end

-- "1/2 tanks, 2/3 healers" with icons, red while someone is missing
local function RoleProgress(l)
	local out = ""
	for _, role in ipairs(ns.ROLES) do
		local need, have = l.need[role.key], l.have[role.key]
		if need > 0 then
			out = out .. ("  %s|cff%s%d/%d|r"):format(W.RoleMarkup(role.key, 14), have >= need and "20ff20" or "ff6060", have, need)
		end
	end
	return out
end

local function UpdateList(p)
	local mode = Mode()
	local kind = mode == "solo" and "group" or listTab
	local bgs, want
	if mode == "group" then
		bgs = ns.active and ns.active.bgs or form.group.bg
		if ns.active then want = ns.active.want end
	else
		bgs = ns.active and ns.active.bgs or ""
		for _, bg in ipairs(ns.BGS) do
			if not ns.active and form.solo.bgs[bg.key] then bgs = bgs .. bg.key end
		end
	end
	if form.showAll or bgs == "" then bgs = nil end

	local labels = kind == "solo" and { "Name", "Role", "", "Battlegrounds" } or { "Leader", "BG", "Size", "Looking for" }
	for i, header in ipairs(p.headers) do
		header:SetText(labels[i])
		PlaceColumn(header, COLUMNS[kind][i], 82, 24)
	end
	p.all:SetChecked(form.showAll)

	local list = ns.GetListings(kind, bgs, kind == "solo" and want or nil)
	p.scroll:SetRange(math.max(0, #list - ROWS))
	offset = math.min(offset, math.max(0, #list - ROWS))
	for i, row in ipairs(p.rows) do
		local listing = list[i + offset]
		if listing then
			FillRow(row, listing, mode)
		else
			row.listing = nil
			row:Hide()
		end
	end
	p.empty:SetShown(#list == 0)
	p.empty:SetText(kind == "solo" and "No solo player in the queue right now." or "No group in the queue right now.")
	p.online:SetShown(#list == 0)
	p.online:SetText(("PREA users online now: %d - Found in Blizzard's Group Finder: %d"):format(Comm.MemberCount(), Comm.found))

	p.leave:SetEnabled(ns.active ~= nil)
	if ns.active and Comm.ChannelID() then
		p.status:SetText("|cff20ff20In queue:|r " .. BGShort(ns.active.bgs)
			.. (ns.active.kind == "group" and ("  %d/%d"):format(ns.active.count, ns.active.size) .. RoleProgress(ns.active) or ""))
	elseif ns.active then
		p.status:SetText("|cffff8020Connecting...|r")
	else
		p.status:SetText("Not in queue")
	end

	p.tabSolo:SetShown(mode == "group")
	p.tabGroup:SetShown(mode == "group")
	if mode == "group" then
		p.tabSolo.text:SetText("Solo players")
		p.tabGroup.text:SetText("Groups in queue")
		p.tabSolo:SetActive(listTab == "solo")
		p.tabGroup:SetActive(listTab == "group")
	end
end

----------------------------------------------------------------------
-- Settings
----------------------------------------------------------------------
local SCALES = { { "small", "Small", 0.8 }, { "medium", "Medium", 1 }, { "big", "Big", 1.25 } }

-- Resizes the window around its centre.
function UI.ApplyScale()
	local f = UI.frame
	local x, y = f:GetCenter()
	local old = f:GetScale()
	for _, scale in ipairs(SCALES) do
		if scale[1] == PREADB.scale then
			f:SetScale(scale[3])
			if x then
				f:ClearAllPoints()
				f:SetPoint("CENTER", UIParent, "BOTTOMLEFT", x * old / scale[3], y * old / scale[3])
			end
		end
	end
end

local ABOUT = {
	{ "GameFontNormalLarge", "Welcome to PREA, your PvP Premade companion." },
	{ "GameFontHighlight", "Because Forever is all about the community, PREA has been created to connect PvP players and create groups to queue battlegrounds together." },
	{ "GameFontHighlight", "PREA is open source and all your feedback to make it better is appreciated!" },
	{ "GameFontHighlight", "The addon will be in constant improvement, bringing significant features to make community PvP a thing again." },
	{ "GameFontNormalLarge", "Commands", 22 },
	{ "GameFontHighlight", "|cffffd100/prea|r - Open or close the addon." },
	{ "GameFontDisableSmall", "Free and open source (GPL v3). PREA is a community project, not affiliated with or endorsed by Blizzard Entertainment.", 18 },
}

local settingsTab = "settings"

local function CreateSettings()
	local p = Page("settings")
	p.about = CreateFrame("Frame", nil, p)
	p.about:SetAllPoints(p)
	local above
	for _, line in ipairs(ABOUT) do
		local text = W.Text(p.about, line[1], 44, 100, WIDTH - 118)
		text:SetWordWrap(true)
		text:SetSpacing(3)
		text:SetText(line[2])
		if above then
			text:ClearAllPoints()
			text:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -(line[3] or 12))
		end
		above = text
	end

	p.options = CreateFrame("Frame", nil, p)
	p.options:SetAllPoints(p)
	W.Text(p.options, "GameFontNormalLarge", 44, 97):SetText("Window size")
	p.scales = {}
	for i, scale in ipairs(SCALES) do
		p.scales[scale[1]] = W.Check(p.options, scale[2], 44, 120 + (i - 1) * 26, 120, function()
			PREADB.scale = scale[1]
			UI.ApplyScale()
			UI.Update()
		end, true)
	end

	W.Text(p.options, "GameFontNormalLarge", 44, 209):SetText("Alerts and sounds")
	p.toggles = {}
	for i, option in ipairs({
		{ "alertSound", "Play a sound when a matching player or group joins the queue" },
		{ "chatAlerts", "Write a line in chat when a matching player or group joins the queue" },
		{ "uiSounds", "Play sounds in the PREA window" },
		{ "minimap", "Show the minimap button (the red dot for alerts is on it)" },
	}) do
		p.toggles[option[1]] = W.Check(p.options, option[2], 44, 230 + (i - 1) * 26, 460, function(on)
			PREADB[option[1]] = on
			UI.minimap:SetShown(PREADB.minimap)
		end)
	end
	W.Text(p.options, "GameFontDisableSmall", 48, 346, WIDTH - 120):SetText("Players on your ignore list (/ignore) never show up in PREA.")

	if ns.GITHUB ~= "" then -- a link the player can select and copy
		W.Text(p.about, "GameFontNormalLarge", 44, 352):SetText("Source code and feedback")
		local link
		link = W.Edit(p.about, "", 42, 370, WIDTH - 100, 200, function(text)
			if text ~= ns.GITHUB then link:SetText(ns.GITHUB) end
		end)
		link:SetText(ns.GITHUB)
		link:SetCursorPosition(0)
		link:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
	end

	W.Text(p, "GameFontDisableSmall", 240, 408, 306, "RIGHT"):SetText("Version " .. ns.VERSION)
	W.Button(p, "Back", 30, 400, 100, 24, function() UI.ShowPage(UI.lastPage or "home") end)
	-- Same switch as the tabs under the window, but inside it.
	p.switch = W.Button(p, "", 134, 400, 100, 24, function()
		settingsTab = settingsTab == "about" and "settings" or "about"
		UI.Update()
	end)
	local function Tab(x, key, name)
		local tab = W.Tab(p, x, 433, 110, function()
			settingsTab = key
			UI.Update()
		end)
		tab.text:SetText(name)
		return tab
	end
	p.tabAbout, p.tabOptions = Tab(24, "about", "About"), Tab(130, "settings", "Settings")
end

----------------------------------------------------------------------
-- Refresh what is on screen
----------------------------------------------------------------------
function UI.Update()
	local f = UI.frame
	if not f or not f:IsShown() or not form then return end
	local weekly = ns.BG[ns.weekly]
	f.weekly:SetText(weekly and W.STAR .. " Battleground of the week: |cffffd100" .. weekly.name .. "|r " .. W.STAR or "")
	local open = ns.Level() >= ns.MIN_LEVEL
	f.bracket:SetText(open and ("Level %d - your bracket: %s"):format(ns.Level(), ns.BracketText(ns.Level())) or "Battlegrounds open at level 10")

	local page = pages[UI.page]
	if UI.page == "home" then
		page.solo:SetEnabled(open)
		page.group:SetEnabled(open)
	elseif UI.page == "settings" then
		page.about:SetShown(settingsTab == "about")
		page.options:SetShown(settingsTab == "settings")
		page.switch:SetText(settingsTab == "about" and "Settings" or "About")
		page.tabAbout:SetActive(settingsTab == "about")
		page.tabOptions:SetActive(settingsTab == "settings")
		for key, check in pairs(page.toggles) do check:SetChecked(PREADB[key]) end
		for key, check in pairs(page.scales) do check:SetChecked(PREADB.scale == key) end
	elseif UI.page == "soloForm" then
		local class, spec, role = ns.GetPlayerSpec()
		if detected ~= spec then -- first display, or talents changed: use the role of the spec
			detected, form.roles = spec, role
		end
		local c = class.icon
		page.classIcon:SetTexCoord(c[1] / 256, c[2] / 256, c[3] / 256, c[4] / 256)
		page.class:SetText(ns.SpecClassText(class, spec))
		page.class:SetTextColor(W.ClassColor(class.code))
		page.detected:SetText(spec > 0 and "Detected from your talents" or "No talent points spent yet")
		for key, b in pairs(page.roles) do
			local on = form.roles:find(key, 1, true) ~= nil
			b:SetOn(on)
			b.label:SetTextColor(unpack(on and W.WHITE or W.GREY))
		end
		for key, check in pairs(page.bgs) do
			UpdateBGCheck(check, ns.BG[key], form.solo.bgs[key])
		end
	elseif UI.page == "groupForm" then
		if not ns.CanPlay(ns.BG[form.group.bg]) then
			form.group.bg = "W" -- the first one to open
			form.group.size = math.min(form.group.size, ns.BG.W.max)
		end
		for key, check in pairs(page.bgs) do UpdateBGCheck(check, ns.BG[key], form.group.bg == key) end
		page.size:Update()
		local need = form.group.need
		-- A smaller group size takes away DPS first.
		for _, key in ipairs({ "D", "T", "H" }) do
			need[key] = math.max(0, math.min(need[key], need[key] + form.group.size - (need.T + need.H + need.D)))
		end
		for key, counter in pairs(page.need) do counter:SetValue(need[key], need.T + need.H + need.D < form.group.size) end
		page.blizzard:SetChecked(form.group.blizzard)
		for key, toggle in pairs(page.want) do toggle:SetOn(form.group.want[key] or false) end
		page.voice:SetChecked(form.group.voice)
		page.voiceText:SetEnabled(form.group.voice)
		page.voiceText:SetAlpha(form.group.voice and 1 or 0.4)
		page.members:SetText(("In your group now: %d"):format(ns.GroupCount()))
	elseif UI.page == "list" then
		UpdateList(page)
	end
end

function UI.Toggle()
	UI.frame:SetShown(not UI.frame:IsShown())
end

----------------------------------------------------------------------
-- Minimap button
----------------------------------------------------------------------
local function CreateMinimapButton()
	local b = CreateFrame("Button", "PREAMinimapButton", Minimap)
	UI.minimap = b
	b:SetSize(31, 31)
	b:SetFrameStrata("MEDIUM")
	b:SetFrameLevel(8)
	b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
	b:GetHighlightTexture():SetBlendMode("ADD")
	b.icon = W.Texture(b, "BACKGROUND", "Interface\\Icons\\INV_BannerPVP_01", 7, 6, 18, 18, 0.08, 0.92, 0.08, 0.92)
	W.Texture(b, "OVERLAY", "Interface\\Minimap\\MiniMap-TrackingBorder", 0, 0, 53, 53)
	local top = CreateFrame("Frame", nil, b) -- above the ring
	top:SetAllPoints(b)
	b.dot = W.Texture(top, "OVERLAY", "Interface\\COMMON\\Indicator-Red", 18, -3, 18, 18)
	b.dot:Hide()
	b:SetShown(PREADB.minimap)
	local function Move(angle)
		PREADB.minimapAngle = angle
		local radius = Minimap:GetWidth() / 2 + 8
		b:ClearAllPoints()
		b:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
	end
	Move(PREADB.minimapAngle or 3.6)
	b:RegisterForDrag("LeftButton")
	b:SetScript("OnDragStart", function(self)
		self:SetScript("OnUpdate", function()
			local x, y = GetCursorPosition()
			local scale = Minimap:GetEffectiveScale()
			local cx, cy = Minimap:GetCenter()
			Move(math.atan2(y / scale - cy, x / scale - cx))
		end)
	end)
	b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
	b:SetScript("OnClick", UI.Toggle)
	W.Tooltip(b, function(_, tip)
		tip:AddLine("PREA")
		if #ns.news > 0 then
			tip:AddLine("New in the queue:", 1, 0.3, 0.3)
			for i = 1, math.min(5, #ns.news) do tip:AddLine(ns.news[i], 1, 1, 1) end
			if #ns.news > 5 then tip:AddLine(("and %d more"):format(#ns.news - 5), 1, 1, 1) end
		end
		tip:AddLine(ns.active and "In queue. Click to open." or "Click to find a premade battleground group.", 1, 1, 1)
	end)
end

-- Alliance or Horde banner, in the window and on the minimap button
function UI.UpdateFaction()
	local icon = "Interface\\Icons\\" .. (UnitFactionGroup("player") == "Alliance" and "INV_BannerPVP_02" or "INV_BannerPVP_01")
	UI.frame.portrait:SetTexture(icon)
	UI.minimap.icon:SetTexture(icon)
end

function UI.UpdateDot()
	if UI.minimap then UI.minimap.dot:SetShown(#ns.news > 0) end
end

function UI.Init()
	form = PREACharDB
	form.solo = form.solo or { bgs = {}, comment = "" }
	form.group = form.group or { bg = ns.weekly, size = ns.BG[ns.weekly].max, want = {}, voice = false, voiceText = "", comment = "" }
	local group = form.group
	group.need = group.need or { T = 0, H = 0, D = 0 }
	if group.blizzard == nil then group.blizzard = true end
	CreateWindow()
	CreateHome()
	CreateSoloForm()
	CreateGroupForm()
	CreateList()
	CreateSettings()
	UI.ApplyScale()
	for _, edit in ipairs({ pages.soloForm.comment, pages.groupForm.comment, pages.groupForm.voiceText }) do
		W.Tooltip(edit, function(_, tip)
			tip:AddLine("Visible to other players")
			tip:AddLine("Every PREA user of your faction can read this. Never write a password or personal information.", 1, 1, 1, true)
		end)
	end
	pages.soloForm.comment:SetText(form.solo.comment)
	pages.groupForm.comment:SetText(form.group.comment)
	pages.groupForm.voiceText:SetText(form.group.voiceText)
	CreateMinimapButton()
	UI.UpdateFaction()
end
