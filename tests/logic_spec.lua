local function loadLogic()
	local ns = {}
	assert(loadfile("Logic.lua"))("DungeonUpgrades", ns)
	return ns.Logic
end

local Logic = loadLogic()

-- A small journal in the Dungeon Journal's own shapes (positional loot and reward rows).
local DB = {
	["Ruins of Lordaeron"] = {
		level = "15-22",
		icon = "Interface\\Icons\\X",
		bosses = {
			{ name = "Witherfang", npcID = 100, loot = { { 1, "Witherbite Bracers", "Wrist, Leather", 3 } } },
			{
				name = "Rath'mael",
				npcID = 101,
				loot = { { 2, "Coldspire Staff", "Two-Hand, Staff", 3 }, { 9, "Quest Thing", "Quest Item", 1 } },
			},
			{ name = "Trash Drops", trash = true, loot = { { 11, "Mistwalker Boots", "Feet, Cloth", 3 } } },
		},
		quests = {
			{
				name = "Abominable Creatures",
				id = 500,
				level = 21,
				faction = "Both",
				rewardChoice = true,
				rewardItems = { { 3, "Grave Shroud", 3 }, { 4, "Slain Baron's Signet", 3 } },
			},
			{ name = "Horde Only", level = 20, faction = "Horde", rewardItems = { { 5, "Horde Ring", 3 } } },
			{ name = "Nothing", level = 18, faction = "Both", rewardItems = {} },
			{ name = "Attune", level = 60, attunement = "ONYXIA", rewardItems = { { 6, "Amulet", 3 } } },
		},
	},
	["Shadowfang Keep"] = {
		level = "20-30",
		bosses = { { name = "Odo the Blindwatcher", npcID = 102, loot = { { 7, "Girdle", "Waist, Leather", 3 } } } },
		quests = {},
	},
	["Ragefire Chasm"] = {
		level = "13-18",
		bosses = { { name = "Oggleflint", loot = { { 8, "Bone Knuckles", "Main Hand", 3 } } } },
	},
	["The Drowned City"] = { level = "30-38", bosses = { { name = "Nobody", loot = {} } } },
	["Onyxia's Lair"] = { level = "60", bosses = { { name = "Onyxia", loot = { { 10, "Head", "Neck", 4 } } } } },
	["Broken"] = { level = "soon" },
}
local LEVELS = {
	["Ruins of Lordaeron"] = { ["Witherfang"] = "17", ["Rath'mael"] = "20" },
	["Shadowfang Keep"] = { ["Odo the Blindwatcher"] = "24-25" },
	["Ragefire Chasm"] = { ["Oggleflint"] = "16" },
}
local RAIDS = { { key = "ONYXIA", page = "Onyxia's Lair" } }
-- Wowhead figures for two of the bosses (tenths of a percent); Odo (102) has none
local CHANCES = { [100] = { 1, 250 }, [101] = { 2, 300, 9, 900 } }

local function byName(list)
	local by = {}
	for _, d in ipairs(list) do
		by[d.name] = d
	end
	return by
end

describe("parseRange and bossLevel", function()
	it("reads every journal range form", function()
		assert.same({ 15, 24 }, { Logic.parseRange("15-24") })
		assert.same({ 60, 60 }, { Logic.parseRange("60") })
		assert.same({ 58, 60 }, { Logic.parseRange("58+") })
		assert.is_nil(Logic.parseRange("soon"))
		assert.is_nil(Logic.parseRange(nil))
	end)
	it("takes the higher end of a boss level range", function()
		assert.equals(53, Logic.bossLevel("51-53"))
		assert.equals(28, Logic.bossLevel("28"))
		assert.is_nil(Logic.bossLevel("??"))
	end)
end)

describe("roles", function()
	it("maps Cheap Upgrades spec keys to roles", function()
		assert.equals("tank", Logic.roleOf("DRUID", "BEAR"))
		assert.equals("tank", Logic.roleOf("WARRIOR", "PROT"))
		assert.equals("healer", Logic.roleOf("PRIEST", "HOLY"))
		assert.equals("healer", Logic.roleOf("SHAMAN", "RESTO"))
		assert.equals("dps", Logic.roleOf("DRUID", "CAT"))
		assert.equals("dps", Logic.roleOf("PRIEST", "SHADOW"))
	end)
	it("shortens unknown spec names", function()
		assert.equals("Feral", Logic.shortName("CAT", "Feral (Cat)"))
		assert.equals("Thing", Logic.shortName("NEW", "Thing (Odd)"))
	end)
end)

describe("windows", function()
	it("starts DPS and tanks 2 below the hardest boss, healers at the journal's low end", function()
		local d = { lo = 50, hi = 60, hardest = 60 }
		assert.same({ 58, 60 }, { Logic.realWindow(d, "dps") })
		assert.same({ 58, 60 }, { Logic.realWindow(d, "tank") })
		assert.same({ 50, 60 }, { Logic.realWindow(d, "healer") })
		assert.same({ 30, 38 }, { Logic.realWindow({ lo = 30, hi = 38 }, "dps") })
		assert.same({ 20, 20 }, { Logic.realWindow({ lo = 15, hi = 20, hardest = 25 }, "dps") })
	end)
	it("places a level: open, opening within 3 levels, later, past", function()
		assert.equals("open", Logic.windowState(22, 20, 30))
		assert.equals("soon", Logic.windowState(22, 25, 30))
		assert.equals("later", Logic.windowState(22, 26, 30))
		assert.equals("past", Logic.windowState(31, 20, 30))
	end)
end)

describe("normalize", function()
	local list, problems = Logic.normalize(DB, LEVELS, RAIDS)
	local by = byName(list)
	it("drops raids, reports unreadable levels and sorts by low level", function()
		assert.is_nil(by["Onyxia's Lair"])
		assert.is_nil(by["Broken"])
		assert.equals(1, #problems)
		assert.equals("Ragefire Chasm", list[1].name)
	end)
	it("keeps the boss npc id and the trash flag", function()
		local r = by["Ruins of Lordaeron"]
		assert.equals(100, r.bosses[1].npc)
		assert.is_false(r.bosses[1].trash)
		assert.is_true(r.bosses[3].trash)
		assert.is_nil(r.bosses[3].npc)
		assert.equals(20, r.hardest)
		assert.same({ id = 1, name = "Witherbite Bracers", slot = "Wrist, Leather", quality = 3 }, r.bosses[1].items[1])
	end)
	it("keeps quests with rewards, without attunements", function()
		local q = by["Ruins of Lordaeron"].quests
		assert.equals(2, #q)
		assert.is_true(q[1].choice)
		assert.equals(500, q[1].id)
	end)
	it("counts items and survives a missing table", function()
		assert.equals(9, Logic.countItems(list))
		local l, p = Logic.normalize(nil)
		assert.same({}, l)
		assert.equals(1, #p)
	end)
end)

describe("drop chances", function()
	local index = Logic.chanceIndex(CHANCES)
	it("indexes the flat generated lists", function()
		assert.same({ [2] = 300, [9] = 900 }, index[101])
		assert.is_nil(Logic.chanceIndex(nil))
	end)
	it("uses Wowhead's figure, else 1 of the boss's items, else 1% for trash", function()
		local boss = { npc = 101, items = { {}, {}, {}, {} } }
		assert.same({ 0.3, false }, { Logic.chance(index, boss, 2) })
		-- the boss has data but not this item: it is under the collector's 0.5% cut, not 1 in 4
		assert.same({ 0.0025, true }, { Logic.chance(index, boss, 77) })
		assert.same({ 0.25, true }, { Logic.chance(index, { items = boss.items }, 2) })
		assert.same({ 0.01, true }, { Logic.chance(index, { trash = true, items = boss.items }, 2) })
	end)
	it("estimates everything when the data file is missing", function()
		assert.same({ 0.5, true }, { Logic.chance(nil, { npc = 101, items = { {}, {} } }, 2) })
	end)
	it("gives every boss item its chance and counts what is known", function()
		local list = Logic.normalize(DB, LEVELS, RAIDS)
		local stats = Logic.attachChances(list, index)
		local r = byName(list)["Ruins of Lordaeron"]
		assert.equals(0.25, r.bosses[1].items[1].chance)
		assert.is_false(r.bosses[1].items[1].est)
		assert.equals(0.01, r.bosses[3].items[1].chance)
		assert.equals(3, stats.known) -- items 1, 2, 9
		assert.equals(3, stats.estimated) -- 7 (Odo), 8 (Oggleflint), 11 (trash)
		assert.equals(3, stats.bossesWithout) -- Odo, Oggleflint, The Drowned City's Nobody
	end)
end)

describe("Data/DropChances.lua", function()
	it("loads and holds item, tenths pairs per npc", function()
		local ns = {}
		assert(loadfile("Data/DropChances.lua"))("DungeonUpgrades", ns)
		assert.is_table(ns.DropChances)
		local npcs = 0
		for npc, flat in pairs(ns.DropChances) do
			npcs = npcs + 1
			assert.is_number(npc)
			assert.equals(0, #flat % 2)
			for i = 2, #flat, 2 do
				assert.is_true(flat[i] >= 1 and flat[i] <= 1000)
			end
		end
		assert.is_true(npcs > 100)
		-- Shade of Eranikus: Dire Nail, 1550 of 5285 kills
		assert.equals(293, Logic.chanceIndex(ns.DropChances)[5709][10828])
	end)
end)

describe("slot groups", function()
	it("pairs rings and trinkets, single slots otherwise", function()
		assert.same({ "finger", 2 }, { Logic.slotGroup(11) })
		assert.same({ "finger", 2 }, { Logic.slotGroup(12) })
		assert.same({ "trinket", 2 }, { Logic.slotGroup(14) })
		assert.same({ "slot16", 1 }, { Logic.slotGroup(16) })
		assert.same({ "finger", 2 }, { Logic.slotGroup(nil, "Finger") })
		assert.same({ "hands", 1 }, { Logic.slotGroup(nil, "Hands, Cloth") })
	end)
end)

-- A hand-made dungeon for scoring: items with fixed chances, verdicts per id.
local function item(id, chance, est)
	return { id = id, name = "item " .. id, chance = chance, est = est or false }
end
local function dungeon(bosses, quests)
	return { name = "Test", lo = 20, hi = 30, hardest = 28, bosses = bosses, quests = quests or {} }
end
local function up(pct, slot)
	return { CAT = { state = "upgrade", pct = pct, slot = slot } }
end

describe("scoreDungeon", function()
	it("takes the best chance x upgrade per slot and sums the slots", function()
		local d = dungeon({
			{ name = "A", items = { item(1, 0.3, false), item(2, 0.1, false) } },
			{ name = "B", items = { item(3, 0.5, false) } },
		})
		local V = { [1] = up(10, 10), [2] = up(40, 10), [3] = up(4, 1) }
		local s = Logic.scoreDungeon(d, "CAT", function(id)
			return V[id]
		end)
		-- hands: item 2 (0.1 x 40 = 4) beats item 1 (0.3 x 10 = 3); head: 0.5 x 4 = 2
		assert.near(6, s.score, 1e-9)
		assert.equals(2, s.n)
		assert.equals(3, s.m)
		assert.equals(2, s.top[1].item.id)
		assert.equals(3, s.top[2].item.id)
		assert.is_true(s.counted[d.bosses[1].items[2]])
		assert.is_nil(s.counted[d.bosses[1].items[1]])
		assert.is_false(s.est)
	end)
	it("leaves out an item the client could not load, without counting it as pending", function()
		local d = dungeon({ { name = "A", items = { item(1, 0.3, false), item(2, 0.5, false) } } })
		local V = { [1] = up(10, 10), [2] = false }
		local s = Logic.scoreDungeon(d, "CAT", function(id)
			return V[id]
		end)
		assert.equals(0, s.pending)
		assert.near(3, s.score, 1e-9)
		assert.equals(1, s.m)
	end)
	it("counts the best two for rings and trinkets", function()
		local d = dungeon({
			{ name = "A", items = { item(1, 0.2), item(2, 0.2), item(3, 0.2) } },
		})
		local V = { [1] = up(10, 11), [2] = up(20, 12), [3] = up(5, 11) }
		local s = Logic.scoreDungeon(d, "CAT", function(id)
			return V[id]
		end)
		assert.near(0.2 * 20 + 0.2 * 10, s.score, 1e-9)
		assert.equals(2, s.n)
		assert.equals(3, s.m)
	end)
	it("counts an item on two bosses once, from its better source", function()
		local d = dungeon({
			{ name = "A", items = { item(1, 0.1) } },
			{ name = "B", items = { item(1, 0.3) } },
		})
		local s = Logic.scoreDungeon(d, "CAT", function()
			return up(10, 11)
		end)
		assert.near(3, s.score, 1e-9)
		assert.equals(1, s.n)
		assert.equals("B", s.top[1].boss.name)
	end)
	it("marks a score resting more than a third on estimates", function()
		local d = dungeon({ { name = "A", items = { item(1, 0.1, false), item(2, 0.1, true) } } })
		local V = { [1] = up(20, 1), [2] = up(10, 2) }
		local s = Logic.scoreDungeon(d, "CAT", function(id)
			return V[id]
		end)
		assert.is_false(s.est) -- 1 of 3 exactly: not more than a third
		V[2] = up(11, 2)
		s = Logic.scoreDungeon(d, "CAT", function(id)
			return V[id]
		end)
		assert.is_true(s.est)
	end)
	it("caps a huge percentage and values an empty slot at NEW_PCT", function()
		local d = dungeon({ { name = "A", items = { item(1, 0.1), item(2, 0.1) } } })
		local V = { [1] = up(1500, 1), [2] = { CAT = { state = "upgrade", slot = 2 } } }
		local s = Logic.scoreDungeon(d, "CAT", function(id)
			return V[id]
		end)
		assert.near(0.1 * Logic.PCT_CAP + 0.1 * Logic.NEW_PCT, s.score, 1e-9)
	end)
	it("leaves worse items out and counts items still loading", function()
		local d = dungeon({ { name = "A", items = { item(1, 0.1), item(2, 0.1) } } })
		local s = Logic.scoreDungeon(d, "CAT", function(id)
			return id == 1 and { CAT = { state = "worse", pct = -3 } } or nil
		end)
		assert.equals(0, s.score)
		assert.equals(0, s.m)
		assert.equals(1, s.pending)
	end)
	it("keeps quest rewards out of the score", function()
		local d = dungeon({ { name = "A", items = { item(1, 0.1) } } }, {
			{ name = "Q", id = 7, faction = "Both", items = { { id = 2 } } },
			{ name = "H", faction = "Horde", items = { { id = 3 } } },
		})
		local V = { [1] = up(10, 1), [2] = up(30, 5), [3] = up(80, 5) }
		local verdict = function(id)
			return V[id]
		end
		local s = Logic.scoreDungeon(d, "CAT", verdict)
		assert.near(1, s.score, 1e-9)
		assert.equals(1, s.m)
		assert.equals(30, (Logic.questBest(d, "CAT", verdict, "Alliance")))
		assert.equals(80, (Logic.questBest(d, "CAT", verdict, "Horde")))
		assert.is_nil((Logic.questBest(d, "CAT", verdict, "Alliance", function(id)
			return id == 7
		end)))
	end)
end)

describe("build", function()
	local dungeons = Logic.normalize(DB, LEVELS, RAIDS)
	Logic.attachChances(dungeons, Logic.chanceIndex(CHANCES))
	local SPECS = { { key = "CAT", name = "Feral (Cat)" }, { key = "RESTO", name = "Restoration" } }
	local V = {
		[1] = { CAT = { state = "upgrade", pct = 6, slot = 9 }, RESTO = { state = "worse", pct = -3 } },
		[2] = { CAT = { state = "unusable" }, RESTO = { state = "upgrade", pct = 9, slot = 16 } },
		[3] = { CAT = { state = "upgrade", pct = 3 }, RESTO = { state = "upgrade", pct = 4 } },
		[4] = { CAT = { state = "upgrade", pct = 5 }, RESTO = { state = "upgrade", pct = 2, reqLevel = 23 } },
		[5] = { CAT = { state = "upgrade", pct = 50 } },
		[7] = { CAT = { state = "upgrade", pct = 10, slot = 6 }, RESTO = { state = "worse" } },
		[8] = { CAT = { state = "upgrade", pct = 2, slot = 16 } },
		[9] = {},
		[11] = {},
	}
	local function run(level, filter, sort, verdict)
		return Logic.build({
			level = level,
			faction = "Alliance",
			class = "DRUID",
			specs = SPECS,
			dungeons = dungeons,
			filter = filter,
			sort = sort,
			verdict = verdict or function(id)
				return V[id]
			end,
		})
	end
	local function names(rows)
		local out = {}
		for _, r in ipairs(rows) do
			out[#out + 1] = r.d.name
		end
		return out
	end

	it("Open now ranks what a spec can run and lists what opens within 3 levels", function()
		local r = run(17, "open")
		-- Ragefire (13-18) and Ruins (healer from 15) are open; Shadowfang opens at 20 for Resto: soon.
		-- Ranked by Feral: Bone Knuckles 1/1 (estimated) x 2 beats Witherbite Bracers 25% x 6.
		assert.same({ "Ragefire Chasm", "Ruins of Lordaeron" }, names(r.rows))
		assert.same({ "Shadowfang Keep" }, names(r.soon))
		assert.same({ open = 2, soon = 1, later = 1, past = 0, all = 4 }, r.counts)
		assert.equals("Feral", r.specs[1].short)
		assert.equals("healer", r.specs[2].role)
	end)
	it("scores each spec per dungeon, with the window state per spec", function()
		local ruins = run(17, "open").rows[2]
		assert.equals("Ruins of Lordaeron", ruins.d.name)
		local cat, resto = ruins.cells[1], ruins.cells[2]
		assert.equals("soon", cat.state) -- Feral hits properly from 18
		assert.equals(18, cat.lo)
		assert.equals("open", resto.state)
		assert.near(0.25 * 6, cat.score, 1e-9)
		assert.near(0.3 * 9, resto.score, 1e-9)
		assert.equals(5, ruins.quest) -- the best reward still open for Feral, outside the score
		assert.equals(2, #ruins.bars)
		assert.equals("dps", ruins.bars[1].role)
		assert.is_false(ruins.bars[1].on)
		assert.is_true(ruins.bars[2].on)
		assert.equals(18, Logic.opensAt(ruins))
	end)
	it("All shows every dungeon, outlevelled ones included, sorted by level on request", function()
		local r = run(32, "all", "level")
		assert.same({ "Ragefire Chasm", "Ruins of Lordaeron", "Shadowfang Keep", "The Drowned City" }, names(r.rows))
		assert.equals("past", r.rows[1].state)
		assert.equals("open", r.rows[4].state)
		assert.same({}, r.soon)
	end)
	it("sorts by a spec's score and uses that spec for items and drops", function()
		local r = run(22, "all", 2)
		assert.equals(2, r.primary)
		assert.equals("Ruins of Lordaeron", r.rows[1].d.name)
		r = run(22, "all", 1)
		-- Odo has no Wowhead figure: his only item is estimated at 1/1, x 10 = 10, ahead of Ragefire's 2 and Ruins' 1.5
		assert.same({ "Shadowfang Keep", "Ragefire Chasm", "Ruins of Lordaeron", "The Drowned City" }, names(r.rows))
		assert.is_true(r.rows[1].cells[1].est)
		assert.equals(1, r.primary)
	end)
	it("counts items still loading", function()
		local r = run(22, "open", nil, function()
			return nil
		end)
		assert.is_true(r.pending > 0)
		assert.is_false(Logic.anyUpgrade(r.rows))
	end)
	it("orders work: open dungeons first, each item once", function()
		local ids = Logic.workOrder(dungeons, 17, Logic.specsOf(SPECS, "DRUID"))
		-- Ragefire and Ruins are both open (by name), Shadowfang opens soon, The Drowned City later
		assert.same({ 8, 1, 2, 9, 11, 3, 4, 5, 7 }, ids)
		local seen = {}
		for _, id in ipairs(ids) do
			assert.is_nil(seen[id])
			seen[id] = true
		end
		assert.equals(9, #ids)
	end)
end)

describe("detail", function()
	local dungeons = Logic.normalize(DB, LEVELS, RAIDS)
	Logic.attachChances(dungeons, Logic.chanceIndex(CHANCES))
	local ruins = byName(dungeons)["Ruins of Lordaeron"]
	local V = {
		[1] = { CAT = { state = "upgrade", pct = 6, slot = 9 } },
		[2] = { CAT = { state = "worse" } },
		[3] = { CAT = { state = "upgrade", pct = 3 } },
		[4] = { CAT = { state = "upgrade", pct = 5, reqLevel = 23 } },
		[11] = { CAT = { state = "upgrade", pct = 2, slot = 9 } },
	}
	local det = Logic.detail(ruins, {
		level = 20,
		faction = "Alliance",
		class = "DRUID",
		specs = { { key = "CAT", name = "Feral" } },
		verdict = function(id)
			return V[id]
		end,
	})
	it("lists bosses, trash and quests with the upgrades only", function()
		local kinds = {}
		for _, g in ipairs(det.groups) do
			kinds[#kinds + 1] = g.kind .. ":" .. #g.items
		end
		assert.same({ "boss:1", "trash:1", "quest:2" }, kinds)
	end)
	it("says which upgrade counts and which a better drop covers", function()
		local bracers, boots = det.groups[1].items[1], det.groups[2].items[1]
		assert.is_true(bracers.cells[1].counts) -- 0.25 x 6 beats 0.01 x 2 for the wrist
		assert.is_false(boots.cells[1].counts)
		assert.is_true(boots.cells[1].up)
		assert.equals(0.01, boots.chance)
		assert.is_true(boots.est)
	end)
	it("shows quest rewards at 100%, chained when choose-one", function()
		local q = det.groups[3]
		assert.equals(1, q.items[1].chance)
		assert.is_true(q.items[1].chained)
		assert.equals(23, q.items[2].reqLevel)
	end)
end)

describe("Slicer", function()
	local function fakeClock()
		local c = { t = 0 }
		function c.now()
			return c.t
		end
		return c
	end

	it("stops a slice when the budget is spent and records the worst frame", function()
		local clock = fakeClock()
		local done = {}
		local s = Logic.Slicer.new({
			clock = clock.now,
			budget = 3,
			work = function(id)
				clock.t = clock.t + 1 -- every item costs 1 ms
				done[#done + 1] = id
				return "done"
			end,
		})
		s:reset({ 1, 2, 3, 4, 5, 6, 7 })
		assert.equals(3, s:step())
		assert.equals(3, s:step())
		assert.is_false(s:finished())
		clock.t = clock.t + 100 -- a frame passes
		assert.equals(1, s:step())
		assert.is_true(s:finished())
		assert.same({ 1, 2, 3, 4, 5, 6, 7 }, done)
		assert.equals(3, s.slices)
		assert.equals(3, s.worstFrameMs)
		assert.equals(107, s.loadMs)
		assert.equals(0, s:step())
	end)
	it("counts one slow item as the worst frame, never cuts it", function()
		local clock = fakeClock()
		local s = Logic.Slicer.new({
			clock = clock.now,
			budget = 3,
			work = function(id)
				clock.t = clock.t + (id == 2 and 9 or 0.5)
				return "done"
			end,
		})
		s:reset({ 1, 2, 3 })
		assert.equals(2, s:step())
		assert.equals(9.5, s.worstFrameMs)
		assert.equals(1, s:step())
		assert.is_true(s:finished())
	end)
	it("parks loading items, caps how many wait, and takes them back when they load", function()
		local clock = fakeClock()
		local loaded = {}
		local s = Logic.Slicer.new({
			clock = clock.now,
			budget = 3,
			maxWaiting = 2,
			work = function(id)
				return loaded[id] and "done" or "wait"
			end,
		})
		s:reset({ 1, 2, 3 })
		assert.equals(2, s:step()) -- 1 and 2 wait; 3 is held back by the cap
		assert.is_true(s:isWaiting(1))
		assert.equals(0, s:step())
		loaded[1] = true
		s:wake(1)
		assert.equals(2, s:step()) -- 1 done, then 3 waits
		assert.same({ 1, 3 }, { s:progress() })
		local reported = {}
		s.onFail = function(id)
			reported[#reported + 1] = id
		end
		s:fail(2)
		assert.same({ 2 }, reported)
		loaded[3] = true
		s:wake(3)
		s:step()
		assert.is_true(s:finished())
		assert.equals(1, s.failed)
		assert.equals(2, s.doneCount)
	end)
	it("gives up on an item that never loads", function()
		local clock = fakeClock()
		local s = Logic.Slicer.new({
			clock = clock.now,
			budget = 3,
			waitTimeout = 1000,
			work = function()
				return "wait"
			end,
		})
		s:reset({ 1 })
		s:step()
		clock.t = 1500
		s:step()
		assert.is_true(s:finished())
		assert.equals(1, s.failed)
	end)
	it("finishes at once with nothing to do", function()
		local s = Logic.Slicer.new({ clock = fakeClock().now, work = function() end })
		assert.is_true(s:finished())
		assert.equals(0, s.loadMs)
	end)
end)

describe("words", function()
	it("writes scores, chances and values", function()
		assert.equals("+4.3%", Logic.scoreText({ m = 2, score = 4.26, pending = 0 }))
		assert.equals("~+4.3%", Logic.scoreText({ m = 2, score = 4.26, est = true, pending = 0 }))
		assert.equals("-", Logic.scoreText({ m = 0, score = 0, pending = 0 }))
		assert.equals("", Logic.scoreText({ m = 0, score = 0, pending = 3 }))
		assert.equals("29%", Logic.chanceText(0.293))
		assert.equals("~11%", Logic.chanceText(0.1111, true))
		assert.equals("0.6%", Logic.chanceText(0.006))
		assert.equals("2.6", Logic.valueText(2.637))
		assert.equals("+14%", Logic.pctText(13.6))
		assert.equals("new", Logic.pctText(nil))
	end)
	it("says what Open now leaves out", function()
		assert.equals("28 more under All: 7 open later, 21 outlevelled", Logic.moreText({ later = 7, past = 21 }))
	end)
	it("describes the windows per spec", function()
		local d = { lo = 50, hi = 60, hardest = 55 }
		local specs = { { short = "Combat" }, { short = "Holy" } }
		local cells = { { state = "open", lo = 53 }, { state = "soon", lo = 52 } }
		assert.equals("Journal 50-60. Combat: open, from 53. Holy: opens at 52.", Logic.windowText(d, specs, cells))
		assert.equals("Feral or Resto", Logic.specList({ { short = "Feral" }, { short = "Resto" } }))
	end)
end)

describe("summary", function()
	it("ranks the open and soon dungeons per spec, with the top drops", function()
		local dungeons = Logic.normalize(DB, LEVELS, RAIDS)
		Logic.attachChances(dungeons, Logic.chanceIndex(CHANCES))
		local out = Logic.summary({
			level = 20,
			class = "DRUID",
			specs = { { key = "CAT", name = "Feral" } },
			dungeons = dungeons,
			verdict = function(id)
				return id == 1 and { CAT = { state = "upgrade", pct = 6, slot = 9 } } or {}
			end,
		})
		assert.same({ "Ruins of Lordaeron +1.5% (1 of 1, open): Witherbite Bracers 1.5" }, out.CAT)
	end)
end)
