-- Logic.lua: everything that can be decided without the game. Level windows, roles, reading the Dungeon Journal's
-- tables into one shape, drop chances, the score per run, the overview and the detail the window draws, and the
-- time-sliced work queue. No WoW API in here: Core.lua passes the journal's tables, a verdict function and a clock
-- in, so busted can run all of it.
local _, ns = ...

local Logic = {}
ns.Logic = Logic

Logic.MAX_LEVEL = 60
Logic.AXIS_LO, Logic.AXIS_HI = 10, 60
-- Forever's miss chance jumps at 3 levels above you (Cheap Upgrades' Scoring.MissChance: spells 17% at +3), so DPS
-- and tanks hit properly from 2 below the hardest boss.
Logic.HIT_GAP = 2
Logic.SOON = 3 -- "Open now" also lists the dungeons that open within this many levels
Logic.TRASH_CHANCE = 0.01 -- a trash drop with no Wowhead figure
Logic.RARE_CHANCE = 0.0025 -- a boss with Wowhead data that does not list the item: under the 0.5% cut
Logic.EST_SHARE = 1 / 3 -- a score gets "~" when more than this share of it rests on estimated chances
Logic.NEW_PCT = 100 -- an item for an empty slot (Cheap Upgrades gives no percentage)
Logic.PCT_CAP = 100 -- one item never adds more than this percentage to a score
Logic.TOP = 3 -- best drops shown per row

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

-- Column labels: a column is narrow, so the long spec names get the short form players use.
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

function Logic.specsOf(list, class)
	local specs = {}
	for _, s in ipairs(list or {}) do
		specs[#specs + 1] = {
			key = s.key,
			name = s.name,
			short = Logic.shortName(s.key, s.name),
			role = Logic.roleOf(class, s.key),
		}
	end
	return specs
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

-- The window for a role: healers the journal's whole range, DPS and tanks from the hardest boss - 2 (never above
-- the journal's top). No boss levels: the journal's range.
function Logic.realWindow(d, role)
	local lo = d.lo
	if role ~= "healer" and d.hardest then
		lo = math.min(d.hardest - Logic.HIT_GAP, d.hi)
	end
	return lo, d.hi
end

-- Where a level sits in one window: "open", "soon" (opens within SOON levels), "later", "past".
function Logic.windowState(level, lo, hi)
	if level >= lo and level <= hi then
		return "open"
	end
	if level < lo then
		return (lo - level <= Logic.SOON) and "soon" or "later"
	end
	return "past"
end

local RANK = { open = 1, soon = 2, later = 3, past = 4 }

-- ---------------------------------------------------------------------------------------------------------
-- The journal's tables into one shape. Raids (FDJ.RAIDS pages) and attunement quests are left out.
-- Returns list, problems (strings naming each entry that didn't read, for selftest).
--   { name, icon, lo, hi, hardest, bosses = { { name, level, npc, trash, items } }, quests = { { name, id, level,
--     faction, choice, items } } }, item = { id, name, slot, quality }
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
						local boss = {
							name = b.name,
							level = Logic.bossLevel(levels[b.name]),
							npc = tonumber(b.npcID),
							trash = b.trash == true,
							items = {},
						}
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
-- Drop chances. data = ns.DropChances ({ [npc] = { item, tenths, item, tenths, ... } }) or nil when the file is
-- missing. attachChances gives every boss item chance (0..1) and est (true when it is an estimate) and returns
-- { known, estimated, bosses without data }.
-- ---------------------------------------------------------------------------------------------------------
function Logic.chanceIndex(data)
	if type(data) ~= "table" then
		return nil
	end
	local index = {}
	for npc, flat in pairs(data) do
		if type(flat) == "table" then
			local m = {}
			for i = 1, #flat - 1, 2 do
				m[flat[i]] = flat[i + 1]
			end
			index[npc] = m
		end
	end
	return index
end

-- chance (0..1), estimated
function Logic.chance(index, boss, itemID)
	local known = index and boss.npc and index[boss.npc]
	local tenths = known and known[itemID]
	if tenths then
		return tenths / 1000, false
	end
	if boss.trash then
		return Logic.TRASH_CHANCE, true
	end
	if known then
		-- The boss has Wowhead data and this item is not in it: the collector keeps only drops of 0.5% or more,
		-- so the item is rarer than that. 1/N would turn it into a 20-30% drop.
		return Logic.RARE_CHANCE, true
	end
	return 1 / math.max(1, #boss.items), true
end

function Logic.attachChances(dungeons, index)
	local stats = { known = 0, estimated = 0, bossesWithout = 0 }
	for _, d in ipairs(dungeons) do
		for _, b in ipairs(d.bosses) do
			if not b.trash and not (index and b.npc and index[b.npc]) then
				stats.bossesWithout = stats.bossesWithout + 1
			end
			for _, item in ipairs(b.items) do
				item.chance, item.est = Logic.chance(index, b, item.id)
				if item.est then
					stats.estimated = stats.estimated + 1
				else
					stats.known = stats.known + 1
				end
			end
		end
	end
	return stats
end

-- ---------------------------------------------------------------------------------------------------------
-- Score per run. For one spec: every boss item that is an upgrade (Cheap Upgrades' verdict) is worth
-- chance x upgrade %; per gear slot only the best counts (the best two for rings and trinkets, which have two
-- slots). Quest rewards are one-time and stay out.
-- verdict(itemID) -> nil while the item is loading, else { [specKey] = { state, pct, reqLevel, slot } }
-- ---------------------------------------------------------------------------------------------------------
local PAIRED = { [11] = "finger", [12] = "finger", [13] = "trinket", [14] = "trinket" }

-- Cheap Upgrades' slot number when it gave one (its Scoring.SLOTS), else the journal's slot text.
function Logic.slotGroup(slot, text)
	if type(slot) == "number" then
		local pair = PAIRED[slot]
		if pair then
			return pair, 2
		end
		return "slot" .. slot, 1
	end
	local first = type(text) == "string" and text:match("^%s*([^,]+)") or "?"
	first = first:lower():gsub("%s+$", "")
	if first == "finger" or first == "trinket" then
		return first, 2
	end
	return first, 1
end

local function upgradeOf(v)
	return v and v.state == "upgrade" and (v.pct == nil or v.pct > 0)
end
Logic.isUpgrade = upgradeOf

function Logic.scorePct(pct)
	if pct == nil then
		return Logic.NEW_PCT
	end
	return math.min(pct, Logic.PCT_CAP)
end

local function byValue(a, b)
	if a.value ~= b.value then
		return a.value > b.value
	end
	return a.item.id < b.item.id
end

-- Returns { score, n (items counted), m (upgrades available), est (score rests on estimates), pending (boss items
-- not scored yet), top = { pick, ... } (best first), counted = { [item] = true } }, pick = { item, boss, pct, value }
function Logic.scoreDungeon(d, key, verdict)
	local bySlot, pending, m = {}, 0, 0
	for _, b in ipairs(d.bosses) do
		for _, item in ipairs(b.items) do
			local v = verdict(item.id)
			if v == nil then
				pending = pending + 1
			elseif v then -- false: the client could not load the item; it is left out, not pending
				local s = v[key]
				if upgradeOf(s) then
					m = m + 1
					local group, slots = Logic.slotGroup(s.slot, item.slot)
					local list = bySlot[group]
					if not list then
						list = { slots = slots, byId = {} }
						bySlot[group] = list
					end
					local pick = {
						item = item,
						boss = b,
						pct = s.pct,
						value = (item.chance or 0) * Logic.scorePct(s.pct),
						est = item.est,
					}
					-- the same item on two bosses (shared loot) is one item: keep its better source
					local seen = list.byId[item.id]
					if not seen then
						list.byId[item.id] = pick
						list[#list + 1] = pick
					elseif pick.value > seen.value then
						for k, v2 in pairs(pick) do
							seen[k] = v2
						end
					end
				end
			end
		end
	end
	local picks, counted, total, estPart = {}, {}, 0, 0
	for _, list in pairs(bySlot) do
		table.sort(list, byValue)
		for i = 1, math.min(list.slots, #list) do
			local p = list[i]
			picks[#picks + 1] = p
			counted[p.item] = true
			total = total + p.value
			if p.est then
				estPart = estPart + p.value
			end
		end
	end
	table.sort(picks, byValue)
	local top = {}
	for i = 1, math.min(Logic.TOP, #picks) do
		top[i] = picks[i]
	end
	return {
		score = total,
		n = #picks,
		m = m,
		est = total > 0 and estPart > total * Logic.EST_SHARE,
		pending = pending,
		top = top,
		counted = counted,
	}
end

-- The best quest reward still to collect for one spec: pct (nil when none), pending.
function Logic.questBest(d, key, verdict, faction, done)
	local best, pending
	pending = 0
	for _, q in ipairs(d.quests) do
		if factionOK(q.faction, faction) and not (done and q.id and done(q.id)) then
			for _, item in ipairs(q.items) do
				local v = verdict(item.id)
				if v == nil then
					pending = pending + 1
				elseif v and upgradeOf(v[key]) then
					local pct = Logic.scorePct(v[key].pct)
					if not best or pct > best then
						best = pct
					end
				end
			end
		end
	end
	return best, pending
end

-- ---------------------------------------------------------------------------------------------------------
-- The overview.
-- input = {
--   level, faction, class, specs = { { key, name } } (Cheap Upgrades' followed specs, in its order),
--   dungeons (normalize + attachChances), verdict, done = function(questID) -> true when completed,
--   filter = "open" | "all", sort = "level" | spec index,
-- }
-- Returns {
--   specs = { { key, name, short, role } }, primary (spec index for Items, Quest and Best drops),
--   rows = { row }, soon = { row } (Open now only), counts = { open, soon, later, past, all },
--   pending (items not scored yet), filter, sort,
-- }
-- row = { d, state, cells = { [i] = scoreDungeon + { state, lo, hi } }, quest, bars = { { role, lo, hi, on } } }
-- ---------------------------------------------------------------------------------------------------------
local function barsOf(d, specs, level)
	local bars, seen = {}, {}
	for _, s in ipairs(specs) do
		local kind = s.role == "healer" and "healer" or "dps"
		if not seen[kind] then
			seen[kind] = true
			local lo, hi = Logic.realWindow(d, s.role)
			bars[#bars + 1] = { role = kind, lo = lo, hi = hi, on = level >= lo and level <= hi }
		end
	end
	table.sort(bars, function(a, b)
		return a.role < b.role -- dps (gold) under healer (teal)
	end)
	return bars
end

function Logic.row(d, input, specs, primary)
	local row = { d = d, cells = {}, state = "past", pending = 0 }
	for i, s in ipairs(specs) do
		local lo, hi = Logic.realWindow(d, s.role)
		local cell = Logic.scoreDungeon(d, s.key, input.verdict)
		cell.state, cell.lo, cell.hi = Logic.windowState(input.level, lo, hi), lo, hi
		row.cells[i] = cell
		if RANK[cell.state] < RANK[row.state] then
			row.state = cell.state
		end
		if cell.pending > row.pending then
			row.pending = cell.pending
		end
	end
	if specs[primary] then
		local qp
		row.quest, qp = Logic.questBest(d, specs[primary].key, input.verdict, input.faction, input.done)
		row.pending = row.pending + qp
	end
	row.bars = barsOf(d, specs, input.level)
	return row
end

-- The level a not-yet-open dungeon opens at (the lowest window start above the level), or nil.
function Logic.opensAt(row)
	local at
	for _, c in ipairs(row.cells) do
		if c.state == "soon" or c.state == "later" then
			at = (not at or c.lo < at) and c.lo or at
		end
	end
	return at
end

local function sorter(sort)
	if type(sort) == "number" then
		return function(a, b)
			local x, y = a.cells[sort], b.cells[sort]
			local sx, sy = x and x.score or 0, y and y.score or 0
			if sx ~= sy then
				return sx > sy
			end
			if a.d.lo ~= b.d.lo then
				return a.d.lo < b.d.lo
			end
			return a.d.name < b.d.name
		end
	end
	return function(a, b)
		if a.d.lo ~= b.d.lo then
			return a.d.lo < b.d.lo
		end
		if a.d.hi ~= b.d.hi then
			return a.d.hi < b.d.hi
		end
		return a.d.name < b.d.name
	end
end

function Logic.build(input)
	local specs = Logic.specsOf(input.specs, input.class)
	local sort = input.sort
	if type(sort) == "number" and not specs[sort] then
		sort = 1
	end
	if sort == nil then
		sort = specs[1] and 1 or "level"
	end
	local primary = type(sort) == "number" and sort or 1
	local filter = input.filter == "all" and "all" or "open"
	local result = {
		specs = specs,
		primary = primary,
		rows = {},
		soon = {},
		counts = { open = 0, soon = 0, later = 0, past = 0, all = 0 },
		pending = 0,
		filter = filter,
		sort = sort,
	}
	for _, d in ipairs(input.dungeons or {}) do
		local row = Logic.row(d, input, specs, primary)
		row.opensAt = Logic.opensAt(row)
		result.counts[row.state] = result.counts[row.state] + 1
		result.counts.all = result.counts.all + 1
		result.pending = result.pending + row.pending
		if filter == "all" or row.state == "open" then
			result.rows[#result.rows + 1] = row
		elseif row.state == "soon" then
			result.soon[#result.soon + 1] = row
		end
	end
	local by = sorter(sort)
	table.sort(result.rows, by)
	table.sort(result.soon, by)
	return result
end

-- Whether some spec has an upgrade in the rows Open now ranks (the empty state when not).
function Logic.anyUpgrade(rows)
	for _, row in ipairs(rows) do
		for _, c in ipairs(row.cells) do
			if c.m > 0 then
				return true
			end
		end
		if row.quest then
			return true
		end
	end
	return false
end

-- The item ids in the order they should be scored: open dungeons first, then the ones opening soon, then the rest
-- (nearest level first). Each id once.
function Logic.workOrder(dungeons, level, specs)
	local ranked = {}
	for _, d in ipairs(dungeons) do
		local best, dist = 4, 0
		for _, s in ipairs(specs) do
			local lo, hi = Logic.realWindow(d, s.role)
			local r = RANK[Logic.windowState(level, lo, hi)]
			best = math.min(best, r)
		end
		if level < d.lo then
			dist = d.lo - level
		elseif level > d.hi then
			dist = level - d.hi
		end
		ranked[#ranked + 1] = { d = d, rank = best, dist = dist }
	end
	table.sort(ranked, function(a, b)
		if a.rank ~= b.rank then
			return a.rank < b.rank
		end
		if a.dist ~= b.dist then
			return a.dist < b.dist
		end
		return a.d.name < b.d.name
	end)
	local ids, seen = {}, {}
	local function add(item)
		if item and not seen[item.id] then
			seen[item.id] = true
			ids[#ids + 1] = item.id
		end
	end
	for _, r in ipairs(ranked) do
		for _, b in ipairs(r.d.bosses) do
			for _, item in ipairs(b.items) do
				add(item)
			end
		end
		for _, q in ipairs(r.d.quests) do
			for _, item in ipairs(q.items) do
				add(item)
			end
		end
	end
	return ids
end

-- ---------------------------------------------------------------------------------------------------------
-- The dungeon detail: bosses in journal order (trash last, as the journal has it), then quest rewards; each item
-- that is an upgrade for some followed spec, with its pct per spec, whether it counts in that spec's score, and
-- its drop chance. Returns { row (as in build), groups = { { kind = "boss"|"trash"|"quest", name, level, choice,
-- items = { { item, chance, est, cells = { [i] = { up, pct, counts } }, reqLevel } } } } }
-- ---------------------------------------------------------------------------------------------------------
function Logic.detail(d, input)
	local specs = Logic.specsOf(input.specs, input.class)
	local row = Logic.row(d, input, specs, 1)
	local groups = {}
	local function itemLine(item, chance, est)
		local v = input.verdict(item.id)
		if not v then
			return nil
		end
		local cells, any, reqLevel = {}, false, nil
		for i, s in ipairs(specs) do
			local x = v[s.key]
			local up = upgradeOf(x) and true or false
			cells[i] = { up = up, pct = x and x.pct, counts = up and row.cells[i].counted[item] == true }
			any = any or up
			if x and x.reqLevel and (not reqLevel or x.reqLevel < reqLevel) then
				reqLevel = x.reqLevel
			end
		end
		if not any then
			return nil
		end
		return { item = item, chance = chance, est = est, cells = cells, reqLevel = reqLevel }
	end
	for _, b in ipairs(d.bosses) do
		local g = { kind = b.trash and "trash" or "boss", name = b.name, level = b.level, npc = b.npc, items = {} }
		for _, item in ipairs(b.items) do
			g.items[#g.items + 1] = itemLine(item, item.chance, item.est)
		end
		if #g.items > 0 then
			groups[#groups + 1] = g
		end
	end
	local quests = {}
	for _, q in ipairs(d.quests) do
		if factionOK(q.faction, input.faction) and not (input.done and q.id and input.done(q.id)) then
			quests[#quests + 1] = q
		end
	end
	table.sort(quests, function(a, b)
		return (a.level or 0) < (b.level or 0)
	end)
	for _, q in ipairs(quests) do
		local g = { kind = "quest", name = q.name, level = q.level, choice = q.choice, id = q.id, items = {} }
		for _, item in ipairs(q.items) do
			g.items[#g.items + 1] = itemLine(item, 1, false)
		end
		if #g.items > 0 then
			for _, line in ipairs(g.items) do
				line.chained = q.choice and #g.items > 1
			end
			groups[#groups + 1] = g
		end
	end
	return { row = row, specs = specs, groups = groups }
end

-- ---------------------------------------------------------------------------------------------------------
-- The time-sliced work queue. One step runs work(id) for queued ids until budget ms have passed on the clock,
-- then stops; the caller runs one step per frame. work returns "done", "wait" (the item is loading: wake(id)
-- puts it back, fail(id) gives up on it) or "fail". Waiting ids are capped (maxWaiting) so the client is not
-- asked for hundreds of items at once, and a wait longer than waitTimeout ms counts as failed.
-- opts = { clock = function() -> ms, budget = ms, work = function(id) -> state, maxWaiting, waitTimeout }
-- ---------------------------------------------------------------------------------------------------------
local Slicer = {}
Slicer.__index = Slicer
Logic.Slicer = Slicer

function Slicer.new(opts)
	local s = setmetatable({}, Slicer)
	s.clock = opts.clock
	s.budget = opts.budget or 3
	s.work = opts.work
	s.maxWaiting = opts.maxWaiting or 40
	s.waitTimeout = opts.waitTimeout or 15000
	s.onFail = opts.onFail
	s:reset({})
	return s
end

function Slicer:reset(ids)
	self.queue, self.head = ids, 1
	self.ready = {}
	self.waiting, self.nWaiting = {}, 0
	self.total = #ids
	self.doneCount, self.failed = 0, 0
	self.slices, self.worstFrameMs, self.busyMs = 0, 0, 0
	self.startedAt = #ids > 0 and self.clock() or nil
	self.finishedAt = nil
	self.loadMs = nil
	if #ids == 0 then
		self.finishedAt = self.clock()
		self.loadMs = 0
	end
end

function Slicer:finished()
	return self.finishedAt ~= nil
end

function Slicer:progress()
	return self.doneCount + self.failed, self.total
end

function Slicer:wake(id)
	if self.waiting[id] then
		self.waiting[id] = nil
		self.nWaiting = self.nWaiting - 1
		self.ready[#self.ready + 1] = id
	end
end

function Slicer:fail(id)
	if self.waiting[id] then
		self.waiting[id] = nil
		self.nWaiting = self.nWaiting - 1
		self.failed = self.failed + 1
		if self.onFail then
			self.onFail(id)
		end
	end
end

function Slicer:isWaiting(id)
	return self.waiting[id] ~= nil
end

-- A frame's cost spent elsewhere for this work (rebuilding the list): counts toward worstFrameMs.
function Slicer:note(ms)
	if ms > self.worstFrameMs then
		self.worstFrameMs = ms
	end
	self.busyMs = self.busyMs + ms
end

local function nextId(self)
	local id = table.remove(self.ready, 1)
	if id then
		return id
	end
	if self.nWaiting >= self.maxWaiting then
		return nil
	end
	if self.head <= #self.queue then
		id = self.queue[self.head]
		self.head = self.head + 1
		return id
	end
	return nil
end

-- One frame's worth. Returns the number of ids worked on.
function Slicer:step()
	if self.finishedAt then
		return 0
	end
	local t0 = self.clock()
	for id, since in pairs(self.waiting) do
		if t0 - since > self.waitTimeout then
			self:fail(id)
		end
	end
	local n = 0
	while true do
		local id = nextId(self)
		if not id then
			break
		end
		n = n + 1
		local r = self.work(id)
		if r == "wait" then
			if not self.waiting[id] then
				self.waiting[id] = t0
				self.nWaiting = self.nWaiting + 1
			end
		elseif r == "fail" then
			self.failed = self.failed + 1
			if self.onFail then
				self.onFail(id)
			end
		else
			self.doneCount = self.doneCount + 1
		end
		if self.clock() - t0 >= self.budget then
			break
		end
	end
	local now = self.clock()
	if n > 0 then
		self.slices = self.slices + 1
		self:note(now - t0)
	end
	if self.head > #self.queue and #self.ready == 0 and self.nWaiting == 0 then
		self.finishedAt = now
		self.loadMs = now - (self.startedAt or now)
	end
	return n
end

-- ---------------------------------------------------------------------------------------------------------
-- Words
-- ---------------------------------------------------------------------------------------------------------
local function plural(n, one, many)
	return n == 1 and ("1 " .. one) or (n .. " " .. many)
end
Logic.plural = plural

-- A score: "+4.3%", "~+4.3%" when it rests on estimates, "–" when there is nothing, "" while nothing is scored.
function Logic.scoreText(cell)
	if cell.m == 0 then
		return cell.pending > 0 and "" or "-"
	end
	return ("%s+%.1f%%"):format(cell.est and "~" or "", cell.score)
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

-- A drop chance: "29%", "0.6%", "~11%".
function Logic.chanceText(chance, est)
	local pct = (chance or 0) * 100
	local s
	if pct < 1 then
		s = ("%.1f%%"):format(pct)
	else
		s = ("%d%%"):format(math.floor(pct + 0.5))
	end
	return (est and "~" or "") .. s
end

-- One pick's value as the row shows it under its icon: "2.6".
function Logic.valueText(v)
	return ("%.1f"):format(v)
end

-- "Journal 50-60. Combat: open, from 53. Holy: at 52."
function Logic.windowText(d, specs, cells)
	local parts = { ("Journal %d-%d."):format(d.lo, d.hi) }
	for i, s in ipairs(specs) do
		local c = cells[i]
		local what
		if c.state == "open" then
			what = "open, from " .. c.lo
		elseif c.state == "past" then
			what = "outlevelled"
		else
			what = "opens at " .. c.lo
		end
		parts[#parts + 1] = ("%s: %s."):format(s.short, what)
	end
	if not d.hardest then
		parts[#parts + 1] = "No boss levels in the journal: DPS windows use its range."
	end
	return table.concat(parts, " ")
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

-- The footer under Open now: "28 more under All: 7 open later, 21 outlevelled".
function Logic.moreText(counts)
	local more = counts.later + counts.past
	if more == 0 then
		return "Every dungeon is listed"
	end
	return ("%d more under All: %d open later, %d outlevelled"):format(more, counts.later, counts.past)
end

-- ---------------------------------------------------------------------------------------------------------
-- The ranked summary for DungeonUpgradesDB.summary, readable outside the game. Per spec, the best `limit`
-- dungeons that are open or open soon: { [specKey] = { "Sunken Temple +4.3% (5 of 9, open): Dire Nail 2.6, ..." } }
-- ---------------------------------------------------------------------------------------------------------
function Logic.summary(input, limit)
	limit = limit or 5
	local specs = Logic.specsOf(input.specs, input.class)
	local out = {}
	for i, s in ipairs(specs) do
		local list = {}
		for _, d in ipairs(input.dungeons or {}) do
			local row = Logic.row(d, input, specs, i)
			local c = row.cells[i]
			if (c.state == "open" or c.state == "soon") and c.m > 0 then
				list[#list + 1] = { d = d, c = c }
			end
		end
		table.sort(list, function(a, b)
			if a.c.score ~= b.c.score then
				return a.c.score > b.c.score
			end
			return a.d.name < b.d.name
		end)
		local lines = {}
		for k = 1, math.min(limit, #list) do
			local e = list[k]
			local drops = {}
			for _, p in ipairs(e.c.top) do
				drops[#drops + 1] = ("%s %s"):format(tostring(p.item.name or p.item.id), Logic.valueText(p.value))
			end
			lines[k] = ("%s %s (%d of %d, %s): %s"):format(
				e.d.name,
				Logic.scoreText(e.c),
				e.c.n,
				e.c.m,
				e.c.state == "open" and "open" or ("at " .. e.c.lo),
				table.concat(drops, ", ")
			)
		end
		out[s.key] = lines
	end
	return out
end

return Logic
