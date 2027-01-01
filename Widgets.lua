-- SPDX-License-Identifier: GPL-3.0-only
-- Copyright (C) 2026 Blasco
-- Small widgets drawn with the original 2005-2007 textures.
local _, ns = ...
local L = ns.L
local W = {}
ns.W = W

local GOLD, WHITE, GREY = { 1, 0.82, 0 }, { 1, 1, 1 }, { 0.5, 0.5, 0.5 }
local ROLE_SHEET = "Interface\\LFGFrame\\UI-LFG-ICON-ROLES"
local CLASS_SHEET = "Interface\\TargetingFrame\\UI-Classes-Circles"
W.STAR = "|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_1:12:12|t"

function W.Sound(id)
	if PREADB.uiSounds then PlaySound(id) end
end

function W.RoleMarkup(key, size)
	local c = ns.ROLE[key].coords
	return ("|T%s:%d:%d:0:0:256:256:%d:%d:%d:%d|t"):format(ROLE_SHEET, size, size, c[1], c[2], c[3], c[4])
end

function W.ClassMarkup(code, size)
	local c = ns.CLASS[code].icon
	return ("|T%s:%d:%d:0:0:256:256:%d:%d:%d:%d|t"):format(CLASS_SHEET, size, size, c[1], c[2], c[3], c[4])
end

local STAR = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1"
local LEADER = "Interface\\GroupFrame\\UI-Group-LeaderIcon"

-- One line of icons and texts, all centred on the same height.
-- Real textures stay sharper than icons written inside a text.
-- Items: { icon = role key, class code, "star" or "leader" }, { file = texture }, or { text, r, g, b }. "gap" is the space after it.
function W.Strip(parent, font, x, y, width, justify)
	local strip = { icons = {}, texts = {} }
	local function Icon(i)
		local tex = strip.icons[i] or parent:CreateTexture(nil, "ARTWORK")
		if not strip.icons[i] and tex.SetRoundLayoutToNearestPixel then tex:SetRoundLayoutToNearestPixel(true) end
		strip.icons[i] = tex
		return tex
	end
	local function Label(i)
		local fs = strip.texts[i] or parent:CreateFontString(nil, "OVERLAY", font)
		strip.texts[i] = fs
		fs:SetWordWrap(false)
		return fs
	end
	function strip:Set(items, size)
		for _, tex in ipairs(self.icons) do tex:Hide() end
		for _, fs in ipairs(self.texts) do fs:Hide() end
		local icons, texts, used, parts = 0, 0, 0, {}
		for _, item in ipairs(items) do
			local part, w
			if item.icon or item.file then
				icons = icons + 1
				part, w = Icon(icons), item.size or size
				local data = ns.ROLE[item.icon] or ns.CLASS[item.icon]
				local c = data and (data.coords or data.icon) or { 0, 256, 0, 256 }
				part:SetTexture(item.file or ns.ROLE[item.icon] and ROLE_SHEET or data and CLASS_SHEET or item.icon == "star" and STAR or LEADER)
				part:SetTexCoord(c[1] / 256, c[2] / 256, c[3] / 256, c[4] / 256)
				part:SetSize(w, w)
			else
				texts = texts + 1
				part = Label(texts)
				part:SetWidth(0)
				if ns.translated then part:SetTextScale(1) end
				part:SetText(item[1])
				part:SetTextColor(item[2] or 1, item[3] or 1, item[4] or 1)
				w = part:GetStringWidth()
				local room = width - used - (item.keep or 0)
				if w > room and ns.translated and room > 0 then
					part:SetTextScale(math.max(0.7, room / w * 0.99))
					w = part:GetStringWidth()
				end
				if w > room then
					w = math.max(1, room)
					part:SetWidth(w)
				end
			end
			parts[#parts + 1] = { part, used }
			used = used + w + (item.gap or 3)
		end
		local start = justify == "RIGHT" and width - used or justify == "CENTER" and (width - used) / 2 or 0
		for _, part in ipairs(parts) do
			part[1]:ClearAllPoints()
			part[1]:SetPoint("LEFT", parent, "TOPLEFT", x + start + part[2], -y)
			part[1]:Show()
		end
	end
	return strip
end

function W.ClassColor(code)
	local color = RAID_CLASS_COLORS[ns.CLASS[code].file]
	return color.r, color.g, color.b
end

function W.Colored(code, text)
	local r, g, b = W.ClassColor(code)
	return ("|cff%02x%02x%02x%s|r"):format(r * 255 + 0.5, g * 255 + 0.5, b * 255 + 0.5, text)
end

function W.Texture(parent, layer, file, x, y, w, h, l, r, t, b)
	local tex = parent:CreateTexture(nil, layer)
	tex:SetTexture(file)
	tex:SetPoint("TOPLEFT", x, -y)
	tex:SetSize(w, h)
	if l then tex:SetTexCoord(l, r, t, b) end
	return tex
end

-- Translations can be longer than the English texts: a text too long for its place gets smaller,
-- down to 70%. Texts on several lines are left alone.
function W.Shrink(fs, width)
	if not ns.translated then return end
	local SetText = fs.SetText
	function fs:SetText(text)
		SetText(self, text)
		if self:CanWordWrap() or issecretvalue(text) then return end
		self:SetTextScale(1)
		local w = self:GetUnboundedStringWidth()
		if w > width then self:SetTextScale(math.max(0.7, width / w * 0.99)) end
	end
end

function W.Text(parent, font, x, y, w, justify)
	local fs = parent:CreateFontString(nil, "OVERLAY", font)
	fs:SetPoint("TOPLEFT", x, -y)
	if w then
		fs:SetWidth(w)
		fs:SetWordWrap(false)
		W.Shrink(fs, w)
	end
	fs:SetJustifyH(justify or "LEFT")
	return fs
end

function W.Tooltip(owner, fill)
	owner:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		if fill(self, GameTooltip) ~= false then GameTooltip:Show() else GameTooltip:Hide() end
	end)
	owner:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- Red vanilla button
function W.Button(parent, text, x, y, w, h, onClick, template)
	local b = CreateFrame("Button", nil, parent, template)
	b:SetPoint("TOPLEFT", x, -y)
	b:SetSize(w, h)
	local function State(set, get, file)
		set(b, "Interface\\Buttons\\UI-Panel-Button-" .. file)
		get(b):SetTexCoord(0, 0.625, 0, 0.6875)
	end
	State(b.SetNormalTexture, b.GetNormalTexture, "Up")
	State(b.SetPushedTexture, b.GetPushedTexture, "Down")
	State(b.SetDisabledTexture, b.GetDisabledTexture, "Disabled")
	State(b.SetHighlightTexture, b.GetHighlightTexture, "Highlight")
	b:GetHighlightTexture():SetBlendMode("ADD")
	local small = h < 21
	b:SetNormalFontObject(small and "GameFontNormalSmall" or "GameFontNormal")
	b:SetHighlightFontObject(small and "GameFontHighlightSmall" or "GameFontHighlight")
	b:SetDisabledFontObject(small and "GameFontDisableSmall" or "GameFontDisable")
	b:SetText(text)
	if ns.translated then
		local label = b:GetFontString()
		label:SetWordWrap(false)
		W.Shrink(label, w - 10)
		function b:SetText(new) label:SetText(new) end
		b:SetText(text)
	end
	-- A secure button keeps its own click, ours comes after.
	b[template and "HookScript" or "SetScript"](b, "OnClick", function(self)
		W.Sound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		onClick(self)
	end)
	return b
end

-- Red cross
function W.CloseButton(parent, size, onClick)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(size, size)
	b:SetNormalTexture("Interface\\Buttons\\UI-Panel-MinimizeButton-Up")
	b:SetPushedTexture("Interface\\Buttons\\UI-Panel-MinimizeButton-Down")
	b:SetHighlightTexture("Interface\\Buttons\\UI-Panel-MinimizeButton-Highlight")
	b:GetHighlightTexture():SetBlendMode("ADD")
	b:SetScript("OnClick", function() onClick() end)
	return b
end

-- Small square button with a golden icon
function W.IconButton(parent, icon, x, y, tooltip, onClick)
	local b = CreateFrame("Button", nil, parent)
	b:SetPoint("TOPLEFT", x, -y)
	b:SetSize(28, 28)
	b:SetNormalTexture("Interface\\Buttons\\UI-SquareButton-Up")
	b:SetPushedTexture("Interface\\Buttons\\UI-SquareButton-Down")
	b:SetDisabledTexture("Interface\\Buttons\\UI-SquareButton-Disabled")
	b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight")
	b:GetHighlightTexture():SetBlendMode("ADD")
	b.icon = W.Texture(b, "OVERLAY", icon, 7, 7, 14, 14)
	b:SetScript("OnClick", function(self)
		W.Sound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		onClick(self)
	end)
	W.Tooltip(b, function(_, tip) tip:AddLine(tooltip) end)
	return b
end

-- Icon that lights up when selected
function W.Toggle(parent, x, y, size, file, l, r, t, b, name, onClick)
	local o = CreateFrame("Button", nil, parent)
	o:SetPoint("TOPLEFT", x, -y)
	o:SetSize(size, size)
	o.icon = W.Texture(o, "ARTWORK", file, 0, 0, size, size, l, r, t, b)
	o.check = W.Texture(o, "OVERLAY", "Interface\\Buttons\\UI-CheckBox-Check", size - 15, size - 15, 20, 20)
	function o:SetOn(on)
		self.icon:SetAlpha(on and 1 or 0.4)
		self.check:SetShown(on)
	end
	function o:SetLocked(locked)
		self:SetEnabled(not locked)
		self.icon:SetDesaturated(locked)
		if locked then self.icon:SetAlpha(0.2) end
	end
	o:SetScript("OnClick", function()
		W.Sound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		onClick()
	end)
	W.Tooltip(o, function(_, tip) tip:AddLine(name) end)
	return o
end

-- Role icon with a number under it, and - / + buttons
function W.RoleCounter(parent, role, x, y, onChange)
	local o = CreateFrame("Frame", nil, parent)
	o:SetPoint("TOPLEFT", x, -y)
	o:SetSize(58, 50)
	local c = role.coords
	o.icon = W.Texture(o, "ARTWORK", ROLE_SHEET, 16, 0, 26, 26, c[1] / 256, c[2] / 256, c[3] / 256, c[4] / 256)
	o.value = W.Text(o, "GameFontHighlight", 18, 32, 22, "CENTER")
	local function Step(kind, left, delta)
		local b = CreateFrame("Button", nil, o)
		b:SetPoint("TOPLEFT", left, -30)
		b:SetSize(16, 16)
		b:SetNormalTexture("Interface\\Buttons\\UI-" .. kind .. "Button-Up")
		b:SetPushedTexture("Interface\\Buttons\\UI-" .. kind .. "Button-Down")
		b:SetDisabledTexture("Interface\\Buttons\\UI-" .. kind .. "Button-Disabled")
		b:SetScript("OnClick", function()
			W.Sound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
			onChange(IsShiftKeyDown() and delta * 5 or delta)
		end)
		return b
	end
	o.minus, o.plus = Step("Minus", 2, -1), Step("Plus", 40, 1)
	function o:SetValue(n, canAdd)
		self.value:SetText(n)
		self.icon:SetAlpha(n > 0 and 1 or 0.4)
		self.minus:SetEnabled(n > 0)
		self.plus:SetEnabled(canAdd)
	end
	o:EnableMouse(true)
	W.Tooltip(o, function(_, tip)
		tip:AddLine(role.name)
		tip:AddLine(L["Hold Shift and click: 5 at a time"], 1, 1, 1)
	end)
	return o
end

function W.RoleToggle(parent, role, x, y, size, onClick)
	local c = role.coords
	return W.Toggle(parent, x, y, size, ROLE_SHEET, c[1] / 256, c[2] / 256, c[3] / 256, c[4] / 256, role.name, onClick)
end

function W.ClassToggle(parent, class, x, y, size, onClick)
	local c = class.icon
	return W.Toggle(parent, x, y, size, CLASS_SHEET, c[1] / 256, c[2] / 256, c[3] / 256, c[4] / 256, class.name, onClick)
end

-- Square check box, or round radio button. The label is clickable too.
function W.Check(parent, label, x, y, labelWidth, onClick, radio)
	local b = CreateFrame("Button", nil, parent)
	b:SetPoint("TOPLEFT", x, -y)
	b:SetSize(26 + labelWidth, 24)
	if radio then
		b.box = W.Texture(b, "ARTWORK", "Interface\\Buttons\\UI-RadioButton", 4, 4, 16, 16, 0, 0.25, 0, 1)
		b.mark = W.Texture(b, "OVERLAY", "Interface\\Buttons\\UI-RadioButton", 4, 4, 16, 16, 0.25, 0.5, 0, 1)
	else
		b.box = W.Texture(b, "ARTWORK", "Interface\\Buttons\\UI-CheckBox-Up", 0, 0, 24, 24)
		b.mark = W.Texture(b, "OVERLAY", "Interface\\Buttons\\UI-CheckBox-Check", 0, 0, 24, 24)
	end
	b.label = W.Text(b, "GameFontHighlight", 26, 6, labelWidth)
	b.label:SetText(label)
	function b:SetLocked(locked)
		self:SetEnabled(not locked)
		self.box:SetDesaturated(locked)
		self.label:SetTextColor(unpack(locked and GREY or WHITE))
	end
	function b:SetChecked(on)
		self.checked = on and true or false
		self.mark:SetShown(self.checked)
	end
	b:SetChecked(false)
	b:SetScript("OnClick", function(self)
		W.Sound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		if radio then self:SetChecked(true) else self:SetChecked(not self.checked) end
		onClick(self.checked)
	end)
	return b
end

W.BOX = {
	bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
	tile = true, tileSize = 16, edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 },
}

function W.Edit(parent, hint, x, y, w, maxLetters, onChange)
	local e = CreateFrame("EditBox", nil, parent, "BackdropTemplate")
	e:SetPoint("TOPLEFT", x, -y)
	e:SetSize(w, 26)
	e:SetBackdrop(W.BOX)
	e:SetBackdropColor(0, 0, 0, 0.8)
	e:SetBackdropBorderColor(0.6, 0.6, 0.6)
	e:SetFontObject("ChatFontNormal")
	e:SetTextInsets(8, 8, 0, 0)
	e:SetAutoFocus(false)
	e:SetMaxLetters(maxLetters)
	e.hint = W.Text(e, "GameFontDisable", 9, 7, w - 18)
	e.hint:SetText(hint)
	e:SetScript("OnEscapePressed", e.ClearFocus)
	e:SetScript("OnEnterPressed", e.ClearFocus)
	e:SetScript("OnTextChanged", function(self)
		self.hint:SetShown(self:GetText() == "")
		onChange(self:GetText())
	end)
	return e
end

-- Framed area with a title
function W.Box(parent, title, x, y, w, h)
	local box = CreateFrame("Frame", nil, parent, "BackdropTemplate")
	box:SetPoint("TOPLEFT", x, -y)
	box:SetSize(w, h)
	box:SetBackdrop(W.BOX)
	box:SetBackdropColor(0, 0, 0, 0.5)
	box:SetBackdropBorderColor(0.6, 0.6, 0.6)
	W.Text(box, "GameFontNormalSmall", 10, 8, w - 20):SetText(title)
	return box
end

-- Drop-down. items: { {value=, text=}, ... }. With "multi", the menu stays open after a choice.
function W.Dropdown(parent, x, y, w, getItems, isSelected, onSelect, getText, multi)
	local d = CreateFrame("Button", nil, parent)
	d:SetPoint("TOPLEFT", x, -y)
	d:SetSize(w, 32)
	local file = "Interface\\Glues\\CharacterCreate\\CharacterCreate-LabelFrame"
	W.Texture(d, "ARTWORK", file, -16, -16, 25, 64, 0, 0.1953125, 0, 1)
	W.Texture(d, "ARTWORK", file, 9, -16, w - 18, 64, 0.1953125, 0.8046875, 0, 1)
	W.Texture(d, "ARTWORK", file, w - 9, -16, 25, 64, 0.8046875, 1, 0, 1)
	W.Texture(d, "OVERLAY", "Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up", w - 25, 3, 24, 24)
	d.text = W.Text(d, "GameFontHighlightSmall", 10, 10, w - 38)

	local catcher = CreateFrame("Button", nil, UIParent) -- closes the menu on a click elsewhere
	catcher:SetAllPoints(UIParent)
	catcher:SetFrameStrata("FULLSCREEN_DIALOG")
	catcher:Hide()
	local menu = CreateFrame("Frame", nil, catcher, "BackdropTemplate")
	menu:SetPoint("TOPLEFT", d, "BOTTOMLEFT", 0, 4)
	menu:SetBackdrop({
		bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
		tile = true, tileSize = 32, edgeSize = 24, insets = { left = 6, right = 6, top = 6, bottom = 6 },
	})
	local solid = menu:CreateTexture(nil, "BORDER") -- the vanilla background lets the window show through
	solid:SetPoint("TOPLEFT", 6, -6)
	solid:SetPoint("BOTTOMRIGHT", -6, 6)
	solid:SetColorTexture(0.03, 0.03, 0.03, 1)
	menu:EnableMouse(true)
	d.menu, d.catcher, d.rows = menu, catcher, {}
	catcher:SetScript("OnClick", function(self) self:Hide() end)
	d:SetScript("OnHide", function() catcher:Hide() end)

	function d:Update()
		self.text:SetText(getText())
		for _, row in ipairs(self.rows) do
			row.mark:SetShown(row:IsShown() and isSelected(row.item.value))
		end
	end

	local function Row(i)
		local row = d.rows[i]
		if row then return row end
		row = CreateFrame("Button", nil, menu)
		row:SetPoint("TOPLEFT", 12, -12 - (i - 1) * 17)
		row:SetSize(w - 24, 17)
		row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
		row:GetHighlightTexture():SetBlendMode("ADD")
		row.mark = W.Texture(row, "OVERLAY", "Interface\\Buttons\\UI-CheckBox-Check", 0, 0, 17, 17)
		row.text = W.Text(row, "GameFontHighlightSmall", 19, 3, w - 45)
		row:SetScript("OnClick", function(self)
			if not d.silent then W.Sound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON) end
			onSelect(self.item.value)
			if not multi then catcher:Hide() end
			d:Update()
		end)
		d.rows[i] = row
		return row
	end

	d:SetScript("OnClick", function(self)
		W.Sound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
		local items = getItems()
		for i, item in ipairs(items) do
			local row = Row(i)
			row.item = item
			row.text:SetText(item.text)
			row:Show()
		end
		for i = #items + 1, #self.rows do self.rows[i]:Hide() end
		menu:SetSize(w, #items * 17 + 24)
		menu:SetScale(self:GetEffectiveScale() / UIParent:GetEffectiveScale())
		catcher:Show()
		self:Update()
	end)
	return d
end

-- Vanilla bottom tab
function W.Tab(parent, x, y, w, onClick)
	local t = CreateFrame("Button", nil, parent)
	t:SetPoint("TOPLEFT", x, -y)
	t:SetSize(w, 32)
	local function Set(file, h, top)
		file = "Interface\\PaperDollInfoFrame\\" .. file
		return {
			W.Texture(t, "BACKGROUND", file, 0, top, 20, h, 0, 0.15625, 0, 1),
			W.Texture(t, "BACKGROUND", file, 20, top, w - 40, h, 0.15625, 0.84375, 0, 1),
			W.Texture(t, "BACKGROUND", file, w - 20, top, 20, h, 0.84375, 1, 0, 1),
		}
	end
	local off, on = Set("UI-Character-InActiveTab", 32, 0), Set("UI-Character-ActiveTab", 64, -3)
	t.text = W.Text(t, "GameFontNormalSmall", 10, 9, w - 20, "CENTER")
	function t:SetActive(active)
		for i = 1, 3 do
			off[i]:SetShown(not active)
			on[i]:SetShown(active)
		end
		self.text:SetTextColor(unpack(active and WHITE or GOLD))
	end
	t:SetScript("OnClick", function()
		W.Sound(SOUNDKIT.IG_CHARACTER_INFO_TAB)
		onClick()
	end)
	return t
end

-- Vanilla scroll bar moving by whole rows
function W.ScrollBar(parent, x, y, h, onChange)
	local s = CreateFrame("Slider", nil, parent)
	s:SetPoint("TOPLEFT", x, -y - 16)
	s:SetSize(16, h - 32)
	s:SetOrientation("VERTICAL")
	s:SetThumbTexture("Interface\\Buttons\\UI-ScrollBar-Knob")
	s:GetThumbTexture():SetSize(16, 24)
	s:GetThumbTexture():SetTexCoord(0.2, 0.8, 0.125, 0.875)
	s:SetMinMaxValues(0, 0)
	s:SetValueStep(1)
	s:SetObeyStepOnDrag(true)
	s:SetValue(0)
	local function Arrow(dir, offset, step)
		local a = CreateFrame("Button", nil, s)
		a:SetPoint("TOPLEFT", 0, offset)
		a:SetSize(16, 16)
		for _, state in ipairs({ "Normal", "Pushed", "Disabled" }) do
			local file = state == "Normal" and "Up" or state == "Pushed" and "Down" or "Disabled"
			a["Set" .. state .. "Texture"](a, "Interface\\Buttons\\UI-ScrollBar-Scroll" .. dir .. "Button-" .. file)
			a["Get" .. state .. "Texture"](a):SetTexCoord(0.25, 0.75, 0.25, 0.75)
		end
		a:SetScript("OnClick", function() s:SetValue(s:GetValue() + step) end)
		return a
	end
	s.up, s.down = Arrow("Up", 16, -1), Arrow("Down", -(h - 32), 1)
	s:SetScript("OnValueChanged", function(_, value) onChange(math.floor(value + 0.5)) end)
	function s:SetRange(max)
		if self:GetValue() > max then self:SetValue(max) end
		self:SetMinMaxValues(0, max)
		self:SetShown(max > 0)
	end
	return s
end

-- A small window of the battleground tools. The player can move it, and choose its size and its
-- opacity. "key" is the start of its settings: enemySize, enemyOpacity, enemyPlace.
function W.Floating(name, key, place, title, width, onClose)
	local f = CreateFrame("Frame", name, UIParent, "BackdropTemplate")
	f:SetFrameStrata("MEDIUM")
	f:SetClampedToScreen(true)
	f:SetMovable(true)
	f:EnableMouse(true)
	f:SetBackdrop(W.BOX)
	f:Hide()
	f.title = W.Text(f, "GameFontNormalSmall", 8, 7, width - 32)
	f.title:SetText(title)
	local close = W.CloseButton(f, 20, onClose)
	close:SetPoint("TOPRIGHT", -2, -2)

	-- Size 1 is the normal window (or the one "smallest" gives), 100 is twice as big. The top left corner stays where it is.
	function f:Resize()
		local low = self.smallest and self.smallest() or 1
		local scale = low + (2 - low) * (PREADB[key .. "Size"] - 1) / 99
		local at = PREADB[key .. "Place"] or place
		self:SetScale(scale)
		self:ClearAllPoints()
		self:SetPoint("TOPLEFT", UIParent, "TOPLEFT", at[1] / scale, at[2] / scale)
		self.size = PREADB[key .. "Size"]
	end
	-- At 0 there is no window any more, only what it shows. The close button comes back under the mouse.
	function f:Fade()
		local opacity = PREADB[key .. "Opacity"] / 100
		self.strength = math.min(1, opacity / 0.75)
		self:SetBackdropColor(0, 0, 0, opacity)
		self:SetBackdropBorderColor(0.6, 0.6, 0.6, self.strength)
		close:SetAlpha(self.strength)
		if self.OnFade then self:OnFade(self.strength) end
	end
	for _, part in ipairs({ f, close }) do
		part:SetScript("OnEnter", function() close:SetAlpha(1) end)
		part:SetScript("OnLeave", function() close:SetAlpha(f.strength) end)
	end
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", function(self)
		if not (self:IsProtected() and InCombatLockdown()) then self:StartMoving() end
	end)
	f:SetScript("OnDragStop", function(self)
		if self:IsProtected() and InCombatLockdown() then return end
		self:StopMovingOrSizing()
		local scale = self:GetScale()
		PREADB[key .. "Place"] = { self:GetLeft() * scale, self:GetTop() * scale - UIParent:GetHeight() }
	end)
	f:Resize()
	f:Fade()
	return f
end

-- Vanilla slider from "low" to 100%, with its value on the right
function W.Slider(parent, x, y, w, low, onChange)
	local s = CreateFrame("Slider", nil, parent, "BackdropTemplate")
	s:SetPoint("TOPLEFT", x, -y)
	s:SetSize(w, 17)
	s:SetOrientation("HORIZONTAL")
	s:SetBackdrop({
		bgFile = "Interface\\Buttons\\UI-SliderBar-Background", edgeFile = "Interface\\Buttons\\UI-SliderBar-Border",
		tile = true, tileSize = 8, edgeSize = 8, insets = { left = 3, right = 3, top = 6, bottom = 6 },
	})
	s:SetThumbTexture("Interface\\Buttons\\UI-SliderBar-Button-Horizontal")
	s:GetThumbTexture():SetSize(32, 32)
	s:SetMinMaxValues(low, 100)
	s:SetValueStep(1)
	s:SetObeyStepOnDrag(true)
	s.text = W.Text(s, "GameFontHighlightSmall", w + 6, 3)
	s:SetScript("OnValueChanged", function(self, value)
		value = math.floor(value + 0.5)
		self.text:SetText(value .. "%")
		onChange(value)
	end)
	return s
end

W.GOLD, W.WHITE, W.GREY = GOLD, WHITE, GREY
W.CLASS_SHEET = CLASS_SHEET
