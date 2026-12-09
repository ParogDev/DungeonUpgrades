-- UI.lua: the window. Title bar, the level-window slider, one column per followed spec, the list (dungeon -> boss or
-- quest -> item), the outlevelled footer, and the empty, loading and broken-link states. Verified in game, not
-- under busted.
local _, ns = ...

local Logic, A = ns.Logic, ns.Adapter
local UI = {}
ns.UI = UI

local COL_W, NAME_W, HEIGHT = 70, 340, 560
local ROW_H = { dungeon = 56, boss = 22, quest = 22, item = 32 }

local C = {
	gold = { 1, 0.82, 0 },
	text = { 0.9, 0.87, 0.81 },
	dim = { 0.66, 0.64, 0.58 },
	faint = { 0.58, 0.55, 0.5 },
	boss = { 0.84, 0.78, 0.61 },
	open = { 0.5, 0.86, 0.44 },
	warn = { 1, 0.7, 0.28 },
	req = { 1, 0.54, 0.12 },
	up = { 0.12, 1, 0 },
	red = { 1, 0.42, 0.37 },
	dimTitle = { 0.7, 0.6, 0.23 },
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

-- ---------------------------------------------------------------------------------------------------------
-- The frame
-- ---------------------------------------------------------------------------------------------------------
local f, list, content, msg, footer, summary, colHeads, levelText, sliderValue, sliderHint, slider
local rows, used = { dungeon = {}, boss = {}, quest = {}, item = {} }, {}
local nCols = 0

local function width()
	return NAME_W + COL_W * math.max(2, nCols)
end

local function makeButton(parent, label, w, h)
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(w, h)
	b:SetText(label)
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
	f:SetBackdropColor(0.04, 0.05, 0.07, 0.92)
	f:SetBackdropBorderColor(0.42, 0.34, 0.19, 1)
	f:Hide()
	tinsert(UISpecialFrames, "DungeonUpgradesFrame")

	-- title bar
	local bar = CreateFrame("Frame", nil, f)
	bar:SetPoint("TOPLEFT", 1, -1)
	bar:SetPoint("TOPRIGHT", -1, -1)
	bar:SetHeight(36)
	fill(bar, 0.14, 0.125, 0.1, 1):SetAllPoints()
	local title = text(bar, GameFontNormalLarge, C.gold)
	title:SetPoint("LEFT", 12, 0)
	title:SetText("Dungeon Upgrades")
	local close = CreateFrame("Button", nil, bar, "UIPanelCloseButton")
	close:SetPoint("RIGHT", 2, 0)
	levelText = text(bar, GameFontHighlightSmall, C.dim, "RIGHT")
	levelText:SetPoint("RIGHT", close, "LEFT", -4, 0)

	-- slider row
	local sl = CreateFrame("Frame", nil, f)
	sl:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, 0)
	sl:SetPoint("TOPRIGHT", bar, "BOTTOMRIGHT", 0, 0)
	sl:SetHeight(48)
	local label = text(sl, GameFontHighlight, C.boss)
	label:SetPoint("LEFT", 12, 0)
	label:SetText("Level window")
	local minus = makeButton(sl, "-", 24, 22)
	minus:SetPoint("LEFT", label, "RIGHT", 10, 0)
	slider = CreateFrame("Slider", nil, sl)
	slider:SetOrientation("HORIZONTAL")
	slider:SetSize(120, 16)
	slider:SetPoint("LEFT", minus, "RIGHT", 10, 0)
	slider:SetMinMaxValues(0, Logic.MAX_WIDEN)
	slider:SetValueStep(1)
	slider:SetObeyStepOnDrag(true)
	slider:EnableMouseWheel(true)
	local track = fill(slider, 0.35, 0.3, 0.2, 1, "ARTWORK")
	track:SetPoint("LEFT")
	track:SetPoint("RIGHT")
	track:SetHeight(2)
	local thumb = slider:CreateTexture(nil, "OVERLAY")
	thumb:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 1)
	thumb:SetSize(10, 16)
	slider:SetThumbTexture(thumb)
	local plus = makeButton(sl, "+", 24, 22)
	plus:SetPoint("LEFT", slider, "RIGHT", 10, 0)
	sliderValue = text(sl, GameFontNormal, C.gold)
	sliderValue:SetPoint("LEFT", plus, "RIGHT", 10, 0)
	sliderValue:SetWidth(28)
	sliderHint = text(sl, GameFontHighlightSmall, C.dim)
	sliderHint:SetPoint("LEFT", sliderValue, "RIGHT", 4, 0)
	slider:SetScript("OnValueChanged", function(_, v)
		local w = math.floor(v + 0.5)
		if w ~= ns.widen then
			ns.widen = w
			UI.Refresh()
		end
	end)
	slider:SetScript("OnMouseWheel", function(self, delta)
		self:SetValue(self:GetValue() + delta)
	end)
	minus:SetScript("OnClick", function()
		slider:SetValue(math.max(0, ns.widen - 1))
	end)
	plus:SetScript("OnClick", function()
		slider:SetValue(math.min(Logic.MAX_WIDEN, ns.widen + 1))
	end)
	local line = fill(sl, 0, 0, 0, 1, "ARTWORK")
	line:SetPoint("BOTTOMLEFT")
	line:SetPoint("BOTTOMRIGHT")
	line:SetHeight(1)

	-- column heads
	local heads = CreateFrame("Frame", nil, f)
	heads:SetPoint("TOPLEFT", sl, "BOTTOMLEFT", 0, 0)
	heads:SetPoint("TOPRIGHT", sl, "BOTTOMRIGHT", 0, 0)
	heads:SetHeight(24)
	summary = text(heads, GameFontHighlightSmall, C.faint)
	summary:SetPoint("LEFT", 12, 0)
	colHeads = { frame = heads }

	-- footer
	footer = CreateFrame("Frame", nil, f)
	footer:SetPoint("BOTTOMLEFT", 1, 1)
	footer:SetPoint("BOTTOMRIGHT", -1, 1)
	footer:SetHeight(32)
	fill(footer, 0.08, 0.075, 0.06, 1):SetAllPoints()
	footer.text = text(footer, GameFontHighlightSmall, C.dim)
	footer.text:SetPoint("LEFT", 12, 0)
	footer.text:SetPoint("RIGHT", -12, 0)

	-- the list
	list = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
	list:SetPoint("TOPLEFT", heads, "BOTTOMLEFT", 0, 0)
	list:SetPoint("BOTTOMRIGHT", footer, "TOPRIGHT", -24, 0)
	content = CreateFrame("Frame", nil, list)
	content:SetSize(10, 10)
	list:SetScrollChild(content)

	-- empty / loading / broken message
	msg = CreateFrame("Frame", nil, f)
	msg:SetPoint("TOPLEFT", heads, "BOTTOMLEFT", 16, -24)
	msg:SetPoint("TOPRIGHT", heads, "BOTTOMRIGHT", -16, -24)
	msg:SetHeight(200)
	msg.title = text(msg, GameFontNormalLarge, C.text, "CENTER")
	msg.title:SetPoint("TOP")
	msg.title:SetPoint("LEFT")
	msg.title:SetPoint("RIGHT")
	msg.body = text(msg, GameFontHighlight, C.dim, "CENTER")
	msg.body:SetWordWrap(true)
	msg.body:SetPoint("TOP", msg.title, "BOTTOM", 0, -10)
	msg.body:SetPoint("LEFT")
	msg.body:SetPoint("RIGHT")
	msg.links = {}
	for i, name in ipairs({ "Cheap Upgrades", "Dungeon Journal" }) do
		local l = text(msg, GameFontHighlight, C.text)
		l:SetText(name)
		local v = text(msg, GameFontHighlight, C.open, "RIGHT")
		l:SetPoint("TOPLEFT", msg.title, "BOTTOMLEFT", 0, -10 - (i - 1) * 18)
		v:SetPoint("TOPRIGHT", msg.title, "BOTTOMRIGHT", 0, -10 - (i - 1) * 18)
		msg.links[i] = { l, v }
	end
	msg.button = makeButton(msg, "", 140, 26)
	msg.button:SetPoint("TOP", msg.body, "BOTTOM", 0, -16)
	msg:Hide()
end

-- ---------------------------------------------------------------------------------------------------------
-- Rows (pooled per kind)
-- ---------------------------------------------------------------------------------------------------------
local function cells(row, n, font)
	row.cells = row.cells or {}
	for i = 1, n do
		local c = row.cells[i]
		if not c then
			c = text(row, font, C.text, "CENTER")
			c:SetWidth(COL_W)
			row.cells[i] = c
		end
		c:ClearAllPoints()
		c:SetPoint("RIGHT", row, "RIGHT", -(n - i) * COL_W, 0)
		c:Show()
	end
	for i = n + 1, #row.cells do
		row.cells[i]:Hide()
	end
end

local function itemTooltip(row)
	local r = row.data
	GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
	local link = ns.linkOf(r.item.id)
	if link then
		GameTooltip:SetHyperlink(link)
	else
		GameTooltip:SetItemByID(r.item.id)
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine("Dungeon Upgrades", C.gold[1], C.gold[2], C.gold[3])
	local g = row.group
	if g then
		local where = g.kind == "quest" and ("Quest: " .. tostring(g.name)) or tostring(g.name)
		if g.level then
			where = where .. ", level " .. g.level
		end
		GameTooltip:AddLine(where, 1, 1, 1)
	end
	if row.dungeonText then
		GameTooltip:AddLine(row.dungeonText, 1, 1, 1)
	end
	if r.reqLevel then
		GameTooltip:AddLine("You can wear it at level " .. r.reqLevel, C.req[1], C.req[2], C.req[3])
	end
	GameTooltip:AddLine("Click to open it in the Dungeon Journal", C.dim[1], C.dim[2], C.dim[3])
	GameTooltip:Show()
end

local function newRow(kind)
	local row = CreateFrame(kind == "item" and "Button" or "Frame", nil, content)
	row:SetHeight(ROW_H[kind])
	if kind == "dungeon" then
		fill(row, 0.11, 0.1, 0.086, 1):SetAllPoints()
		local top = fill(row, 0.29, 0.24, 0.14, 1, "BORDER")
		top:SetPoint("TOPLEFT")
		top:SetPoint("TOPRIGHT")
		top:SetHeight(1)
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(36, 36)
		row.icon:SetPoint("LEFT", 10, 0)
		row.title = text(row, GameFontNormalLarge, C.gold)
		row.title:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 10, -2)
		row.count = text(row, GameFontHighlightSmall, C.open)
		row.count:SetPoint("BOTTOMLEFT", row.title, "BOTTOMRIGHT", 8, 1)
		row.sub = text(row, GameFontHighlightSmall, C.dim)
		row.sub:SetPoint("TOPLEFT", row.title, "BOTTOMLEFT", 0, -3)
	elseif kind == "boss" or kind == "quest" then
		fill(row, 1, 1, 1, 0.035):SetAllPoints()
		row.label = text(row, GameFontHighlight, C.boss)
		if kind == "quest" then
			row.tag = text(row, GameFontNormalSmall, C.gold)
			row.tag:SetPoint("LEFT", 20, 0)
			row.tag:SetText("[quest]")
			row.label:SetPoint("LEFT", row.tag, "RIGHT", 6, 0)
		else
			row.label:SetPoint("LEFT", 20, 0)
		end
		row.small = text(row, GameFontHighlightSmall, C.faint)
		row.small:SetPoint("LEFT", row.label, "RIGHT", 8, 0)
	else
		row.chain = fill(row, 0.65, 0.55, 0.31, 1, "ARTWORK")
		row.chain:SetPoint("TOPLEFT", 11, 0)
		row.chain:SetPoint("BOTTOMLEFT", 11, 0)
		row.chain:SetWidth(2)
		row.icon = row:CreateTexture(nil, "ARTWORK")
		row.icon:SetSize(24, 24)
		row.icon:SetPoint("LEFT", 22, 0)
		row.name = text(row, GameFontHighlight, C.text)
		row.name:SetPoint("LEFT", row.icon, "RIGHT", 8, 0)
		row.req = text(row, GameFontHighlightSmall, C.req)
		row.req:SetPoint("LEFT", row.name, "RIGHT", 6, 0)
		row.slot = text(row, GameFontHighlightSmall, C.faint)
		row.slot:SetPoint("LEFT", row.req, "RIGHT", 6, 0)
		local hl = fill(row, 1, 0.82, 0, 0.12, "HIGHLIGHT")
		hl:SetAllPoints()
		row:SetScript("OnEnter", itemTooltip)
		row:SetScript("OnLeave", function()
			GameTooltip:Hide()
		end)
		row:SetScript("OnClick", function(self)
			if not A.openInJournal(self.data.item.id) then
				ns.print("the Dungeon Journal could not open " .. tostring(self.data.item.name))
			end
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

local function colStyle(st)
	if st.state == "open" then
		return C.open
	elseif st.state == "early" or st.state == "locked" then
		return C.warn
	end
	return C.dim
end

local function drawDungeon(entry, specs, y, w)
	local d = entry.d
	local row = takeRow("dungeon")
	row:SetPoint("TOPLEFT", 0, -y)
	row:SetWidth(w)
	row.icon:SetTexture(d.icon or FALLBACK_ICON)
	row.icon:SetAlpha(entry.real and 1 or 0.55)
	row.title:SetText(d.name)
	color(row.title, entry.real and C.gold or C.dimTitle)
	row.count:SetText(Logic.plural(entry.upgrades, "upgrade", "upgrades"))
	row.sub:SetText(Logic.rangeText(d, specs))
	cells(row, #specs, GameFontHighlightSmall)
	for i, st in ipairs(entry.cols) do
		row.cells[i]:SetText(Logic.colText(st))
		color(row.cells[i], colStyle(st))
	end
	-- the line the tooltip repeats
	local open, other = {}, {}
	for i, st in ipairs(entry.cols) do
		if st.state == "open" then
			open[#open + 1] = specs[i].short
		else
			other[#other + 1] = specs[i].short .. " " .. Logic.colText(st)
		end
	end
	local line = d.name
	if #open == #specs then
		line = line .. (#specs > 1 and ", open for every spec" or ", open")
	else
		if #open > 0 then
			line = line .. ", open for " .. table.concat(open, ", ")
		end
		line = line .. "; " .. table.concat(other, ", ")
	end
	return y + ROW_H.dungeon, line
end

local function drawGroup(g, y, w)
	local row = takeRow(g.kind)
	row:SetPoint("TOPLEFT", 0, -y)
	row:SetWidth(w)
	row.label:SetText(g.name or "?")
	local small = g.level and ("level " .. g.level) or ""
	if g.kind == "quest" and g.choice then
		small = small .. (small ~= "" and ", " or "") .. "choose one"
	end
	row.small:SetText(small)
	return y + ROW_H[g.kind]
end

local function drawItem(r, group, dungeonText, y, w)
	local row = takeRow("item")
	row:SetPoint("TOPLEFT", 0, -y)
	row:SetWidth(w)
	row.data, row.group, row.dungeonText = r, group, dungeonText
	local ok, icon = pcall(C_Item.GetItemIconByID, r.item.id)
	row.icon:SetTexture(ok and icon or FALLBACK_ICON)
	row.name:SetText(r.item.name or ("item " .. r.item.id))
	color(row.name, qualityColor(r.item.quality))
	row.req:SetText(r.reqLevel and ("at level " .. r.reqLevel) or "")
	row.slot:SetText(r.item.slot or "")
	row.chain:SetShown(r.chained == true)
	cells(row, #r.cells, GameFontNormal)
	for i, c in ipairs(r.cells) do
		local fs = row.cells[i]
		if c.up then
			fs:SetText(Logic.pctText(c.pct))
			color(fs, C.up)
			fs:SetAlpha(c.dim and 0.4 or 1)
		else
			fs:SetText("-")
			color(fs, C.faint)
			fs:SetAlpha(1)
		end
	end
	-- keep the name clear of the columns
	row.name:SetWidth(0)
	local room = w - #r.cells * COL_W - 60
	if row.name:GetStringWidth() > room then
		row.name:SetWidth(room)
		row.req:SetText("")
		row.slot:SetText("")
	end
	return y + ROW_H.item
end

local function setHeads(specs)
	colHeads.cells = colHeads.cells or {}
	for i, s in ipairs(specs) do
		local c = colHeads.cells[i]
		if not c then
			c = CreateFrame("Frame", nil, colHeads.frame)
			c:SetSize(COL_W, 24)
			c.icon = c:CreateTexture(nil, "ARTWORK")
			c.icon:SetSize(14, 14)
			c.label = text(c, GameFontHighlightSmall, C.text)
			colHeads.cells[i] = c
		end
		c:ClearAllPoints()
		c:SetPoint("RIGHT", colHeads.frame, "RIGHT", -24 - (#specs - i) * COL_W, 0)
		c.icon:SetTexture(SPEC_ICON[s.key] or FALLBACK_ICON)
		c.label:SetText(s.short)
		local wText = c.label:GetStringWidth()
		c.icon:ClearAllPoints()
		c.icon:SetPoint("CENTER", c, "CENTER", -(wText + 4) / 2, 0)
		c.label:ClearAllPoints()
		c.label:SetPoint("LEFT", c.icon, "RIGHT", 4, 0)
		c:Show()
	end
	for i = #specs + 1, #colHeads.cells do
		colHeads.cells[i]:Hide()
	end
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

-- ---------------------------------------------------------------------------------------------------------
-- Refresh
-- ---------------------------------------------------------------------------------------------------------
function UI.Refresh()
	if not f then
		build()
	end
	local m = ns.compute()
	for kind, pool in pairs(rows) do
		for _, row in ipairs(pool) do
			row:Hide()
			row:ClearAllPoints()
		end
		used[kind] = 0
	end
	msg:Hide()
	slider:SetValue(ns.widen)
	sliderValue:SetText("±" .. ns.widen)
	sliderHint:SetText(Logic.widenText(ns.widen))
	local _, className = pcall(UnitClass, "player")
	levelText:SetText(("Level %d %s"):format(UnitLevel("player") or 0, className or ""))

	local L = m.links
	if L.cheapUpgrades or L.journal then
		nCols = 0
		f:SetWidth(width())
		setHeads({})
		summary:SetText("")
		footer.text:SetText(L.cheapUpgrades or L.journal)
		local fix
		if L.cheapUpgrades then
			fix = type(_G.CheapUpgrades) == "table"
					and "Cheap Upgrades has not scored your gear yet: open it once (/cu)."
				or "Enable Cheap Upgrades in the AddOns list, then /reload."
		else
			fix = type(_G.ForeverDungeonJournal_NS) == "table" and "Open the Dungeon Journal once (/dj)."
				or "Enable the Dungeon Journal in the AddOns list, then /reload."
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

	local r = m.result
	nCols = #r.specs
	local w = width()
	f:SetWidth(w)
	local listW = w - 2 - 24
	content:SetWidth(listW)
	setHeads(r.specs)
	local sum = ("%s, %s"):format(
		Logic.plural(#r.dungeons, "dungeon", "dungeons"),
		Logic.plural(r.upgrades, "upgrade", "upgrades")
	)
	if r.pending > 0 then
		sum = sum .. (", %d items loading"):format(r.pending)
	end
	summary:SetText(sum)

	local y = 0
	for _, entry in ipairs(r.dungeons) do
		local line
		y, line = drawDungeon(entry, r.specs, y, listW)
		local group
		for _, row in ipairs(entry.rows) do
			if row.kind == "item" then
				y = drawItem(row, group, line, y, listW)
			else
				group = row
				y = drawGroup(row, y, listW)
			end
		end
	end
	content:SetHeight(math.max(1, y))

	if #r.hidden > 0 then
		local names = {}
		for _, d in ipairs(r.hidden) do
			if #names < 3 then
				names[#names + 1] = ("%s (%d-%d)"):format(d.name, d.lo, d.hi)
			end
		end
		local more = #r.hidden > 3 and (", and %d more"):format(#r.hidden - 3) or ""
		footer.text:SetText(
			("%s hidden, outlevelled: %s%s"):format(
				Logic.plural(#r.hidden, "dungeon", "dungeons"),
				table.concat(names, ", "),
				more
			)
		)
	else
		footer.text:SetText("No dungeon outlevelled")
	end

	if #r.dungeons == 0 then
		if r.pending > 0 then
			showMessage("Loading items", C.text, ("%d items are still loading."):format(r.pending))
		else
			local nextWiden = math.min(Logic.MAX_WIDEN, ns.widen + 2)
			showMessage(
				"Nothing beats what you wear",
				C.text,
				("No upgrades for %s in the %s open to you at level %d."):format(
					Logic.specList(r.specs),
					Logic.plural(r.checked, "dungeon", "dungeons"),
					m.level or 0
				),
				nil,
				nextWiden > ns.widen
						and {
							label = "Widen to ±" .. nextWiden,
							onClick = function()
								slider:SetValue(nextWiden)
							end,
						}
					or nil
			)
		end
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
	UI.Refresh()
	f:Show()
end
