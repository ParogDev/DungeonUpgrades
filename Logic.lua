-- Logic.lua: everything that can be decided without the game. Level windows, roles, reading the Dungeon Journal's
-- tables into one shape, and building the list the window draws. No WoW API in here: Core.lua passes the
-- journal's tables and a verdict function in, so busted can run all of it.
local _, ns = ...

local Logic = {}
ns.Logic = Logic

Logic.MAX_LEVEL = 60
Logic.MAX_WIDEN = 10
-- Forever's miss chance jumps at 3 levels above you (Cheap Upgrades' Scoring.MissChance: spells 17% at +3), so DPS
-- and tanks hit properly from 2 below the hardest boss.
Logic.HIT_GAP = 2

-- ---------------------------------------------------------------------------------------------------------
-- Roles, from Cheap Upgrades' spec keys (Scoring.SPECS). Anything not listed is DPS.
-- ---------------------------------------------------------------------------------------------------------
local TANKS = { DRUID = { BEAR = true }, PALADIN = { PROT = true }, WARRIOR = { PROT = true } }
local HEALERS = {
	DRUID = { RESTO = true },
	SHAMAN = { RESTO = true },
	PALADIN = { HOLY = true },
	PRIEST = { DISC = true, HOLY = true },
}

function Logic.roleOf(class, key)
	if TANKS[class] and TANKS[class][key] then
		return "tank"
	end
	if HEALERS[class] and HEALERS[class][key] then
		return "healer"
	end
	return "dps"
end

-- Column labels: a column is 70 px wide, so the long spec names get the short form players use.
local SHORT = {
	CAT = "Feral",
	BEAR = "Bear",
	RESTO = "Resto",
	BALANCE = "Balance",
	PROT = "Prot",
	HOLY = "Holy",
	RET = "Ret",
	DISC = "Disc",
	SHADOW = "Shadow",
	ELE = "Ele",
	ENH = "Enh",
	BM = "BM",
	MM = "MM",
	SV = "Survival",
	SVMELEE = "SV Melee",
	ASSA = "Assa",
	COMBAT = "Combat",
	SUB = "Sub",
	ARMS = "Arms",
	FURY = "Fury",
	ARCANE = "Arcane",
	FIRE = "Fire",
	FROST = "Frost",
	AFFLI = "Affli",
	DEMO = "Demo",
	DESTRO = "Destro",
}

function Logic.shortName(key, name)
	return SHORT[key] or (type(name) == "string" and name:gsub("%s*%b()", "")) or tostring(key)
end

-- ---------------------------------------------------------------------------------------------------------
-- Levels
-- ---------------------------------------------------------------------------------------------------------
-- The journal's range: "15-24", "60", "58+" (open-ended: up to the level cap). Returns lo, hi or nil.
function Logic.parseRange(s)
	if type(s) == "number" then
		return s, s
	end
	if type(s) ~= "string" then
		return nil
	end
	local lo, hi = s:match("^%s*(%d+)%s*%-%s*(%d+)%s*$")
	if lo then
		lo, hi = tonumber(lo), tonumber(hi)
		if lo > hi then
			lo, hi = hi, lo
		end
		return lo, hi
	end
	lo = s:match("^%s*(%d+)%s*%+%s*$")
	if lo then
		lo = tonumber(lo)
		return lo, math.max(lo, Logic.MAX_LEVEL)
	end
	lo = s:match("^%s*(%d+)%s*$")
	if lo then
		lo = tonumber(lo)
		return lo, lo
	end
	return nil
end

-- A boss level: "28", "51-53" (the higher counts), 28. nil when there is no number.
function Logic.bossLevel(s)
	if type(s) == "number" then
		return s
	end
	if type(s) ~= "string" then
		return nil
	end
	local best
	for n in s:gmatch("%d+") do
		n = tonumber(n)
		if not best or n > best then
			best = n
		end
	end
	return best
end

-- The real window for a role, before the slider: healers from the journal's low end, DPS and tanks from the
-- hardest boss - 2 (never above the journal's top). No boss levels: the journal's range.
function Logic.realWindow(d, role)
	local lo = d.lo
	if role ~= "healer" and d.hardest then
		lo = math.min(d.hardest - Logic.HIT_GAP, d.hi)
	end
	return lo, d.hi
end

-- Where a level sits for one spec. widen = the slider (both ends).
--   "open"   inside the real window
--   "early"  n levels below the real window, inside the widened one
--   "past"   n levels above the real window, inside the widened one
--   "locked" below the widened window; at = the level it opens at
--   "out"    above the widened window
function Logic.specState(level, lo, hi, widen)
	widen = widen or 0
	if level >= lo and level <= hi then
		return { state = "open" }
	end
	if level < lo then
		if level >= lo - widen then
			return { state = "early", n = lo - level }
		end
		return { state = "locked", at = lo - widen }
	end
	if level <= hi + widen then
		return { state = "past", n = level - hi }
	end
	return { state = "out" }
end

local function usable(st)
	return st.state == "open" or st.state == "early" or st.state == "past"
end
Logic.usable = usable

-- ---------------------------------------------------------------------------------------------------------
-- The journal's tables into one shape. Raids (FDJ.RAIDS pages) and attunement quests are left out.
-- Returns list, problems (strings naming each entry that didn't read, for selftest).
--   { name, icon, lo, hi, hardest, bosses = { { name, level, items } }, quests = { { name, level, faction,
--     choice, items } } }, item = { id, name, slot, quality }
-- ---------------------------------------------------------------------------------------------------------
local function lootItem(e)
	if type(e) ~= "table" then
		return nil
	end
	local id = tonumber(e[1] or e.itemID or e.id)
	if not id then
		return nil
	end
	return {
		id = id,
		name = e[2] or e.name,
		slot = type(e[3]) == "string" and e[3] or e.slotText,
		quality = tonumber(e[4] or e.quality),
	}
end

local function rewardItem(e)
	if type(e) ~= "table" then
		return nil
	end
	local id = tonumber(e[1] or e.itemID or e.id)
	if not id then
		return nil
	end
	return { id = id, name = e[2] or e.name, quality = tonumber(e[3] or e.quality) }
end

function Logic.normalize(db, bossLevels, raids)
	local out, problems = {}, {}
	if type(db) ~= "table" then
		return out, { "DB is not a table" }
	end
	local raidNames = {}
	for _, r in ipairs(type(raids) == "table" and raids or {}) do
		if type(r) == "table" and r.page then
			raidNames[r.page] = true
		end
	end
	bossLevels = type(bossLevels) == "table" and bossLevels or {}
	for name, entry in pairs(db) do
		if type(name) == "string" and not raidNames[name] and type(entry) == "table" then
			local lo, hi = Logic.parseRange(entry.level)
			if not lo then
				problems[#problems + 1] = name .. ": level " .. tostring(entry.level) .. " unreadable"
			else
				local d = { name = name, icon = entry.icon, lo = lo, hi = hi, bosses = {}, quests = {} }
				local levels = type(bossLevels[name]) == "table" and bossLevels[name] or {}
				for _, b in ipairs(type(entry.bosses) == "table" and entry.bosses or {}) do
					if type(b) == "table" and type(b.name) == "string" then
						local boss = { name = b.name, level = Logic.bossLevel(levels[b.name]), items = {} }
						for _, e in ipairs(type(b.loot) == "table" and b.loot or {}) do
							boss.items[#boss.items + 1] = lootItem(e)
						end
						if boss.level and (not d.hardest or boss.level > d.hardest) then
							d.hardest = boss.level
						end
						d.bosses[#d.bosses + 1] = boss
					end
				end
				for _, q in ipairs(type(entry.quests) == "table" and entry.quests or {}) do
					if type(q) == "table" and not q.attunement and type(q.rewardItems) == "table" then
						local quest = {
							name = q.name,
							id = q.id,
							level = tonumber(q.level),
							faction = q.faction,
							choice = q.rewardChoice == true,
							items = {},
						}
						for _, e in ipairs(q.rewardItems) do
							quest.items[#quest.items + 1] = rewardItem(e)
						end
						if #quest.items > 0 then
							d.quests[#d.quests + 1] = quest
						end
					end
				end
				out[#out + 1] = d
			end
		end
	end
	table.sort(out, function(a, b)
		if a.lo ~= b.lo then
			return a.lo < b.lo
		end
		return a.name < b.name
	end)
	return out, problems
end

function Logic.countItems(dungeons)
	local n = 0
	for _, d in ipairs(dungeons) do
		for _, b in ipairs(d.bosses) do
			n = n + #b.items
		end
		for _, q in ipairs(d.quests) do
			n = n + #q.items
		end
	end
	return n
end

local function factionOK(questFaction, player)
	if questFaction == nil or questFaction == "Both" or questFaction == "" then
		return true
	end
	return player == nil or questFaction == player
end
Logic.factionOK = factionOK

-- ---------------------------------------------------------------------------------------------------------
-- The list the window draws.
-- input = {
--   level, faction ("Alliance" | "Horde"), widen (0..MAX_WIDEN),
--   class, specs = { { key, name } } (Cheap Upgrades' followed specs, in its order),
--   dungeons (Logic.normalize),
--   verdict = function(itemID) -> nil while the item is loading, else { [specKey] = { state, pct, reqLevel } }
-- }
-- Returns {
--   specs = { { key, name, short, role } },
--   dungeons = { { d, cols = { [i] = specState + lo, hi }, real (some spec in its real window), upgrades,
--                  rows = { { kind = "boss"|"quest", ... } | { kind = "item", item, cells, reqLevel } } } },
--   hidden = { outlevelled dungeons }, upgrades, pending (items still loading among the dungeons in reach),
--   checked (dungeons in reach) }
-- ---------------------------------------------------------------------------------------------------------
local function itemRow(item, verdicts, cols)
	local cells, any, reqLevel = {}, false, nil
	for i, col in ipairs(cols) do
		local v = verdicts[col.key]
		local up = v and v.state == "upgrade" and (v.pct == nil or v.pct > 0)
		local counts = up and usable(col)
		cells[i] = { up = up, pct = v and v.pct, dim = up and not counts }
		if counts then
			any = true
		end
		if v and v.reqLevel and (not reqLevel or v.reqLevel < reqLevel) then
			reqLevel = v.reqLevel
		end
	end
	if not any then
		return nil
	end
	return { kind = "item", item = item, cells = cells, reqLevel = reqLevel }
end

function Logic.build(input)
	local level, widen = input.level, math.max(0, math.min(Logic.MAX_WIDEN, input.widen or 0))
	local specs = {}
	for _, s in ipairs(input.specs or {}) do
		specs[#specs + 1] = {
			key = s.key,
			name = s.name,
			short = Logic.shortName(s.key, s.name),
			role = Logic.roleOf(input.class, s.key),
		}
	end
	local result = { specs = specs, dungeons = {}, hidden = {}, upgrades = 0, pending = 0, checked = 0, widen = widen }
	for _, d in ipairs(input.dungeons or {}) do
		local cols, inReach, real = {}, false, false
		for i, s in ipairs(specs) do
			local lo, hi = Logic.realWindow(d, s.role)
			local st = Logic.specState(level, lo, hi, widen)
			st.key, st.lo, st.hi = s.key, lo, hi
			cols[i] = st
			if usable(st) then
				inReach = true
			end
			if st.state == "open" then
				real = true
			end
		end
		if level > d.hi + widen then
			result.hidden[#result.hidden + 1] = d
		elseif inReach then
			result.checked = result.checked + 1
			local entry = { d = d, cols = cols, real = real, rows = {}, upgrades = 0 }
			local function addGroup(header, items)
				local rows = {}
				for _, item in ipairs(items) do
					local verdicts = input.verdict(item.id)
					if verdicts == nil then
						result.pending = result.pending + 1
					else
						local row = itemRow(item, verdicts, cols)
						if row then
							rows[#rows + 1] = row
						end
					end
				end
				if #rows > 0 then
					entry.rows[#entry.rows + 1] = header
					for _, r in ipairs(rows) do
						entry.rows[#entry.rows + 1] = r
						if header.choice and #rows > 1 then
							r.chained = true
						end
					end
					entry.upgrades = entry.upgrades + #rows
				end
			end
			for _, b in ipairs(d.bosses) do
				addGroup({ kind = "boss", name = b.name, level = b.level }, b.items)
			end
			local quests = {}
			for _, q in ipairs(d.quests) do
				if factionOK(q.faction, input.faction) then
					quests[#quests + 1] = q
				end
			end
			table.sort(quests, function(a, b)
				return (a.level or 0) < (b.level or 0)
			end)
			for _, q in ipairs(quests) do
				addGroup({ kind = "quest", name = q.name, level = q.level, choice = q.choice, id = q.id }, q.items)
			end
			if entry.upgrades > 0 then
				result.dungeons[#result.dungeons + 1] = entry
				result.upgrades = result.upgrades + entry.upgrades
			end
		end
	end
	return result
end

-- ---------------------------------------------------------------------------------------------------------
-- Words
-- ---------------------------------------------------------------------------------------------------------
local function plural(n, one, many)
	return n == 1 and ("1 " .. one) or (n .. " " .. many)
end
Logic.plural = plural

-- A dungeon header's cell for one spec.
function Logic.colText(st)
	if st.state == "open" then
		return "open"
	elseif st.state == "early" then
		return plural(st.n, "level", "levels") .. " early"
	elseif st.state == "past" then
		return plural(st.n, "level", "levels") .. " past"
	elseif st.state == "locked" then
		return "opens at " .. st.at
	end
	return "outlevelled"
end

-- "Journal 15-24, DPS and tanks hit properly from 20"
function Logic.rangeText(d, specs)
	local text = ("Journal %d-%d"):format(d.lo, d.hi)
	local hitters = false
	for _, s in ipairs(specs) do
		if s.role ~= "healer" then
			hitters = true
		end
	end
	if hitters and d.hardest then
		text = text .. (", DPS and tanks hit properly from %d"):format(math.min(d.hardest - Logic.HIT_GAP, d.hi))
	elseif hitters then
		text = text .. ", no boss levels"
	end
	return text
end

function Logic.widenText(widen)
	if widen == 0 then
		return "doable now only"
	end
	return ("%d early, %d past"):format(widen, widen)
end

function Logic.pctText(pct)
	if not pct then
		return "new"
	end
	if pct >= 999 then
		return ">999%"
	end
	return ("+%d%%"):format(math.floor(pct + 0.5))
end

function Logic.specList(specs)
	local names = {}
	for _, s in ipairs(specs) do
		names[#names + 1] = s.short
	end
	if #names <= 1 then
		return names[1] or "your spec"
	end
	return table.concat(names, ", ", 1, #names - 1) .. " or " .. names[#names]
end

return Logic
