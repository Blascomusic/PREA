-- SPDX-License-Identifier: GPL-3.0-only
-- Copyright (C) 2026 Blasco
-- The window: choice, two forms, and the lists.
local _, ns = ...
local L = ns.L
local W, Comm = ns.W, ns.Comm
local UI = {}
ns.UI = UI

local WIDTH, HEIGHT = 600, 512
local ROWS, ROW_HEIGHT = 5, 58
local ROW_WIDTH, SCROLL_WIDTH = 528, 16
local ToggleSide
local pages, form, detected = {}, nil, nil
local listTab = "solo" -- which list is open
local offset = 0

local function BGLabel(bg)
	return bg.name .. (ns.weekly == bg.key and "  " .. W.STAR .. " |cffffd100" .. L["Battleground of the week"] .. "|r" or "")
end

-- Battlegrounds above the player's level are greyed out.
local function UpdateBGCheck(check, bg, checked)
	local open = ns.CanPlay(bg)
	check:SetLocked(not open)
	check.label:SetText(open and BGLabel(bg) or L["%s (level %d)"]:format(bg.name, bg.minLevel))
	check:SetChecked(open and checked)
end

-- Adds battleground names to a line, with a star after the one of the week.
local function AddBGs(items, keys, full, r, g, b)
	local first = true
	for _, bg in ipairs(ns.BGS) do
		if keys:find(bg.key, 1, true) then
			if not first then items[#items].gap = 6 end
			first = false
			items[#items + 1] = { full and bg.name or bg.short, r, g, b }
			if ns.weekly == bg.key then items[#items + 1] = { icon = "star", size = 11 } end
		end
	end
	return items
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
	f.weekly = W.Strip(f, "GameFontHighlight", 80, 46, WIDTH - 170, "CENTER")
	f.bracket = W.Text(f, "GameFontNormalSmall", 80, 57, WIDTH - 170, "CENTER")
	W.IconButton(f, "Interface\\Buttons\\UI-OptionsButton", WIDTH - 72, 39, L["About and settings"], function()
		UI.ShowPage(UI.page == "settings" and UI.lastPage or "settings")
	end)

	f.recent = W.IconButton(f, "Interface\\FriendsFrame\\UI-Toast-ChatInviteIcon", WIDTH - 102, 39, L["Recent players"], function() ToggleSide(UI.recent) end)
	f.recent.icon:ClearAllPoints() -- this image has wide margins
	f.recent.icon:SetPoint("TOPLEFT", 3, -3)
	f.recent.icon:SetSize(22, 22)

	W.CloseButton(f, 32, function() f:Hide() end):SetPoint("TOPRIGHT", -30, -8)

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
	if name ~= "list" then UI.filters:Hide() end
	offset = 0
	pages.list.scroll:SetValue(0)
	UI.Update()
end

-- "mode" is what the player came for: "solo" or "group".
local function Mode()
	return ns.active and ns.active.kind or form.mode
end

-- A solo player invited someone: the next step is to list the new group.
function UI.StartGroup(bgs)
	form.mode, form.group.bgs = "group", {}
	for key in bgs:gmatch(".") do form.group.bgs[key] = true end
	form.group.size = ns.MaxSize(bgs)
	if ns.IsShown() and UI.page == "list" then UI.ShowPage("groupForm") end
end

local function Submit(queue, data)
	local ok, reason = queue(data)
	if not ok then
		UI.frame.error:SetText(reason)
		return
	end
	listTab = ns.active.kind == "solo" and "group" or "solo"
	ns.RefreshQueue()
	UI.ShowPage("list")
end

----------------------------------------------------------------------
-- Page 1: alone or with a group?
----------------------------------------------------------------------
local function CreateHome()
	local p = Page("home")
	W.Texture(p, "ARTWORK", "Interface\\AddOns\\PREA\\Logo", (WIDTH - 24 - 144) / 2, 82, 144, 144):SetAlpha(0.9)
	local function Choice(y, title, mode, page)
		p[mode] = W.Button(p, title, (WIDTH - 24 - 200) / 2, y, 200, 28, function()
			form.mode = mode
			Comm.SearchBlizzard(20) -- ready by the time the list opens
			UI.ShowPage(page)
		end)
	end
	Choice(240, L["Queue solo"], "solo", "soloForm")
	Choice(276, L["Create a group"], "group", "groupForm")
	W.Button(p, L["Settings"], (WIDTH - 24 - 200) / 2, 312, 200, 28, function() UI.ShowPage("settings") end)
	W.Text(p, "GameFontNormalLarge", 40, 358, WIDTH - 24 - 80, "CENTER"):SetText(L["Your all-in-one PvP companion!"])
end

-- The languages of this region, English and the others, each once
local function Languages()
	local out, seen = { "en" }, { en = true }
	local locales = C_LFGList and C_LFGList.GetAvailableLanguageSearchFilter and C_LFGList.GetAvailableLanguageSearchFilter() or {}
	for _, locale in ipairs(#locales > 0 and locales or { GetLocale() }) do
		local lang = ns.Lang(locale)
		if ns.LANGUAGES[lang] and not seen[lang] then
			seen[lang] = true
			out[#out + 1] = lang
		end
	end
	return out
end

-- Ticks or unticks one of the languages you speak. None left: English.
local function FlipSpoken(key)
	local out = {}
	for _, lang in ipairs(Languages()) do
		if (form.lang:find(lang, 1, true) ~= nil) ~= (lang == key) then out[#out + 1] = lang end
	end
	form.lang = out[1] and table.concat(out) or "en"
end

-- The game's own words, in its language: Learning, Relaxed, Competitive, Carry Offered
local function Playstyle(value)
	return value and GetGeneralPlaystyleString and GetGeneralPlaystyleString(value) or ""
end

local function LanguageDropdown(p, x, y, w)
	return W.Dropdown(p, x, y, w, function()
		local items = {}
		for _, lang in ipairs(Languages()) do items[#items + 1] = { value = lang, text = ns.LANGUAGES[lang] } end
		return items
	end, function(lang) return form.lang:find(lang, 1, true) ~= nil end, FlipSpoken, function() return ns.LanguageText(form.lang, true) end, true)
end

----------------------------------------------------------------------
-- Page 2a: solo form
----------------------------------------------------------------------
-- form.roles holds one to three role keys, oldest first.
function UI.ToggleRole(key)
	local roles = form.roles
	if not ns.GetPlayerSpec().roles:find(key, 1, true) then return end
	if not roles:find(key, 1, true) then
		form.roles = roles .. key
	elseif #roles > 1 then
		form.roles = roles:gsub(key, "")
	end
end

local function CreateSoloForm()
	local p = Page("soloForm")
	W.Text(p, "GameFontNormalLarge", 40, 89, 290):SetText(L["Your character"])
	p.classIcon = W.Texture(p, "ARTWORK", W.CLASS_SHEET, 40, 112, 36, 36)
	p.class = W.Text(p, "GameFontNormalLarge", 86, 112, 240)
	p.detected = W.Text(p, "GameFontDisableSmall", 86, 134, 230)

	W.Text(p, "GameFontNormalLarge", 340, 89, 206):SetText(L["Your roles"])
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

	W.Text(p, "GameFontNormalLarge", 40, 179, 350):SetText(L["Battlegrounds you want to play"])
	p.bgs = {}
	for i, bg in ipairs(ns.BGS) do
		p.bgs[bg.key] = W.Check(p, "", 40, 198 + (i - 1) * 24, 320, function(on) form.solo.bgs[bg.key] = on or nil end)
	end

	W.Text(p, "GameFontNormalLarge", 400, 179, 146):SetText(L["Languages"])
	p.lang = LanguageDropdown(p, 400, 198, 146)

	W.Text(p, "GameFontNormalLarge", 40, 302):SetText(L["Comment"])
	p.comment = W.Edit(p, L["Rank, gear, availability..."], 38, 323, WIDTH - 92, 120, function(text) form.solo.comment = text end)

	W.Button(p, L["Back"], 30, 400, 100, 24, function() UI.ShowPage("home") end)
	W.Button(p, L["Find a group"], WIDTH - 54 - 160, 400, 160, 24, function()
		Submit(ns.QueueSolo, { bgs = form.solo.bgs, roles = form.roles, comment = form.solo.comment })
	end)
end

----------------------------------------------------------------------
-- Page 2b: group form
----------------------------------------------------------------------
local function MaxGroupSize()
	local size = ns.BG.W.max
	for _, bg in ipairs(ns.BGS) do
		if ns.CanPlay(bg) then size = math.max(size, bg.max) end
	end
	return size
end

local function CreateGroupForm()
	local p = Page("groupForm")
	W.Text(p, "GameFontNormalLarge", 40, 89):SetText(L["Battlegrounds"])
	p.bgs = {}
	for i, bg in ipairs(ns.BGS) do
		p.bgs[bg.key] = W.Check(p, "", 40, 106 + (i - 1) * 21, 320, function(on)
			form.group.bgs[bg.key] = on or nil
			Comm.SearchBlizzard(20)
			UI.Update()
		end)
	end

	W.Text(p, "GameFontNormalLarge", 400, 89, 146):SetText(L["Group size"])
	p.size = W.Dropdown(p, 400, 108, 146, function()
		local items = {}
		for n = 2, MaxGroupSize() do items[#items + 1] = { value = n, text = L["%d players"]:format(n) } end
		return items
	end, function(n) return form.group.size == n end, function(n)
		form.group.size = n
		-- Too many players for a small battleground: it is unticked.
		for _, bg in ipairs(ns.BGS) do
			if n > bg.max then form.group.bgs[bg.key] = nil end
		end
		if not next(form.group.bgs) then form.group.bgs[n <= ns.BG.W.max and "W" or "A"] = true end
		UI.Update()
	end,
	function() return L["%d players"]:format(form.group.size) end)
	p.members = W.Text(p, "GameFontHighlightSmall", 404, 146, 142)

	W.Text(p, "GameFontNormalLarge", 40, 193, 126):SetText(L["I'm looking for"])
	W.Text(p, "GameFontDisableSmall", 172, 198, 374):SetText(L["(optional - roles count the whole group, you included)"])
	local function ToggleWant(key)
		form.group.want[key] = not form.group.want[key] or nil
		Comm.SearchBlizzard(20)
		UI.Update()
	end
	p.want = {}
	p.need = {}
	local roles = W.Box(p, L["Roles"], 38, 212, 198, 80)
	for i, role in ipairs(ns.ROLES) do
		p.need[role.key] = W.RoleCounter(roles, role, 10 + (i - 1) * 61, 24, function(delta)
			local need = form.group.need
			local room = form.group.size - (need.T + need.H + need.D)
			need[role.key] = math.max(0, need[role.key] + math.min(delta, room))
			Comm.SearchBlizzard(20)
			UI.Update()
		end)
	end
	local classes = W.Box(p, L["Classes"], 242, 212, 304, 80)
	for i, class in ipairs(ns.CLASSES) do
		p.want[class.code] = W.ClassToggle(classes, class, 9 + (i - 1) * 32, 32, 28, function() ToggleWant(class.code) end)
	end

	p.voice = W.Check(p, L["Voice chat"], 38, 299, 90, function(on)
		form.group.voice = on
		UI.Update()
	end)
	p.voiceText = W.Edit(p, L["Discord, in-game voice..."], 160, 298, 200, 40, function(text) form.group.voiceText = text end)
	W.Text(p, "GameFontNormal", 370, 304, 72):SetText(L["Languages"])
	p.lang = LanguageDropdown(p, 444, 295, 102)
	W.Text(p, "GameFontNormalMed3", 64, 334, 92):SetText(L["Comment"])
	p.comment = W.Edit(p, L["Start time, strategy, requirements..."], 160, 329, WIDTH - 214, 120, function(text) form.group.comment = text end)
	p.blizzard = W.Check(p, L["Also list my group in the Group Finder"], 38, 362, 268, function(on) form.group.blizzard = on end)
	W.Text(p, "GameFontNormal", 336, 366, 60):SetText(L["Playstyle"])
	p.playstyle = W.Dropdown(p, 400, 357, 146, function()
		local items = {}
		for value = 1, 4 do items[value] = { value = value, text = Playstyle(value) } end
		return items
	end, function(value) return form.group.playstyle == value end, function(value) form.group.playstyle = value end, function() return Playstyle(form.group.playstyle) end)
	W.Tooltip(p.blizzard, function(_, tip)
		tip:AddLine(L["Group Finder"])
		tip:AddLine(L["Players without PREA can find you too. Your comment and the roles you want are only visible in PREA."], 1, 1, 1, true)
	end)

	W.Button(p, L["Back"], 30, 400, 100, 24, function() UI.ShowPage("home") end)
	W.Button(p, L["Find Players"], WIDTH - 54 - 160, 400, 160, 24, function() Submit(ns.QueueGroup, form.group) end)
end

----------------------------------------------------------------------
-- Page 3: the lists
----------------------------------------------------------------------
local function RowTooltip(row, tip)
	local l = row.listing
	if not l then return false end
	tip:AddLine(l.name, W.ClassColor(l.class))
	if l.own then tip:AddLine(L["Your Listing"], 0.25, 0.75, 0.25) end
	local class = ns.CLASS[l.class]
	local spec = l.specText or ns.SpecName(class, l.spec)
	tip:AddLine((l.level > 0 and L["Level %d"]:format(l.level) .. " " or "") .. (spec and spec .. " " or "") .. class.name, 1, 1, 1)
	for _, bg in ipairs(ns.BGS) do
		if l.bgs:find(bg.key, 1, true) then tip:AddLine(BGLabel(bg), 1, 1, 1) end
	end
	if l.other then tip:AddLine(l.other, 1, 1, 1) end
	if l.kind == "group" then
		tip:AddLine(l.size and L["Players: %d of %d"]:format(l.count, l.size) or L["Players: %d"]:format(l.count), 1, 1, 1)
		for _, role in ipairs(ns.ROLES) do
			if l.need and l.need[role.key] > 0 then
				tip:AddLine(("%s %s: %d of %d"):format(W.RoleMarkup(role.key, 18), role.name, l.have[role.key], l.need[role.key]), 1, 1, 1)
			end
		end
		if l.classes and l.classes ~= "" then
			tip:AddLine(L["Classes wanted:"])
			for key in l.classes:gmatch(".") do tip:AddLine(W.ClassMarkup(key, 14) .. " " .. W.Colored(key, ns.CLASS[key].name), 1, 1, 1) end
		end
		if l.voice then tip:AddLine(L["Voice chat"] .. ": " .. (l.voiceText ~= "" and l.voiceText or L["yes"]), 0.5, 0.8, 1, true) end
	end
	if l.lang then tip:AddLine((#l.lang > 2 and L["Languages"] or L["Language"]) .. ": " .. ns.LanguageText(l.lang), 1, 1, 1, true) end
	if l.own and l.kind == "group" and l.count < 2 then
		tip:AddLine(L["Other players see your group once a second player has joined it."], 1, 0.5, 0.13, true)
	end
	-- The comment from Blizzard's finder is protected text, so it is shown without being read.
	if l.blizzard then
		tip:AddLine(l.comment, 0.8, 0.8, 0.8, true)
		tip:AddLine(L["Listed in group finder"], 0.5, 0.5, 0.5)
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

local function LeaveQueue()
	local mode = Mode()
	ns.Unqueue()
	UI.ShowPage(mode == "solo" and "soloForm" or "groupForm")
end

-- Right click on a row: the same kind of menu as in the game's own lists.
local function OpenMenu(row, l)
	if not l then return end
	GameTooltip:Hide()
	local mode = Mode()
	MenuUtil.CreateContextMenu(row, function(_, root)
		root:CreateTitle(l.name)
		if l.own then
			root:CreateButton(L["Leave queue"], LeaveQueue)
			root:CreateButton(L["Cancel"], function() end)
			return
		end
		root:CreateButton(L["Send message"], function() ns.SendMessage(l.name) end)
		if l.kind == "solo" then
			root:CreateButton(L["Invite"], function() ns.Invite(l.name) end)
		elseif mode == "solo" then
			root:CreateButton(L["Ask for invitation"], function() Ask(l) end):SetEnabled(CanAsk(l))
		end
		root:CreateButton(L["Ignore"], function() C_FriendList.AddIgnore(l.name) end)
		root:CreateButton(L["Cancel"], function() end)
	end)
end

local function CreateRow(p, i)
	local row = CreateFrame("Button", nil, p, "BackdropTemplate")
	row:SetPoint("TOPLEFT", 24, -(101 + (i - 1) * ROW_HEIGHT))
	row:SetSize(ROW_WIDTH, ROW_HEIGHT - 2)
	-- Neutral card, which turns to the brown of the game's own group finder under the mouse
	row:SetBackdrop(W.BOX)
	row:SetBackdropColor(0, 0, 0, 0.3)
	row:SetBackdropBorderColor(0.6, 0.6, 0.6, 0.45)
	row.hover = row:CreateTexture(nil, "BORDER")
	row.hover:SetPoint("TOPLEFT", 3, -3)
	row.hover:SetPoint("BOTTOMRIGHT", -3, 3)
	row.hover:SetColorTexture(0.33, 0.23, 0.14, 0.4)
	row.hover:Hide()
	row.name = {
		solo = W.Strip(row, "GameFontNormal", 10, 15, 222),
		group = W.Strip(row, "GameFontNormal", 10, 15, 136),
	}
	row.bgs = W.Strip(row, "GameFontHighlightSmall", 10, 30, 222)
	row.comment = W.Text(row, "GameFontDisableSmall", 10, 39, ROW_WIDTH - 20)
	row.roles = {
		solo = W.Strip(row, "GameFontHighlightSmall", 240, 15, 110),
		group = W.Strip(row, "GameFontHighlightSmall", 150, 15, 158),
	}
	row.classes = W.Strip(row, "GameFontHighlightSmall", 150, 32, 158)
	row.message = W.Button(row, L["Send message"], 0, 0, 90, 20, function() ns.SendMessage(row.listing.name) end)
	row.invite = W.Button(row, L["Invite"], 0, 0, 66, 20, function(self)
		ns.Invite(row.listing.name)
		self:Disable()
		C_Timer.After(5, function() self:Enable() end)
	end)
	row.ask = W.Button(row, L["Ask for invitation"], 0, 0, 108, 20, function() Ask(row.listing) end)
	row.delist = W.CloseButton(row, 28, LeaveQueue)
	row:RegisterForClicks("RightButtonUp")
	row:SetScript("OnClick", function(self) OpenMenu(self, self.listing) end)
	W.Tooltip(row, function(self, tip)
		self.hover:Show()
		return RowTooltip(self, tip)
	end)
	row:SetScript("OnLeave", function(self)
		self.hover:Hide()
		GameTooltip:Hide()
	end)
	for _, button in ipairs({ row.message, row.invite, row.ask }) do -- the buttons are part of the card
		button:SetScript("OnEnter", function() row.hover:Show() end)
		button:SetScript("OnLeave", function() row.hover:Hide() end)
	end
	W.Tooltip(row.delist, function(_, tip) tip:AddLine(L["Leave queue"]) end)
	row:EnableMouseWheel(true)
	row:SetScript("OnMouseWheel", function(_, delta) p.scroll:SetValue(p.scroll:GetValue() - delta) end)
	return row
end

local function Place(button, right)
	button:ClearAllPoints()
	button:SetPoint("TOPLEFT", right - button:GetWidth(), -(ROW_HEIGHT - 2 - button:GetHeight()) / 2)
	button:Show()
	return right - button:GetWidth() - 2
end

-- Roles a group chose to look for: icon, then players it has / wants.
local function AddProgress(items, l, r, g, b)
	for _, role in ipairs(ns.ROLES) do
		local need, have = l.need[role.key], l.have[role.key]
		if need > 0 then
			local text = have .. "/" .. need
			items[#items + 1] = { icon = role.key }
			items[#items + 1] = have >= need and { text, 0.13, 1, 0.13, gap = 6 } or { text, r, g, b, gap = 6 }
		end
	end
	return items
end

local function FillRow(row, l, mode)
	row.listing = l
	row:Show()
	local group = l.kind == "group"
	local r, g, b = W.ClassColor(l.class)
	row.name.solo:Set({}) row.name.group:Set({}) row.roles.solo:Set({}) row.roles.group:Set({})
	if group then
		row.name.group:Set({ { icon = "leader" }, { l.name, r, g, b } }, 12)
	else
		local items = { { l.name, r, g, b, gap = 5, keep = 60 } }
		if l.level > 0 then items[2] = { L["Lvl %d"]:format(l.level), 0.5, 0.5, 0.5, gap = 4 } end
		items[#items + 1] = { icon = l.class }
		row.name.solo:Set(items, 14)
	end
	-- Full names while there is room, then short ones
	local bgs = l.own and { { L["Your Listing"], 0.25, 0.75, 0.25, gap = 7 } } or {}
	local room = (group and 1 or 2) - #bgs
	row.bgs:Set(l.other and { { l.other, 0.4, 0.73, 1 } } or AddBGs(bgs, l.bgs, #l.bgs <= room, 0.4, 0.73, 1))
	local style = Playstyle(l.playstyle)
	if style ~= "" and not l.blizzard then -- the comment from Blizzard's finder is protected text
		row.comment:SetText("|cff19ff19" .. style .. "|r  " .. l.comment)
		row.comment:SetTextColor(0.5, 0.5, 0.5)
	elseif style ~= "" then
		row.comment:SetText(style)
		row.comment:SetTextColor(0.1, 1, 0.1)
	else
		row.comment:SetText(l.comment)
		row.comment:SetTextColor(0.5, 0.5, 0.5)
	end

	local classes = {}
	if not group then
		local items = { { L["Roles:"], gap = 4 } }
		for _, role in ipairs(ns.ROLES) do
			if l.roles:find(role.key, 1, true) then items[#items + 1] = { icon = role.key } end
		end
		row.roles.solo:Set(items, 20)
	elseif l.need then
		local items = AddProgress({}, l)
		local long = 0
		for _, item in ipairs(items) do long = long + (item[1] and #item[1] or 0) end
		if long > 12 then -- two-digit numbers need room
			for _, item in ipairs(items) do item.gap = item.icon and 2 or 4 end
		end
		row.roles.group:Set(#items > 0 and items or { { L["Any role"] } }, long > 12 and 15 or 18)
		if #l.classes == #ns.CLASSES then
			classes = { { L["Wanted: any class"] } }
		elseif l.classes ~= "" then
			classes = { { L["Wanted:"], 1, 0.82, 0, gap = 4 } }
			for key in l.classes:gmatch(".") do classes[#classes + 1] = { icon = key, gap = 1 } end
		end
	else -- the game's finder doesn't tell which roles are missing
		row.roles.group:Set({ { L["Members: %d"]:format(l.count) } })
	end
	row.classes:Set(classes, 12)

	row.invite:Hide() row.ask:Hide() row.message:Hide() row.delist:Hide()
	local right = row:GetWidth() - 6
	if l.own then
		Place(row.delist, right)
		return
	end
	if not group then
		right = Place(row.invite, right)
	elseif mode == "solo" then
		row.ask:SetEnabled(CanAsk(l))
		right = Place(row.ask, right)
	end
	Place(row.message, right)
end

local function CreateList()
	local p = Page("list")
	p.title = W.Text(p, "GameFontNormal", 28, 81, 240)
	p.filters = W.Button(p, L["Filters"], 430, 76, 92, 22, function() ToggleSide(UI.filters) end)
	p.all = W.Check(p, L["All battlegrounds"], 296, 76, 104, function(on)
		form.showAll = on
		wipe(form.filters.bgs)
		Comm.SearchBlizzard(20)
		UI.Update()
	end)
	p.all.label:SetFontObject("GameFontHighlightSmall")
	p.rows = {}
	p.scroll = W.ScrollBar(p, 24 + ROW_WIDTH - SCROLL_WIDTH, 100, ROWS * ROW_HEIGHT, function(value)
		if value ~= offset then
			offset = value
			UI.Update()
		end
	end)
	for i = 1, ROWS do p.rows[i] = CreateRow(p, i) end
	p.empty = W.Text(p, "GameFontDisable", 40, 220, WIDTH - 110, "CENTER")

	p.edit = W.Button(p, L["Back"], 24, 402, 90, 24, function()
		UI.ShowPage(Mode() == "solo" and "soloForm" or "groupForm")
	end)
	p.leave = W.Button(p, L["Leave queue"], 116, 402, 110, 24, LeaveQueue)
	p.status = W.Strip(p, "GameFontHighlightSmall", 232, 414, 320, "RIGHT")
	p.refresh = W.IconButton(p, "Interface\\Buttons\\UI-RefreshButton", 526, 73, L["Refresh the queue"], function(self)
		ns.RefreshQueue()
		self:Disable()
		C_Timer.After(5, function() self:Enable() end)
	end)

	p.tabSolo = W.Tab(p, 24, 433, 140, function() listTab = "solo" Comm.SearchBlizzard(20) UI.ShowPage("list") end)
	p.tabGroup = W.Tab(p, 160, 433, 140, function() listTab = "group" Comm.SearchBlizzard(20) UI.ShowPage("list") end)
end

local function UpdateList(p)
	local mode = Mode()
	local kind = listTab
	local bgs, want
	if mode == "group" then
		bgs = ns.active and ns.active.bgs or ns.BGKeys(form.group.bgs, form.group.size)
		if ns.active then want = ns.active.want end
	else
		bgs = ns.active and ns.active.bgs or ""
		for _, bg in ipairs(ns.BGS) do
			if not ns.active and form.solo.bgs[bg.key] then bgs = bgs .. bg.key end
		end
	end
	if form.showAll or bgs == "" then bgs = nil end
	local filters = form.filters
	if next(filters.bgs) then
		bgs = ""
		for key in pairs(filters.bgs) do bgs = bgs .. key end
	end
	local filtered = 0
	for _, part in pairs(filters) do if next(part) then filtered = filtered + 1 end end
	p.filters:SetText(filtered > 0 and L["Filters (%d)"]:format(filtered) or L["Filters"])

	p.title:SetText(kind == "solo" and L["Players looking for a group"] or L["Groups looking for players"])
	p.all:SetChecked(form.showAll)

	local list = ns.GetListings(kind, bgs, kind == "solo" and want or nil, filters)
	local others = #list
	local own = ns.OwnListing() -- always first
	if own then table.insert(list, 1, own) end
	p.scroll:SetRange(math.max(0, #list - ROWS))
	offset = math.min(offset, math.max(0, #list - ROWS))
	for i, row in ipairs(p.rows) do
		local listing = list[i + offset]
		row:SetWidth(#list > ROWS and ROW_WIDTH - SCROLL_WIDTH or ROW_WIDTH)
		if listing then
			FillRow(row, listing, mode)
		else
			row.listing = nil
			row:Hide()
		end
	end
	p.empty:SetShown(others == 0)
	p.empty:SetText(filtered > 0 and L["Nobody matches your filters right now."] or kind == "solo" and L["No solo player in the queue right now."] or L["No group in the queue right now."])

	p.leave:SetEnabled(ns.active ~= nil)
	local status = { { L["Not in queue"] } }
	if ns.active and Comm.ChannelID() then
		status = AddBGs({ { L["In queue:"], 0.13, 1, 0.13 } }, ns.active.bgs)
		if ns.active.kind == "group" then
			status[#status].gap = 7
			status[#status + 1] = { ns.active.count .. "/" .. ns.active.size, gap = 7 }
			AddProgress(status, ns.active, 1, 0.38, 0.38)
		end
	elseif ns.active then
		status = { { "Connecting...", 1, 0.5, 0.13 } }
	end
	p.status:Set(status, 16)

	p.tabSolo.text:SetText(L["Solo players"])
	p.tabGroup.text:SetText(L["Groups in queue"])
	p.tabSolo:SetActive(listTab == "solo")
	p.tabGroup:SetActive(listTab == "group")
end

----------------------------------------------------------------------
-- Filters: a second window, next to the lists
----------------------------------------------------------------------
local SIDE_HEIGHT = 427 -- ends at the bottom edge of the main window

-- A smaller window attached to the right side of the main one
local function SideWindow(title, width)
	local f = CreateFrame("Frame", nil, UI.frame, "BackdropTemplate")
	f:SetPoint("TOPLEFT", UI.frame, "TOPRIGHT", -36, -12)
	f:SetSize(width, SIDE_HEIGHT)
	f:SetBackdrop({
		bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
		tile = true, tileSize = 32, edgeSize = 24, insets = { left = 6, right = 6, top = 6, bottom = 6 },
	})
	f:SetClampedToScreen(true)
	f:EnableMouse(true)
	f:Hide()
	W.Text(f, "GameFontNormalLarge", 18, 17, width - 54):SetText(title)
	W.CloseButton(f, 32, function() f:Hide() end):SetPoint("TOPRIGHT", -6, -6)
	return f
end

-- Both side windows use the same place, so only one is open at a time.
function ToggleSide(window)
	local show = not window:IsShown()
	UI.filters:Hide()
	UI.recent:Hide()
	window:SetShown(show)
	UI.Update()
end

-- Every language is ticked at first. That is saved as an empty list, so a new language stays visible.
local function FlipLanguage(ticked, key)
	local all = Languages()
	if not next(ticked) then
		for _, lang in ipairs(all) do ticked[lang] = true end
	end
	ticked[key] = not ticked[key] or nil
	if not next(ticked) then ticked.en = true end -- none left: English
	for _, lang in ipairs(all) do if not ticked[lang] then return end end
	wipe(ticked)
end

local function CreateFilters()
	local f = SideWindow(L["Filters"], 234)
	UI.filters = f
	local function Flip(part, key)
		local ticked = form.filters[part]
		if part == "langs" then
			FlipLanguage(ticked, key)
		else
			ticked[key] = not ticked[key] or nil
		end
		offset = 0
		pages.list.scroll:SetValue(0)
		if part == "bgs" then form.showAll = false end
		Comm.SearchBlizzard(part == "langs" and 0 or 20)
		UI.Update()
	end
	f.parts = { roles = {}, classes = {}, bgs = {}, langs = {} }
	W.Text(f, "GameFontNormal", 18, 46):SetText(L["Roles"])
	for i, role in ipairs(ns.ROLES) do
		f.parts.roles[role.key] = W.RoleToggle(f, role, 18 + (i - 1) * 44, 61, 32, function() Flip("roles", role.key) end)
	end
	W.Text(f, "GameFontNormal", 18, 99):SetText(L["Classes"])
	for i, class in ipairs(ns.CLASSES) do
		local column, line = (i - 1) % 5, math.floor((i - 1) / 5)
		f.parts.classes[class.code] = W.ClassToggle(f, class, 18 + column * 39, 114 + line * 33, 29, function() Flip("classes", class.code) end)
	end
	W.Text(f, "GameFontNormal", 18, 184):SetText(L["Battlegrounds"])
	for i, bg in ipairs(ns.BGS) do
		f.parts.bgs[bg.key] = W.Check(f, bg.name, 16, 196 + (i - 1) * 20, 170, function() Flip("bgs", bg.key) end)
	end
	W.Text(f, "GameFontNormal", 18, 281):SetText(L["Language"])
	local languages = Languages()
	for i, lang in ipairs(languages) do
		local column, line = (i - 1) % 2, math.floor((i - 1) / 2)
		f.parts.langs[lang] = W.Check(f, ns.LANGUAGES[lang], 16 + column * 102, 293 + line * 20, 74, function() Flip("langs", lang) end)
	end
	f.reset = W.Button(f, L["Reset filters"], 52, SIDE_HEIGHT - 40, 130, 22, function()
		for _, ticked in pairs(form.filters) do wipe(ticked) end
		Comm.SearchBlizzard(0)
		UI.Update()
	end)
end

function UI.UpdateFilters()
	for part, toggles in pairs(UI.filters.parts) do
		for key, toggle in pairs(toggles) do
			local set = toggle.SetOn or toggle.SetChecked
			set(toggle, form.filters[part][key] or part == "langs" and not next(form.filters.langs) or false)
		end
	end
end

----------------------------------------------------------------------
-- Recent players: the last ones we grouped with
----------------------------------------------------------------------
local RECENT_ROWS, RECENT_HEIGHT = 20, 18

local function RecentMenu(row)
	local player = row.player
	GameTooltip:Hide()
	MenuUtil.CreateContextMenu(row, function(_, root)
		root:CreateTitle(player.name)
		root:CreateButton(L["Send message"], function() ns.SendMessage(player.name) end)
		root:CreateButton(L["Invite"], function() ns.Invite(player.name) end)
		root:CreateButton(L["Add friend"], function() ns.AddFriend(player.name) end):SetEnabled(not ns.IsFriend(player))
		root:CreateButton(L["Ignore"], function() C_FriendList.AddIgnore(player.name) end)
		root:CreateButton(L["Remove from this list"], function() ns.ForgetRecent(player.name) end)
		root:CreateButton(L["Cancel"], function() end)
	end)
end

local function CreateRecent()
	local f = SideWindow(L["Recent players"], 300)
	UI.recent = f
	f.rows = {}
	for i = 1, RECENT_ROWS do
		local row = CreateFrame("Button", nil, f)
		f.rows[i] = row
		row:SetPoint("TOPLEFT", 12, -(46 + (i - 1) * RECENT_HEIGHT))
		row:SetSize(276, RECENT_HEIGHT)
		row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
		row:GetHighlightTexture():SetBlendMode("ADD")
		row.name = W.Strip(row, "GameFontHighlightSmall", 6, RECENT_HEIGHT / 2, 188)
		row.friend = W.Text(row, "GameFontDisableSmall", 196, 4, 74, "CENTER")
		row.friend:SetText(L["Friend"])
		row.add = W.Button(row, L["Add friend"], 196, 1, 74, 16, function() ns.AddFriend(row.player.name) end)
		row:RegisterForClicks("RightButtonUp")
		row:SetScript("OnClick", RecentMenu)
		W.Tooltip(row, function(self, tip)
			local player = self.player
			tip:AddLine(player.name, W.ClassColor(player.class))
			tip:AddLine((player.level and L["Level %d"]:format(player.level) .. " " or "") .. ns.CLASS[player.class].name, 1, 1, 1)
			tip:AddLine(L["Last grouped:"] .. " " .. date("%Y-%m-%d %H:%M", player.time), 1, 1, 1)
			tip:AddLine(L["Right click to send a message or invite"], 0.5, 0.5, 0.5)
		end)
	end
	f.empty = W.Text(f, "GameFontDisable", 30, 170, 240, "CENTER")
	f.empty:SetWordWrap(true)
	f.empty:SetText(L["Nobody yet. The last 20 players you group with will appear here."])
end

-- /preafriends
function UI.ToggleRecent()
	if ns.IsShown() and UI.recent:IsShown() then
		UI.frame:Hide()
		return
	end
	UI.recent:Hide()
	UI.frame:Show()
	ToggleSide(UI.recent)
end

function UI.UpdateRecent()
	local f = UI.recent
	if not f or not f:IsShown() or not ns.IsShown() then return end
	local players = ns.RecentPlayers()
	for i, row in ipairs(f.rows) do
		local player = players[i]
		row.player = player
		row:SetShown(player ~= nil)
		if player then
			local r, g, b = W.ClassColor(player.class)
			local items = { { icon = player.class, gap = 5 }, { player.name, r, g, b, gap = 5, keep = 40 } }
			if player.level then items[3] = { L["Lvl %d"]:format(player.level), 0.5, 0.5, 0.5 } end
			row.name:Set(items, 14)
			local friend = ns.IsFriend(player)
			row.friend:SetShown(friend)
			row.add:SetShown(not friend)
		end
	end
	f.empty:SetShown(#players == 0)
end

----------------------------------------------------------------------
-- Settings
----------------------------------------------------------------------
local SCALES = { { "small", L["Small"], 0.8 }, { "medium", L["Medium"], 1 }, { "big", L["Big"], 1.25 } }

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
	{ "GameFontNormalLarge", L["Welcome to PREA, your PvP Premade companion."] },
	{ "GameFontHighlight", L["Because Forever is all about the community, PREA has been created to connect PvP players and create groups to queue battlegrounds together."] },
	{ "GameFontHighlight", L["PREA is open source and all your feedback to make it better is appreciated!"] },
	{ "GameFontHighlight", L["The addon will be in constant improvement, bringing significant features to make community PvP a thing again."] },
	{ "GameFontNormalLarge", L["Commands"], 9 },
	{ "GameFontHighlight", "|cffffd100/prea|r - " .. L["Open or close the addon."] },
	{ "GameFontHighlight", "|cffffd100/preafriends|r - " .. L["Open your recent players."], 1 },
	{ "GameFontHighlight", "|cffffd100/preaen|r - " .. L["Show or hide the enemy health bars in a battleground."], 1 },
	{ "GameFontHighlight", "|cffffd100/preatimer|r - " .. L["Show or hide the battleground timers."], 1 },
	{ "GameFontHighlight", "|cffffd100/preabuff|r - " .. L["Show or hide the buffs you miss before a battleground."], 1 },
	{ "GameFontHighlight", "|cffffd100/preacalls|r - " .. L["Show or hide the battleground calls."], 1 },
	{ "GameFontHighlight", "|cffffd100/prea status|r - " .. L["Show how many PREA users you can reach."], 1 },
	{ "GameFontDisableSmall", L["Free and open source (GPL v3). Not affiliated with or endorsed by Blizzard Entertainment."], 5 },
}

local settingsTab = "settings"

local function CreateSettings()
	local p = Page("settings")
	p.about = CreateFrame("Frame", nil, p)
	p.about:SetAllPoints(p)
	local above, lines = nil, {}
	for _, line in ipairs(ABOUT) do
		local text = W.Text(p.about, line[1], 44, 86, WIDTH - 118)
		text:SetWordWrap(true)
		text:SetSpacing(3)
		text:SetText(line[2])
		if above then
			text:ClearAllPoints()
			text:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -(line[3] or 5))
		end
		above = text
		lines[#lines + 1] = text
	end
	-- A long translation gets smaller until the page fits above the link.
	p.about:SetScript("OnShow", function()
		for step = 20, 14, -1 do
			local height = 0
			for i, text in ipairs(lines) do
				text:SetTextScale(step / 20)
				height = height + text:GetStringHeight() + (i > 1 and (ABOUT[i][3] or 5) or 0)
			end
			if height <= 258 then break end
		end
	end)

	p.options = CreateFrame("Frame", nil, p)
	p.options:SetAllPoints(p)
	W.Text(p.options, "GameFontNormalLarge", 44, 88, 480):SetText(L["Window size"])
	p.scales = {}
	for i, scale in ipairs(SCALES) do
		p.scales[scale[1]] = W.Check(p.options, scale[2], 44 + (i - 1) * 110, 107, 80, function()
			PREADB.scale = scale[1]
			UI.ApplyScale()
			UI.Update()
		end, true)
	end

	W.Text(p.options, "GameFontNormalLarge", 44, 137, 350):SetText(L["Alerts and sounds"])
	p.toggles = {}
	for i, option in ipairs({
		{ "alertSound", L["Sound when a matching player or group joins"] },
		{ "chatAlerts", L["Chat line when a matching player or group joins"] },
		{ "uiSounds", L["Window sounds: clicks, tabs, opening and closing"] },
		{ "minimap", L["Show the minimap button (the red dot for alerts is on it)"] },
	}) do
		p.toggles[option[1]] = W.Check(p.options, option[2], 44, 156 + (i - 1) * 23, i == 1 and 322 or 470, function(on)
			PREADB[option[1]] = on
			UI.minimap:SetShown(PREADB.minimap)
		end)
	end

	p.tone = W.Dropdown(p.options, 400, 152, 146, function()
		local items = {}
		for _, tone in ipairs(ns.TONES) do
			if SOUNDKIT[tone[1]] then items[#items + 1] = { value = tone[1], text = tone[2] } end
		end
		return items
	end, function(key) return PREADB.alertTone == key end, function(key)
		PREADB.alertTone = key
		ns.PlayAlert()
	end, function()
		for _, tone in ipairs(ns.TONES) do if tone[1] == PREADB.alertTone then return tone[2] end end
		return ns.TONES[1][2]
	end, true)
	p.tone.silent = true -- only the chosen sound is heard

	W.Text(p.options, "GameFontHighlight", 70, 255, 162):SetText(L["Ask for invitation message"])
	p.ask = W.Edit(p.options, ns.ASK_TEXT, 236, 249, WIDTH - 54 - 236, 100, function(text)
		PREADB.askText = ns.KeepText(text, ns.ASK_TEXT)
	end)
	W.Tooltip(p.ask, function(_, tip)
		tip:AddLine(L["Ask for invitation message"])
		tip:AddLine(L["Whispered to the group leader when you click Ask for invitation. {spec} becomes your specialization and class, {bg} the battleground."], 1, 1, 1, true)
	end)

	W.Text(p.options, "GameFontHighlight", 70, 285, 162):SetText(L["Language of sent messages"])
	p.language = W.Dropdown(p.options, 236, 276, 170, function()
		return { { value = "en", text = L["English"] }, { value = "game", text = L["Game language"] } }
	end, function(value) return PREADB.sendLanguage == value end, function(value)
		PREADB.sendLanguage = value
		p.ask:SetText(ns.SentText("askText", ns.ASK_TEXT))
		p.priority:SetText(ns.SentText("priorityText", ns.PRIORITY_TEXT))
		ns.Enemies.Apply()
		ns.Calls.Resize()
	end, function() return PREADB.sendLanguage == "game" and L["Game language"] or L["English"] end)
	W.Tooltip(p.language, function(_, tip)
		tip:AddLine(L["Language of sent messages"])
		tip:AddLine(L["Used for invitation requests, target priority and calls. English is understood by most players. In a text you wrote yourself, only {spec} and {bg} change."], 1, 1, 1, true)
	end)

	p.tools = CreateFrame("Frame", nil, p)
	p.tools:SetAllPoints(p)
	UI.sliders = {}
	local function Option(key, label, x, y, width, tool)
		p.toggles[key] = W.Check(p.tools, label, x, y, width, function(on)
			PREADB[key] = on
			tool.OnSetting()
			UI.Update()
		end)
	end
	local function Sliders(key, y, tool)
		W.Text(p.tools, "GameFontHighlight", 48, y + 2, 34):SetText(L["Size"])
		UI.sliders[key .. "Size"] = W.Slider(p.tools, 84, y, 150, 1, function(value)
			PREADB[key .. "Size"] = value
			tool.Resize()
		end)
		W.Text(p.tools, "GameFontHighlight", 290, y + 2, 56):SetText(L["Opacity"])
		UI.sliders[key .. "Opacity"] = W.Slider(p.tools, 350, y, 150, 0, function(value)
			PREADB[key .. "Opacity"] = value
			tool.frame:Fade()
		end)
	end
	-- One part for each tool: its name, its box and its preview on a line, then its sliders
	local function Tool(title, y, option, label, tool, help)
		W.Text(p.tools, "GameFontNormalLarge", 44, y, 158):SetText(title)
		Option(option, label, 206, y - 4, 220, tool)
		W.Button(p.tools, L["Preview"], 456, y - 2, 90, 20, tool.Toggle)
		W.Tooltip(p.toggles[option], function(_, tip)
			tip:AddLine(title)
			tip:AddLine(help, 1, 1, 1, true)
		end)
	end
	Tool(L["Enemy health bars"], 88, "enemyList", L["Show in Battleground"], ns.Enemies,
		L["The enemy team, with the health of the players your team sees. Click a player to target them, right click for more."])
	Option("enemy10", L["10 players"], 44, 108, 90, ns.Enemies)
	Option("enemy15", L["15 players"], 170, 108, 90, ns.Enemies)
	Option("enemyPercent", L["Health percentage"], 296, 108, 150, ns.Enemies)
	Sliders("enemy", 134, ns.Enemies)
	W.Text(p.tools, "GameFontHighlight", 48, 163, 184):SetText(L["Target priority message"])
	p.priority = W.Edit(p.tools, ns.PRIORITY_TEXT, 236, 157, WIDTH - 54 - 236, 60, function(text)
		PREADB.priorityText = ns.KeepText(text, ns.PRIORITY_TEXT)
		ns.Enemies.Apply()
	end)
	W.Tooltip(p.priority, function(_, tip)
		tip:AddLine(L["Target priority message"])
		tip:AddLine(L["Sent to the battleground chat from the right-click menu of an enemy. {name} becomes the enemy's name. Only for the raid leader and assistants."], 1, 1, 1, true)
	end)
	Tool(L["Timers"], 200, "timers", L["Show in Battleground"], ns.Timers,
		L["Arathi Basin and Darkspear Islands: who holds each base, captures in progress, the flag, and who wins when. Alterac Valley: graveyards and towers under attack, and the health of the generals and captains while your team is next to them."])
	Sliders("timer", 224, ns.Timers)
	Tool(L["Missing buffs"], 262, "buffs", L["Show in the battleground lobby"], ns.Buffs,
		L["The buffs you don't have yet, among those the classes of your team can give. The window closes when the battleground starts."])
	Sliders("buff", 286, ns.Buffs)
	Tool(L["Calls"], 324, "calls", L["Show in Battleground"], ns.Calls,
		L["One click tells the battleground chat that enemies are coming or that all is safe, for each base and for your flag carrier. Not in Alterac Valley."])
	Sliders("call", 348, ns.Calls)
	W.Text(p.options, "GameFontDisableSmall", 48, 318, WIDTH - 120):SetText(L["Players on your ignore list (/ignore) never show up in PREA."])

	if ns.GITHUB ~= "" then -- a link the player can select and copy
		W.Text(p.about, "GameFontNormalLarge", 44, 352, 480):SetText(L["Source code and feedback"])
		local link
		link = W.Edit(p.about, "", 42, 370, WIDTH - 100, 200, function(text)
			if text ~= ns.GITHUB then link:SetText(ns.GITHUB) end
		end)
		link:SetText(ns.GITHUB)
		link:SetCursorPosition(0)
		link:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
	end

	W.Text(p, "GameFontDisableSmall", 240, 408, 306, "RIGHT"):SetText(L["Version"] .. " " .. ns.VERSION)
	W.Button(p, L["Back"], 30, 400, 100, 24, function() UI.ShowPage(UI.lastPage or "home") end)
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
	p.tabAbout, p.tabOptions, p.tabTools = Tab(24, "about", L["About"]), Tab(130, "settings", L["Settings"]), Tab(236, "tools", L["Battleground"])
end

----------------------------------------------------------------------
-- Refresh what is on screen
----------------------------------------------------------------------
function UI.Update()
	local f = UI.frame
	if not f or not f:IsShown() or not form then return end
	local weekly = ns.BG[ns.weekly]
	f.weekly:Set(weekly and { { icon = "star" }, { L["Battleground of the week:"] }, { weekly.name, 1, 0.82, 0 }, { icon = "star", gap = 0 } } or {}, 13)
	local open = ns.Level() >= ns.MIN_LEVEL
	f.bracket:SetText(open and L["Level %d - your bracket: %s"]:format(ns.Level(), ns.BracketText(ns.Level())) or L["Battlegrounds open at level 10"])

	local page = pages[UI.page]
	if UI.page == "home" then
		page.solo:SetEnabled(open)
		page.group:SetEnabled(open)
	elseif UI.page == "settings" then
		page.about:SetShown(settingsTab == "about")
		page.options:SetShown(settingsTab == "settings")
		page.tools:SetShown(settingsTab == "tools")
		page.switch:SetText(settingsTab == "about" and L["Settings"] or L["About"])
		page.tabAbout:SetActive(settingsTab == "about")
		page.tabOptions:SetActive(settingsTab == "settings")
		page.tabTools:SetActive(settingsTab == "tools")
		for key, check in pairs(page.toggles) do check:SetChecked(PREADB[key]) end
		page.toggles.enemy10:SetLocked(not PREADB.enemyList)
		page.toggles.enemy15:SetLocked(not PREADB.enemyList)
		for key, check in pairs(page.scales) do check:SetChecked(PREADB.scale == key) end
	elseif UI.page == "soloForm" then
		local class, spec, role = ns.GetPlayerSpec()
		if detected ~= spec then -- first display, or talents changed: use the role of the spec
			detected, form.roles = spec, role
		end
		form.roles = form.roles:gsub(".", function(key) return class.roles:find(key, 1, true) and key or "" end)
		if form.roles == "" then form.roles = role end
		local c = class.icon
		page.classIcon:SetTexCoord(c[1] / 256, c[2] / 256, c[3] / 256, c[4] / 256)
		page.class:SetText(ns.SpecClassText(class, spec))
		page.class:SetTextColor(W.ClassColor(class.code))
		page.lang:Update()
		page.detected:SetText(spec > 0 and L["Detected from your talents"] or L["No talent points spent yet"])
		for key, b in pairs(page.roles) do
			local on = form.roles:find(key, 1, true) ~= nil
			b:SetOn(on)
			b:SetLocked(not class.roles:find(key, 1, true))
			b.label:SetTextColor(unpack(on and W.WHITE or W.GREY))
		end
		for key, check in pairs(page.bgs) do
			UpdateBGCheck(check, ns.BG[key], form.solo.bgs[key])
		end
	elseif UI.page == "groupForm" then
		form.group.size = math.min(form.group.size, MaxGroupSize())
		if next(form.group.bgs) and ns.BGKeys(form.group.bgs) == "" then -- the first one to open
			form.group.bgs, form.group.size = { W = true }, math.min(form.group.size, ns.BG.W.max)
		end
		for key, check in pairs(page.bgs) do
			local bg = ns.BG[key]
			UpdateBGCheck(check, bg, form.group.bgs[key])
			if ns.CanPlay(bg) and form.group.size > bg.max then
				check:SetLocked(true)
				check:SetChecked(false)
				check.label:SetText(L["%s (up to %d players)"]:format(bg.name, bg.max))
			end
		end
		page.size:Update()
		page.playstyle:Update()
		page.lang:Update()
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
		page.members:SetText(L["In your group now: %d"]:format(ns.GroupCount()))
	elseif UI.page == "list" then
		UpdateList(page)
		UI.UpdateFilters()
	end
	UI.UpdateRecent()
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
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	local function ShowSettings(tab)
		settingsTab = tab
		UI.frame:Show()
		UI.ShowPage("settings")
	end
	b:SetScript("OnClick", function(self, button)
		if button ~= "RightButton" then return UI.Toggle() end
		GameTooltip:Hide()
		MenuUtil.CreateContextMenu(self, function(_, root)
			root:CreateTitle("PREA")
			root:CreateButton(UI.frame:IsShown() and L["Close PREA"] or L["Open PREA"], UI.Toggle)
			root:CreateButton(ns.Enemies.frame:IsShown() and L["Hide enemies"] or L["Show enemies"], ns.Enemies.Toggle)
			root:CreateButton(ns.Timers.frame:IsShown() and L["Hide timers"] or L["Show timers"], ns.Timers.Toggle)
			root:CreateButton(ns.Buffs.frame:IsShown() and L["Hide missing buffs"] or L["Show missing buffs"], ns.Buffs.Toggle)
			root:CreateButton(ns.Calls.frame:IsShown() and L["Hide calls"] or L["Show calls"], ns.Calls.Toggle)
			root:CreateButton(L["Settings"], function() ShowSettings("settings") end)
			root:CreateButton(L["About"], function() ShowSettings("about") end)
		end)
	end)
	W.Tooltip(b, function(_, tip)
		tip:AddLine("PREA")
		if #ns.news > 0 then
			tip:AddLine(L["New in the queue:"], 1, 0.3, 0.3)
			for i = 1, math.min(5, #ns.news) do tip:AddLine(ns.news[i], 1, 1, 1) end
			if #ns.news > 5 then tip:AddLine(L["and %d more"]:format(#ns.news - 5), 1, 1, 1) end
		end
		tip:AddLine(ns.active and L["In queue. Click to open."] or L["Click to find a premade battleground group."], 1, 1, 1)
		tip:AddLine(L["Right-click for the menu."], 0.5, 0.5, 0.5)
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
	form.group = form.group or { bgs = { [ns.weekly] = true }, size = ns.BG[ns.weekly].max, want = {}, voice = false, voiceText = "", comment = "" }
	form.group.playstyle = form.group.playstyle or 3 -- Competitive
	form.filters = form.filters or { roles = {}, classes = {}, bgs = {}, langs = {} }
	form.lang = ns.Languages(form.lang or "") or "en"
	local group = form.group
	if not group.bgs then group.bgs, group.bg = { [group.bg or ns.weekly] = true }, nil end -- saved before 0.4
	group.need = group.need or { T = 0, H = 0, D = 0 }
	if group.blizzard == nil then group.blizzard = true end
	CreateWindow()
	CreateHome()
	CreateSoloForm()
	CreateGroupForm()
	CreateList()
	CreateFilters()
	CreateRecent()
	CreateSettings()
	UI.ApplyScale()
	for _, edit in ipairs({ pages.soloForm.comment, pages.groupForm.comment, pages.groupForm.voiceText }) do
		W.Tooltip(edit, function(_, tip)
			tip:AddLine(L["Visible to other players"])
			tip:AddLine(L["Every PREA user of your faction can read this. Never write a password or personal information."], 1, 1, 1, true)
		end)
	end
	pages.soloForm.comment:SetText(form.solo.comment)
	pages.groupForm.comment:SetText(form.group.comment)
	pages.settings.priority:SetText(ns.SentText("priorityText", ns.PRIORITY_TEXT))
	pages.settings.tone:Update()
	pages.settings.ask:SetText(ns.SentText("askText", ns.ASK_TEXT))
	pages.settings.language:Update()
	for key, slider in pairs(UI.sliders) do slider:SetValue(PREADB[key]) end
	pages.groupForm.voiceText:SetText(form.group.voiceText)
	CreateMinimapButton()
	UI.UpdateFaction()
end
