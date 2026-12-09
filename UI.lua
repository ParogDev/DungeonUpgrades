-- UI.lua: the window. Title bar, the Open now / All filter, the progress bar, the column heads (click to sort), the
-- overview (one row per dungeon on a shared 10-60 level axis), the dungeon detail, and the empty, loading, missing
-- data and broken-link states. Verified in game, not under busted.
local _, ns = ...

local Logic, A = ns.Logic, ns.Adapter
local UI = {}
ns.UI = UI

local PAD, NAME_W, AXIS_W, SPEC_W, ITEMS_W, QUEST_W, DROPS_W, SCROLL_W = 12, 190, 230, 78, 56, 48, 150, 24
local HEIGHT, ROW_H, SECTION_H, GROUP_H, ITEM_H = 580, 26, 24, 24, 28
local DROP_W = 64 -- the detail's drop chance column

local C = {
	gold = { 1, 0.82, 0 },
	text = { 0.9, 0.87, 0.81 },
	dim = { 0.66, 0.64, 0.58 },
	faint = { 0.5, 0.48, 0.44 },
	boss = { 0.84, 0.78, 0.61 },
	open = { 0.5, 0.86, 0.44 },
	warn = { 1, 0.6, 0.2 },
	req = { 1, 0.54, 0.12 },
	up = { 0.12, 1, 0 },
	upDim = { 0.2, 0.55, 0.12 },
	red = { 1, 0.42, 0.37 },
	dimTitle = { 0.7, 0.6, 0.23 },
	teal = { 0.25, 0.8, 0.75 },
}

local function color(fs, c)
	fs:SetTextColor(c[1], c[2], c[3])
end

local function text(parent, font, c, justify)
	local fs = parent:CreateFontString(nil, "OVERLAY")
	fs:SetFontObject(font)
	color(fs, c or C.text)
	fs:SetJustifyH(justify or "LEFT")
	fs:SetWordWrap(false)
	return fs
end

local function fill(parent, r, g, b, a, layer)
	local t = parent:CreateTexture(nil, layer or "BACKGROUND")
	t:SetColorTexture(r, g, b, a)
	return t
end

local SPEC_ICON = {
	CAT = "Interface\\Icons\\Ability_Druid_CatForm",
	BEAR = "Interface\\Icons\\Ability_Racial_BearForm",
	BALANCE = "Interface\\Icons\\Spell_Nature_StarFall",
	RESTO = "Interface\\Icons\\Spell_Nature_HealingTouch",
	PROT = "Interface\\Icons\\Ability_Defend",
	HOLY = "Interface\\Icons\\Spell_Holy_HolyBolt",
	RET = "Interface\\Icons\\Spell_Holy_AuraOfLight",
	DISC = "Interface\\Icons\\Spell_Holy_WordFortitude",
	SHADOW = "Interface\\Icons\\Spell_Shadow_ShadowWordPain",
	ELE = "Interface\\Icons\\Spell_Nature_Lightning",
	ENH = "Interface\\Icons\\Spell_Nature_LightningShield",
	BM = "Interface\\Icons\\Ability_Hunter_BeastTaming",
	MM = "Interface\\Icons\\Ability_Marksmanship",
	SV = "Interface\\Icons\\Ability_Hunter_SwiftStrike",
	SVMELEE = "Interface\\Icons\\Ability_Hunter_SwiftStrike",
	ASSA = "Interface\\Icons\\Ability_Rogue_Eviscerate",
	COMBAT = "Interface\\Icons\\Ability_BackStab",
	SUB = "Interface\\Icons\\Ability_Stealth",
	ARMS = "Interface\\Icons\\Ability_Warrior_SavageBlow",
	FURY = "Interface\\Icons\\Ability_Warrior_InnerRage",
	ARCANE = "Interface\\Icons\\Spell_Holy_MagicalSentry",
	FIRE = "Interface\\Icons\\Spell_Fire_FireBolt02",
	FROST = "Interface\\Icons\\Spell_Frost_FrostBolt02",
	AFFLI = "Interface\\Icons\\Spell_Shadow_DeathCoil",
	DEMO = "Interface\\Icons\\Spell_Shadow_Metamorphosis",
	DESTRO = "Interface\\Icons\\Spell_Shadow_RainOfFire",
}
local FALLBACK_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

local function qualityColor(q)
	local ok, r, g, b = pcall(C_Item.GetItemQualityColor, q or 1)
	if ok and r then
		return { r, g, b }
	end
	return C.text
end

local function itemIcon(id)
	local ok, icon = pcall(C_Item.GetItemIconByID, id)
	return ok and icon or FALLBACK_ICON
end

-- 2694 -> "2,694"
local function thousands(n)
	local s = tostring(math.floor(n or 0))
	local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (out:gsub("^,", ""))
end

local function axisX(level)
	local lo, hi = Logic.AXIS_LO, Logic.AXIS_HI
	level = math.max(lo, math.min(hi, level))
	return (level - lo) / (hi - lo) * AXIS_W
end

-- ---------------------------------------------------------------------------------------------------------
-- The frame
-- ---------------------------------------------------------------------------------------------------------
local f, list, content, msg, footer, levelText, toolbar, progress, strip, heads, detailHead
local rows, used = { dungeon = {}, section = {}, group = {}, item = {} }, {}
local nSpecs, view = 1, nil -- view: nil = overview, else the dungeon the detail shows

local function width()
	return PAD + NAME_W + 10 + AXIS_W + 10 + SPEC_W * math.max(1, nSpecs) + ITEMS_W + QUEST_W + DROPS_W + PAD + SCROLL_W
end

local function makeButton(parent, label, w, h)
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(w, h)
	b:SetText(label)
	return b
end

-- A flat clickable label (column heads, filter buttons).
local function flatButton(parent, w, h, justify)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(w, h)
	b.label = text(b, GameFontHighlightSmall, C.dim, justify or "LEFT")
	b.label:SetPoint("LEFT", 2, 0)
	b.label:SetPoint("RIGHT", -2, 0)
	local hl = fill(b, 1, 0.82, 0, 0.1, "HIGHLIGHT")
	hl:SetAllPoints()
	return b
end

local function build()
	f = CreateFrame("Frame", "DungeonUpgradesFrame", UIParent, "BackdropTemplate")
	f:SetSize(width(), HEIGHT)
	f:SetPoint("CENTER")
	f:SetFrameStrata("HIGH")
	f:SetToplevel(true)
	f:SetClampedToScreen(true)
	f:SetMovable(true)
	f:EnableMouse(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", f.StopMovingOrSizing)
	f:SetBackdrop({
		bgFile = "Interface\\Buttons\\WHITE8X8",
		edgeFile = "Interface\\Buttons\\WHITE8X8",
		edgeSize = 1,
	})
	f:SetBackdropColor(0.04, 0.05, 0.07, 0.94)
	f:SetBackdropBorderColor(0.42, 0.34, 0.19, 1)
	f:Hide()
	tinsert(UISpecialFrames, "DungeonUpgradesFrame")

	-- title bar
	local bar = CreateFrame("Frame", nil, f)
	bar:SetPoint("TOPLEFT", 1, -1)
	bar:SetPoint("TOPRIGHT", -1, -1)
	bar:SetHeight(34)
	fill(bar, 0.14, 0.125, 0.1, 1):SetAllPoints()
	local title = text(bar, GameFontNormalLarge, C.gold)
	title:SetPoint("LEFT", PAD, 0)
	title:SetText("Dungeon Upgrades")
	local close = CreateFrame("Button", nil, bar, "UIPanelCloseButton")
	close:SetPoint("RIGHT", 2, 0)
	levelText = text(bar, GameFontHighlightSmall, C.dim, "RIGHT")
	levelText:SetPoint("RIGHT", close, "LEFT", -4, 0)

	-- toolbar: the filter, the legend
	toolbar = CreateFrame("Frame", nil, f)
	toolbar:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, 0)
	toolbar:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", 0, 0)
	toolbar:SetHeight(32)
	toolbar.open = flatButton(toolbar, 96, 22, "CENTER")
	toolbar.open:SetPoint("LEFT", PAD, 0)
	toolbar.all = flatButton(toolbar, 80, 22, "CENTER")
	toolbar.all:SetPoint("LEFT", toolbar.open, "RIGHT", 4, 0)
	for _, b in ipairs({ toolbar.open, toolbar.all }) do
		b.bg = fill(b, 1, 1, 1, 0.06)
		b.bg:SetAllPoints()
	end
	toolbar.open:SetScript("OnClick", function()
		ns.filter = "open"
		UI.Refresh()
	end)
	toolbar.all:SetScript("OnClick", function()
		ns.filter = "all"
		UI.Refresh()
	end)
	toolbar.back = flatButton(toolbar, 120, 22, "LEFT")
	toolbar.back:SetPoint("LEFT", PAD, 0)
	toolbar.back.label:SetText("< All dungeons")
	color(toolbar.back.label, C.gold)
	toolbar.back:SetScript("OnClick", function()
		view = nil
		UI.Refresh()
	end)
	-- legend, right to left
	local legend = {
		{ "You", { 1, 1, 1 }, 1 },
		{ "Healer", C.teal, 4 },
		{ "DPS and tank", C.gold, 4 },
		{ "Journal range", { 0.45, 0.45, 0.45 }, 10 },
	}
	toolbar.legend = {}
	local anchor
	for i, l in ipairs(legend) do
		local fs = text(toolbar, GameFontHighlightSmall, C.faint, "LEFT")
		fs:SetText(l[1])
		if anchor then
			fs:SetPoint("RIGHT", anchor, "LEFT", -14, 0)
		else
			fs:SetPoint("RIGHT", -PAD, 0)
		end
		local sw = fill(toolbar, l[2][1], l[2][2], l[2][3], i == 4 and 0.35 or 1, "ARTWORK")
		sw:SetSize(l[3] == 1 and 2 or 14, l[3])
		sw:SetPoint("RIGHT", fs, "LEFT", -4, 0)
		anchor = sw
		toolbar.legend[i] = { fs, sw, role = (i == 2 and "healer") or (i == 3 and "dps") or nil }
	end

	-- 3 px progress bar under the toolbar
	progress = CreateFrame("Frame", nil, f)
	progress:SetPoint("TOPLEFT", toolbar, "BOTTOMLEFT", 0, 0)
	progress:SetPoint("TOPRIGHT", toolbar, "BOTTOMRIGHT", 0, 0)
	progress:SetHeight(3)
	fill(progress, 0, 0, 0, 0.6):SetAllPoints()
	progress.bar = fill(progress, C.gold[1], C.gold[2], C.gold[3], 1, "ARTWORK")
	progress.bar:SetPoint("TOPLEFT")
	progress.bar:SetPoint("BOTTOMLEFT")
	progress.bar:SetWidth(1)

	-- orange strip: the drop chances file is missing
	strip = CreateFrame("Frame", nil, f)
	strip:SetPoint("TOPLEFT", progress, "BOTTOMLEFT", 0, 0)
	strip:SetPoint("TOPRIGHT", progress, "BOTTOMRIGHT", 0, 0)
	strip:SetHeight(22)
	fill(strip, 0.45, 0.24, 0.04, 0.9):SetAllPoints()
	strip.text = text(strip, GameFontHighlightSmall, { 1, 0.85, 0.6 })
	strip.text:SetPoint("LEFT", PAD, 0)
	strip.text:SetPoint("RIGHT", -PAD, 0)
	strip.text:SetText(
		"Drop chances file not found. Every chance is an estimate, so the ranking is rough. Update Dungeon Upgrades to get the file."
	)
	strip:Hide()

	-- column heads (overview)
	heads = CreateFrame("Frame", nil, f)
	heads:SetHeight(32)
	local line = fill(heads, 0.29, 0.24, 0.14, 1, "BORDER")
	line:SetPoint("BOTTOMLEFT")
	line:SetPoint("BOTTOMRIGHT")
	line:SetHeight(1)
	heads.dungeon = flatButton(heads, NAME_W, 22)
	heads.dungeon:SetPoint("BOTTOMLEFT", PAD, 2)
	heads.dungeon:SetScript("OnClick", function()
		ns.sort = "level"
		UI.Refresh()
	end)
	heads.axis = CreateFrame("Frame", nil, heads)
	heads.axis:SetSize(AXIS_W, 30)
	heads.axis:SetPoint("BOTTOMLEFT", heads.dungeon, "BOTTOMRIGHT", 10, -2)
	heads.ticks = {}
	for lvl = Logic.AXIS_LO, Logic.AXIS_HI, 10 do
		local fs = text(heads.axis, GameFontHighlightSmall, C.faint, "CENTER")
		fs:SetText(tostring(lvl))
		fs:SetPoint("BOTTOM", heads.axis, "BOTTOMLEFT", axisX(lvl), 4)
		heads.ticks[#heads.ticks + 1] = fs
	end
	heads.you = text(heads.axis, GameFontNormalSmall, C.gold, "CENTER")
	heads.specs = {}
	heads.items = text(heads, GameFontHighlightSmall, C.dim, "CENTER")
	heads.items:SetText("Items")
	heads.quest = text(heads, GameFontHighlightSmall, C.dim, "CENTER")
	heads.quest:SetText("Quest")
	heads.drops = text(heads, GameFontHighlightSmall, C.dim, "LEFT")

	-- detail head: title, windows, score per spec, column labels
	detailHead = CreateFrame("Frame", nil, f)
	detailHead:SetHeight(76)
	detailHead.icon = detailHead:CreateTexture(nil, "ARTWORK")
	detailHead.icon:SetSize(36, 36)
	detailHead.icon:SetPoint("TOPLEFT", PAD, -6)
	detailHead.title = text(detailHead, GameFontNormalLarge, C.gold)
	detailHead.title:SetPoint("TOPLEFT", detailHead.icon, "TOPRIGHT", 10, -2)
	detailHead.sub = text(detailHead, GameFontHighlightSmall, C.dim)
	detailHead.sub:SetPoint("TOPLEFT", detailHead.title, "BOTTOMLEFT", 0, -4)
	detailHead.scores = {}
	detailHead.labels = {}
	detailHead.itemLabel = text(detailHead, GameFontHighlightSmall, C.dim)
	detailHead.itemLabel:SetPoint("BOTTOMLEFT", PAD, 4)
	detailHead.itemLabel:SetText("Item")
	detailHead.dropLabel = text(detailHead, GameFontHighlightSmall, C.dim, "CENTER")
	detailHead.dropLabel:SetWidth(DROP_W)
	detailHead.dropLabel:SetPoint("BOTTOMRIGHT", -SCROLL_W, 4)
	detailHead.dropLabel:SetText("Drop")
	local dl = fill(detailHead, 0.29, 0.24, 0.14, 1, "BORDER")
	dl:SetPoint("BOTTOMLEFT")
	dl:SetPoint("BOTTOMRIGHT")
	dl:SetHeight(1)
	detailHead:Hide()

	-- footer
	footer = CreateFrame("Frame", nil, f)
	footer:SetPoint("BOTTOMLEFT", 1, 1)
	footer:SetPoint("BOTTOMRIGHT", -1, 1)
	footer:SetHeight(28)
	fill(footer, 0.08, 0.075, 0.06, 1):SetAllPoints()
	footer.text = text(footer, GameFontHighlightSmall, C.dim)
	footer.text:SetPoint("LEFT", PAD, 0)
	footer.text:SetPoint("RIGHT", -PAD, 0)

	-- the list
	list = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
	list:SetPoint("BOTTOMRIGHT", footer, "TOPRIGHT", -SCROLL_W, 0)
	content = CreateFrame("Frame", nil, list)
	content:SetSize(10, 10)
	list:SetScrollChild(content)

	-- empty / broken message
	msg = CreateFrame("Frame", nil, f)
	msg:SetHeight(200)
	msg.title = text(msg, GameFontNormalLarge, C.text, "CENTER")
	msg.title:SetPoint("TOP")
	msg.title:SetPoint("LEFT")
	msg.title:SetPoint("RIGHT")
	msg.body = text(msg, GameFontHighlight, C.dim, "CENTER")
	msg.body:SetWordWrap(true)
	msg.links = {}
	for i, name in ipairs({ "Cheap Upgrades", "Dungeon Journal" }) do
		local l = text(msg, GameFontHighlight, C.text)
		l:SetText(name)
		local v = text(msg, GameFontHighlight, C.open, "RIGHT")
		l:SetPoint("TOPLEFT", msg.title, "BOTTOMLEFT", 0, -10 - (i - 1) * 18)
		v:SetPoint("TOPRIGHT", msg.title, "BOTTOMRIGHT", 0, -10 - (i - 1) * 18)
		msg.links[i] = { l, v }
	end
	msg.button = makeButton(msg, "", 160, 26)
	msg.button:SetPoint("TOP", msg.body, "BOTTOM", 0, -16)
	msg:Hide()
end

-- Lays the list out under whatever sits above it (heads or the detail head), below the strip when shown.
local function anchorBelow(top)
	local above = strip:IsShown() and strip or progress
	top:ClearAllPoints()
	top:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, 0)
	top:SetPoint("TOPRIGHT", above, "BOTTOMRIGHT", 0, 0)
	list:ClearAllPoints()
	list:SetPoint("TOPLEFT", top, "BOTTOMLEFT", 0, 0)
	list:SetPoint("BOTTOMRIGHT", footer, "TOPRIGHT", -SCROLL_W, 0)
	msg:ClearAllPoints()
	msg:SetPoint("TOPLEFT", top, "BOTTOMLEFT", 16, -24)
	msg:SetPoint("TOPRIGHT", top, "BOTTOMRIGHT", -16, -24)
end

-- ---------------------------------------------------------------------------------------------------------
-- Rows (pooled per kind)
-- ---------------------------------------------------------------------------------------------------------
local function cellSet(row, n, w, font, rightInset)
	row.cells = row.cells or {}
	for i = 1, n do
		local c = row.cells[i]
		if not c then
			c = text(row, font, C.text, "CENTER")
			row.cells[i] = c
		end
		c:SetWidth(w)
		c:ClearAllPoints()
		c:SetPoint("RIGHT", row, "RIGHT", -rightInset - (n - i) * w, 0)
		c:Show()
	end
	for i = n + 1, #row.cells do
		row.cells[i]:Hide()
	end
end

local function itemTooltip(owner, item, where, reqLevel)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	local link = ns.linkOf(item.id)
	if link then
		GameTooltip:SetHyperlink(link)
	else
		GameTooltip:SetItemByID(item.id)
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine("Dungeon Upgrades", C.gold[1], C.gold[2], C.gold[3])
	if where then
		GameTooltip:AddLine(where, 1, 1, 1)
	end
	if reqLevel then
		GameTooltip:AddLine("You can wear it at level " .. reqLevel, C.req[1], C.req[2], C.req[3])
	end
	GameTooltip:AddLine("Click to open it in the Dungeon Journal", C.dim[1], C.dim[2], C.dim[3])
	GameTooltip:Show()
end

local function openInJournal(item)
	if not A.openInJournal(item.id) then
		ns.print("the Dungeon Journal could not open " .. tostring(item.name))
	end
end

local function hideTooltip()
	GameTooltip:Hide()
end

local function newRow(kind)
	local row = CreateFrame((kind == "dungeon" or kind == "item") and "Button" or "Frame", nil, content)
	if kind == "dungeon" then
		row:SetHeight(ROW_H)
		local hl = fill(row, 1, 0.82, 0, 0.08, "HIGHLIGHT")
		hl:SetAllPoints()
		local sep = fill(row, 1, 1, 1, 0.04, "BORDER")
		sep:SetPoint("BOTTOMLEFT")
		sep:SetPoint("BOTTOMRIGHT")
		sep:SetHeight(1)
		row.name = text(row, GameFontHighlight, C.gold)
		row.name:SetPoint("LEFT", PAD, 0)
		row.name:SetWidth(NAME_W)
		row.axis = CreateFrame("Frame", nil, row)
		row.axis:SetSize(AXIS_W, ROW_H)
		row.axis:SetPoint("LEFT", PAD + NAME_W + 10, 0)
		row.box = fill(row.axis, 0.45, 0.45, 0.45, 0.3, "BORDER")
		row.bars = {}
		for i = 1, 2 do
			row.bars[i] = fill(row.axis, 1, 1, 1, 1, "ARTWORK")
			row.bars[i]:SetHeight(4)
		end
		row.you = fill(row.axis, 1, 1, 1, 0.85, "OVERLAY")
		row.you:SetSize(1, ROW_H - 6)
		row.items = text(row, GameFontHighlightSmall, C.dim, "CENTER")
		row.items:SetWidth(ITEMS_W)
		row.quest = text(row, GameFontHighlightSmall, C.gold, "CENTER")
		row.quest:SetWidth(QUEST_W)
		row.drops = {}
		for i = 1, Logic.TOP do
			local b = CreateFrame("Button", nil, row)
			b:SetSize(46, ROW_H)
			b:SetPoint("LEFT", row, "RIGHT", -(DROPS_W + PAD) + (i - 1) * 48, 0)
			b.icon = b:CreateTexture(nil, "ARTWORK")
			b.icon:SetSize(18, 18)
			b.icon:SetPoint("LEFT")
			b.value = text(b, GameFontHighlightSmall, C.text)
			b.value:SetPoint("LEFT", b.icon, "RIGHT", 3, 0)
			b:SetScript("OnEnter", function(self)
				if self.pick then
					itemTooltip(self, self.pick.item, self.pick.boss and self.pick.boss.name)
				end
			end)
			b:SetScript("OnLeave", hideTooltip)
			b:SetScript("OnClick", function(self)
				local parent = self:GetParent()
				parent:GetScript("OnClick")(parent)
			end)
			row.drops[i] = b
		end
		row.blocks = {}
		row:SetScript("OnClick", function(self)
			if self.d then
				view = self.d
				UI.Refresh()
			end
		end)
	elseif kind == "section" then
		row:SetHeight(SECTION_H)
		fill(row, 1, 1, 1, 0.03):SetAllPoints()
		row.label = text(row, GameFontNormalSmall, C.boss)
		row.label:SetPoint("LEFT", PAD, 0)
	elseif kind == "group" then
		row:SetHeight(GROUP_H)
		fill(row, 1, 1, 1, 0.035):SetAllPoints()
		row.tag = text(row, GameFontNormalSmall, C.gold)
		row.tag:SetPoint("LEFT", PAD + 8, 0)
		row.tag:SetText("[quest]")
		row.label = text(row, GameFontHighlight, C.boss)
		row.small = text(row, GameFontHighlightSmall, C.faint)
		row.small:SetPoint("LEFT", row.label, "RIGHT", 8, 0)
	else
		row:SetHeight(ITEM_H)
		row.chain = fill(row, 0.65, 0.55, 0.31, 1, "ARTWORK")
		row.chain:SetPoint("TOPLEFT", PAD + 1, 0)
		row.chain:SetPoint("BOTTOMLEFT", PAD + 1, 0)
		row.chain:SetWidth(2)
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(22, 22)
		row.icon:SetPoint("LEFT", PAD + 10, 0)
		row.name = text(row, GameFontHighlight, C.text)
		row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
		row.req = text(row, GameFontHighlightSmall, C.req)
		row.req:SetPoint("LEFT", row.name, "RIGHT", 6, 0)
		row.slot = text(row, GameFontHighlightSmall, C.faint)
		row.slot:SetPoint("LEFT", row.req, "RIGHT", 6, 0)
		row.drop = text(row, GameFontHighlightSmall, C.text, "CENTER")
		row.drop:SetWidth(DROP_W)
		row.drop:SetPoint("RIGHT", row, "RIGHT", 0, 0)
		local hl = fill(row, 1, 0.82, 0, 0.1, "HIGHLIGHT")
		hl:SetAllPoints()
		row:SetScript("OnEnter", function(self)
			itemTooltip(self, self.line.item, self.where, self.line.reqLevel)
		end)
		row:SetScript("OnLeave", hideTooltip)
		row:SetScript("OnClick", function(self)
			openInJournal(self.line.item)
		end)
	end
	return row
end

local function takeRow(kind)
	local pool = rows[kind]
	used[kind] = (used[kind] or 0) + 1
	local row = pool[used[kind]]
	if not row then
		row = newRow(kind)
		pool[used[kind]] = row
	end
	row:Show()
	return row
end

local function block(row, i, x, w)
	local b = row.blocks[i]
	if not b then
		b = fill(row, 1, 1, 1, 0.08, "ARTWORK")
		b:SetHeight(10)
		row.blocks[i] = b
	end
	b:ClearAllPoints()
	b:SetPoint("RIGHT", row, "RIGHT", x, 0)
	b:SetWidth(w)
	b:Show()
end

-- One spec cell of the overview: the score, "at N" when the window has not opened, "so far" while it grows.
local function specCell(fs, c, loading)
	local s = Logic.scoreText(c)
	if c.state == "soon" or c.state == "later" then
		if s ~= "" then
			s = s .. " at " .. c.lo
		end
		color(fs, s:find("^[~+]") and C.upDim or C.faint)
	elseif c.state == "past" then
		color(fs, C.faint)
	else
		color(fs, c.m > 0 and C.up or C.faint)
	end
	if loading and c.pending > 0 and c.m > 0 then
		s = s .. " so far"
	end
	fs:SetText(s)
end

local function drawDungeon(r, res, y, w, loading)
	local row = takeRow("dungeon")
	local d = r.d
	row.d = d
	row:SetPoint("TOPLEFT", 0, -y)
	row:SetWidth(w)
	row.name:SetText(d.name)
	color(row.name, (r.state == "open" and C.gold) or (r.state == "past" and C.faint) or C.dimTitle)
	-- the axis: journal box, one bar per role kind, you
	row.box:ClearAllPoints()
	row.box:SetPoint("LEFT", row.axis, "LEFT", axisX(d.lo), 0)
	row.box:SetSize(math.max(2, axisX(d.hi) - axisX(d.lo)), 14)
	for i, bar in ipairs(row.bars) do
		local b = r.bars[i]
		if b then
			local c = b.role == "healer" and C.teal or C.gold
			bar:SetColorTexture(c[1], c[2], c[3], b.on and 1 or 0.3)
			bar:ClearAllPoints()
			local yOff = #r.bars == 1 and 0 or (i == 1 and 3 or -3)
			bar:SetPoint("LEFT", row.axis, "LEFT", axisX(b.lo), yOff)
			bar:SetWidth(math.max(2, axisX(b.hi) - axisX(b.lo)))
			bar:Show()
		else
			bar:Hide()
		end
	end
	row.you:ClearAllPoints()
	row.you:SetPoint("CENTER", row.axis, "LEFT", axisX(res.level or 1), 0)
	-- spec cells
	local right = ITEMS_W + QUEST_W + DROPS_W + PAD
	cellSet(row, #r.cells, SPEC_W, GameFontHighlightSmall, right)
	for _, b in ipairs(row.blocks) do
		b:Hide()
	end
	for i, c in ipairs(r.cells) do
		specCell(row.cells[i], c, loading)
		if c.m == 0 and c.pending > 0 then
			block(row, i, -right - (#r.cells - i) * SPEC_W - 12, SPEC_W - 24)
		end
	end
	row.items:ClearAllPoints()
	row.items:SetPoint("RIGHT", row, "RIGHT", -(QUEST_W + DROPS_W + PAD), 0)
	row.quest:ClearAllPoints()
	row.quest:SetPoint("RIGHT", row, "RIGHT", -(DROPS_W + PAD), 0)
	local p = r.cells[res.primary]
	row.items:SetText(p and p.m > 0 and ("%d of %d"):format(p.n, p.m) or "")
	row.quest:SetText(r.quest and Logic.pctText(r.quest) or "")
	for i, b in ipairs(row.drops) do
		local pick = p and p.top[i]
		b.pick = pick
		if pick then
			b.icon:SetTexture(itemIcon(pick.item.id))
			b.icon:SetAlpha(r.state == "open" and 1 or 0.6)
			b.value:SetText(Logic.valueText(pick.value))
			color(b.value, pick.est and C.faint or C.text)
			b:Show()
		else
			b:Hide()
		end
	end
	row:SetAlpha(r.state == "past" and 0.6 or 1)
	return y + ROW_H
end

local function drawSection(label, y, w)
	local row = takeRow("section")
	row:SetPoint("TOPLEFT", 0, -y)
	row:SetWidth(w)
	row.label:SetText(label)
	return y + SECTION_H
end

local function setHeads(res)
	local specs = res.specs
	local arrow = res.sort == "level" and " ^" or ""
	heads.dungeon.label:SetText("Dungeon" .. arrow)
	color(heads.dungeon.label, res.sort == "level" and C.gold or C.dim)
	heads.you:ClearAllPoints()
	heads.you:SetPoint("TOP", heads.axis, "TOPLEFT", axisX(res.level or 1), -1)
	heads.you:SetText(tostring(res.level or ""))
	local right = ITEMS_W + QUEST_W + DROPS_W + PAD + SCROLL_W
	for i, s in ipairs(specs) do
		local c = heads.specs[i]
		if not c then
			c = flatButton(heads, SPEC_W, 22, "CENTER")
			c.icon = c:CreateTexture(nil, "ARTWORK")
			c.icon:SetSize(14, 14)
			c.label:ClearAllPoints()
			heads.specs[i] = c
			c:SetScript("OnClick", function(self)
				ns.sort = self.index
				UI.Refresh()
			end)
		end
		c.index = i
		c:ClearAllPoints()
		c:SetPoint("BOTTOMRIGHT", heads, "BOTTOMRIGHT", -right - (#specs - i) * SPEC_W, 2)
		c.icon:SetTexture(SPEC_ICON[s.key] or FALLBACK_ICON)
		c.label:SetText(s.short .. (res.sort == i and " v" or ""))
		color(c.label, res.sort == i and C.gold or C.dim)
		local wText = c.label:GetStringWidth()
		c.icon:ClearAllPoints()
		c.icon:SetPoint("CENTER", c, "CENTER", -(wText + 4) / 2, 0)
		c.label:SetPoint("LEFT", c.icon, "RIGHT", 4, 0)
		c:Show()
	end
	for i = #specs + 1, #heads.specs do
		heads.specs[i]:Hide()
	end
	heads.items:ClearAllPoints()
	heads.items:SetPoint("BOTTOMRIGHT", heads, "BOTTOMRIGHT", -(QUEST_W + DROPS_W + PAD + SCROLL_W), 8)
	heads.items:SetWidth(ITEMS_W)
	heads.quest:ClearAllPoints()
	heads.quest:SetPoint("BOTTOMRIGHT", heads, "BOTTOMRIGHT", -(DROPS_W + PAD + SCROLL_W), 8)
	heads.quest:SetWidth(QUEST_W)
	heads.drops:ClearAllPoints()
	heads.drops:SetPoint("BOTTOMLEFT", heads, "BOTTOMRIGHT", -(DROPS_W + PAD + SCROLL_W), 8)
	local p = specs[res.primary]
	heads.drops:SetText(p and ("Best drops, " .. p.short) or "Best drops")
end

local function showMessage(title, titleColor, body, links, button)
	msg.title:SetText(title)
	color(msg.title, titleColor)
	for _, pair in ipairs(msg.links) do
		pair[1]:SetShown(links ~= nil)
		pair[2]:SetShown(links ~= nil)
	end
	msg.body:ClearAllPoints()
	msg.body:SetPoint("LEFT")
	msg.body:SetPoint("RIGHT")
	if links then
		for i, state in ipairs(links) do
			msg.links[i][2]:SetText(state.text)
			color(msg.links[i][2], state.ok and C.open or C.red)
		end
		msg.body:SetPoint("TOP", msg.title, "BOTTOM", 0, -52)
		msg.body:SetJustifyH("LEFT")
	else
		msg.body:SetPoint("TOP", msg.title, "BOTTOM", 0, -10)
		msg.body:SetJustifyH("CENTER")
	end
	msg.body:SetText(body)
	if button then
		msg.button:SetText(button.label)
		msg.button:SetScript("OnClick", button.onClick)
		msg.button:Show()
	else
		msg.button:Hide()
	end
	msg:Show()
end

local function linkState(broken, global)
	if not broken then
		return { ok = true, text = "loaded" }
	end
	return { ok = false, text = type(_G[global]) == "table" and "not ready" or "not loaded" }
end

local function clearRows()
	for kind, pool in pairs(rows) do
		for _, row in ipairs(pool) do
			row:Hide()
			row:ClearAllPoints()
		end
		used[kind] = 0
	end
end

local function loadingText(m)
	return ("Scoring items %s of %s. Open dungeons first."):format(thousands(m.done), thousands(m.total))
end

-- ---------------------------------------------------------------------------------------------------------
-- The detail
-- ---------------------------------------------------------------------------------------------------------
local function drawDetail(m, w)
	local det = ns.detail(view)
	local specs, r = det.specs, det.row
	nSpecs = #specs
	detailHead.icon:SetTexture(view.icon or FALLBACK_ICON)
	detailHead.title:SetText(view.name)
	detailHead.sub:SetText(Logic.windowText(view, specs, r.cells))
	for i, s in ipairs(specs) do
		local fs = detailHead.scores[i]
		if not fs then
			fs = text(detailHead, GameFontNormal, C.up, "CENTER")
			detailHead.scores[i] = fs
			detailHead.labels[i] = text(detailHead, GameFontHighlightSmall, C.dim, "CENTER")
		end
		local x = -SCROLL_W - DROP_W - (#specs - i) * SPEC_W
		fs:SetWidth(SPEC_W)
		fs:ClearAllPoints()
		fs:SetPoint("TOPRIGHT", detailHead, "TOPRIGHT", x, -10)
		local c = r.cells[i]
		fs:SetText(c.m > 0 and (Logic.scoreText(c) .. "\nper run") or Logic.scoreText(c))
		color(fs, c.m > 0 and C.up or C.faint)
		fs:SetWordWrap(true)
		fs:Show()
		local lab = detailHead.labels[i]
		lab:SetWidth(SPEC_W)
		lab:ClearAllPoints()
		lab:SetPoint("BOTTOMRIGHT", detailHead, "BOTTOMRIGHT", x, 4)
		lab:SetText(s.short)
		lab:Show()
	end
	for i = #specs + 1, #detailHead.scores do
		detailHead.scores[i]:Hide()
		detailHead.labels[i]:Hide()
	end

	local y = 0
	local anyItem = false
	for _, g in ipairs(det.groups) do
		local row = takeRow("group")
		row:SetPoint("TOPLEFT", 0, -y)
		row:SetWidth(w)
		row.tag:SetShown(g.kind == "quest")
		row.label:ClearAllPoints()
		if g.kind == "quest" then
			row.label:SetPoint("LEFT", row.tag, "RIGHT", 6, 0)
		else
			row.label:SetPoint("LEFT", PAD + 8, 0)
		end
		row.label:SetText(g.name or "?")
		local small
		if g.kind == "trash" then
			small = "rare, any pull"
		else
			small = g.level and ("level " .. g.level) or ""
			if g.kind == "quest" then
				small = small .. (small ~= "" and ", " or "") .. (g.choice and "choose one, once" or "once")
			end
		end
		row.small:SetText(small)
		y = y + GROUP_H
		local where = g.kind == "quest" and ("Quest: " .. tostring(g.name)) or tostring(g.name)
		for _, line in ipairs(g.items) do
			anyItem = true
			local it = takeRow("item")
			it:SetPoint("TOPLEFT", 0, -y)
			it:SetWidth(w)
			it.line, it.where = line, where .. ", " .. view.name
			it.icon:SetTexture(itemIcon(line.item.id))
			it.name:SetText(line.item.name or ("item " .. line.item.id))
			color(it.name, qualityColor(line.item.quality))
			it.req:SetText(line.reqLevel and ("at level " .. line.reqLevel) or "")
			it.slot:SetText(line.item.slot or "")
			it.chain:SetShown(line.chained == true)
			cellSet(it, #line.cells, SPEC_W, GameFontNormal, DROP_W)
			for i, c in ipairs(line.cells) do
				local fs = it.cells[i]
				if c.up then
					fs:SetText(Logic.pctText(c.pct))
					color(fs, c.counts and C.up or C.upDim)
				else
					fs:SetText("-")
					color(fs, C.faint)
				end
			end
			if g.kind == "quest" then
				it.drop:SetText("100%")
				color(it.drop, C.gold)
			else
				it.drop:SetText(Logic.chanceText(line.chance, line.est))
				color(it.drop, line.est and C.faint or C.text)
			end
			-- keep the name clear of the columns
			it.name:SetWidth(0)
			local room = w - #line.cells * SPEC_W - DROP_W - PAD - 50
			if it.name:GetStringWidth() > room then
				it.name:SetWidth(room)
				it.req:SetText("")
				it.slot:SetText("")
			elseif it.name:GetStringWidth() + it.req:GetStringWidth() + it.slot:GetStringWidth() + 12 > room then
				it.slot:SetText("")
			end
			y = y + ITEM_H
		end
	end
	content:SetHeight(math.max(1, y))
	if not anyItem then
		showMessage(
			m.loading and "Loading items" or "Nothing beats what you wear",
			C.text,
			m.loading and loadingText(m)
				or ("No drop or quest reward here is an upgrade for %s."):format(Logic.specList(specs))
		)
	end
	footer.text:SetText(
		m.loading and loadingText(m)
			or "Bright green counts in the score (the best drop for its slot); dark green is covered by a better drop. ~ = estimated chance."
	)
end

-- ---------------------------------------------------------------------------------------------------------
-- Refresh
-- ---------------------------------------------------------------------------------------------------------
function UI.Refresh(model)
	if not f then
		build()
	end
	local m = model or ns.compute()
	clearRows()
	msg:Hide()
	local _, className = pcall(UnitClass, "player")
	levelText:SetText(("Level %d %s"):format(UnitLevel("player") or 0, className or ""))

	local L = m.links
	if L.cheapUpgrades or L.journal then
		view = nil
		nSpecs = 1
		f:SetWidth(width())
		toolbar.open:Hide()
		toolbar.all:Hide()
		toolbar.back:Hide()
		progress:Hide()
		strip:Hide()
		detailHead:Hide()
		heads:Hide()
		anchorBelow(heads)
		footer.text:SetText(L.cheapUpgrades or L.journal)
		local fix
		if L.cheapUpgrades then
			fix = type(_G.CheapUpgrades) == "table"
					and "Cheap Upgrades has not scored your gear yet: open it once (/cu)."
				or "Enable Cheap Upgrades in the AddOns list, then /reload."
		else
			fix = type(_G.ForeverDungeonJournal_NS) == "table" and "Open the Dungeon Journal once (/dj)."
				or "Enable ForeverDungeonJournal in the AddOns list, then /reload."
		end
		showMessage(
			L.cheapUpgrades and "Can't score items" or "Can't read dungeon loot",
			C.red,
			fix,
			{ linkState(L.cheapUpgrades, "CheapUpgrades"), linkState(L.journal, "ForeverDungeonJournal_NS") }
		)
		content:SetHeight(1)
		return
	end

	local res = m.result
	res.level = m.level
	nSpecs = #res.specs
	local w = width()
	f:SetWidth(w)
	local listW = w - 2 - SCROLL_W
	content:SetWidth(listW)

	progress:Show()
	local frac = (m.total and m.total > 0) and (m.done / m.total) or (m.loading and 0 or 1)
	progress.bar:SetWidth(math.max(1, (w - 2) * frac))
	progress.bar:SetShown(m.loading or not m.started)
	strip:SetShown(m.noData == true)
	for _, l in ipairs(toolbar.legend) do
		local show = true
		if l.role then
			show = false
			for _, s in ipairs(res.specs) do
				if (s.role == "healer") == (l.role == "healer") then
					show = true
				end
			end
		end
		l[1]:SetShown(show)
		l[2]:SetShown(show)
	end

	if view then
		toolbar.open:Hide()
		toolbar.all:Hide()
		toolbar.back:Show()
		heads:Hide()
		detailHead:Show()
		anchorBelow(detailHead)
		drawDetail(m, listW)
		return
	end

	toolbar.back:Hide()
	toolbar.open:Show()
	toolbar.all:Show()
	toolbar.open.label:SetText(("Open now  %d"):format(res.counts.open))
	toolbar.all.label:SetText(("All  %d"):format(res.counts.all))
	for _, pair in ipairs({ { toolbar.open, "open" }, { toolbar.all, "all" } }) do
		local on = res.filter == pair[2]
		color(pair[1].label, on and C.gold or C.dim)
		pair[1].bg:SetColorTexture(1, 0.82, 0, on and 0.14 or 0.04)
	end
	detailHead:Hide()
	heads:Show()
	anchorBelow(heads)
	setHeads(res)

	local y = 0
	for _, r in ipairs(res.rows) do
		y = drawDungeon(r, res, y, listW, m.loading)
	end
	if #res.soon > 0 then
		y = drawSection("Opens within " .. Logic.SOON .. " levels", y, listW)
		for _, r in ipairs(res.soon) do
			y = drawDungeon(r, res, y, listW, m.loading)
		end
	end
	content:SetHeight(math.max(1, y))

	if m.loading or not m.started then
		footer.text:SetText(m.started and loadingText(m) or "Scoring starts in a moment.")
	else
		local line = res.filter == "open" and Logic.moreText(res.counts)
			or ("%d dungeons. Click a row to open it."):format(res.counts.all)
		local bad = ns.unreadable()
		if bad > 0 then
			line = ("%s  %d %s could not be read and are left out."):format(line, bad, bad == 1 and "item" or "items")
		end
		footer.text:SetText(line)
	end

	if res.filter == "open" and not m.loading and m.started and not Logic.anyUpgrade(res.rows) then
		clearRows()
		showMessage(
			"Nothing beats what you wear",
			C.text,
			("No upgrades for %s in the %s open at level %d."):format(
				Logic.specList(res.specs),
				Logic.plural(res.counts.open, "dungeon", "dungeons"),
				m.level or 0
			),
			nil,
			{
				label = "Show all dungeons",
				onClick = function()
					ns.filter = "all"
					UI.Refresh()
				end,
			}
		)
	end
end

function UI.IsShown()
	return f ~= nil and f:IsShown()
end

function UI.Toggle()
	if UI.IsShown() then
		f:Hide()
		return
	end
	ns.ensureStarted()
	UI.Refresh()
	f:Show()
end
