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
			{ name = "Witherfang", loot = { { 1, "Witherbite Bracers", "Wrist, Leather", 3 } } },
			{
				name = "Rath'mael",
				loot = { { 2, "Coldspire Staff", "Two-Hand, Staff", 3 }, { 9, "Quest Thing", "Quest Item", 1 } },
			},
		},
		quests = {
			{
				name = "Abominable Creatures",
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
		bosses = { { name = "Odo the Blindwatcher", loot = { { 7, "Girdle", "Waist, Leather", 3 } } } },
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

describe("parseRange and bossLevel", function()
	it("reads every journal range form", function()
		assert.same({ 15, 24 }, { Logic.parseRange("15-24") })
		assert.same({ 60, 60 }, { Logic.parseRange("60") })
		assert.same({ 58, 60 }, { Logic.parseRange("58+") })
		assert.same({ 14, 60 }, { Logic.parseRange("14+") })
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
		assert.equals("tank", Logic.roleOf("PALADIN", "PROT"))
		assert.equals("tank", Logic.roleOf("WARRIOR", "PROT"))
		assert.equals("healer", Logic.roleOf("DRUID", "RESTO"))
		assert.equals("healer", Logic.roleOf("SHAMAN", "RESTO"))
		assert.equals("healer", Logic.roleOf("PALADIN", "HOLY"))
		assert.equals("healer", Logic.roleOf("PRIEST", "DISC"))
		assert.equals("healer", Logic.roleOf("PRIEST", "HOLY"))
		assert.equals("dps", Logic.roleOf("DRUID", "CAT"))
		assert.equals("dps", Logic.roleOf("PRIEST", "SHADOW"))
	end)
end)

describe("windows", function()
	it("starts DPS and tanks 2 below the hardest boss, not the last listed", function()
		local d = { lo = 50, hi = 60, hardest = 60 }
		assert.same({ 58, 60 }, { Logic.realWindow(d, "dps") })
		assert.same({ 58, 60 }, { Logic.realWindow(d, "tank") })
		assert.same({ 50, 60 }, { Logic.realWindow(d, "healer") })
	end)
	it("falls back to the range without boss levels", function()
		assert.same({ 30, 38 }, { Logic.realWindow({ lo = 30, hi = 38 }, "dps") })
	end)
	it("never starts above the journal's top", function()
		assert.same({ 20, 20 }, { Logic.realWindow({ lo = 15, hi = 20, hardest = 25 }, "dps") })
	end)
	it("places a level for one spec", function()
		assert.same({ state = "open" }, Logic.specState(22, 20, 30, 0))
		assert.same({ state = "locked", at = 23 }, Logic.specState(22, 23, 30, 0))
		assert.same({ state = "early", n = 1 }, Logic.specState(22, 23, 30, 2))
		assert.same({ state = "past", n = 4 }, Logic.specState(22, 13, 18, 4))
		assert.same({ state = "out" }, Logic.specState(22, 13, 18, 2))
	end)
end)

describe("normalize", function()
	local list, problems = Logic.normalize(DB, LEVELS, RAIDS)
	local by = {}
	for _, d in ipairs(list) do
		by[d.name] = d
	end
	it("drops raids, reports unreadable levels and sorts by low level", function()
		assert.is_nil(by["Onyxia's Lair"])
		assert.is_nil(by["Broken"])
		assert.equals(1, #problems)
		assert.equals("Ragefire Chasm", list[1].name)
	end)
	it("finds the hardest boss and reads positional rows", function()
		local r = by["Ruins of Lordaeron"]
		assert.equals(20, r.hardest)
		assert.same({ id = 1, name = "Witherbite Bracers", slot = "Wrist, Leather", quality = 3 }, r.bosses[1].items[1])
		assert.equals(25, by["Shadowfang Keep"].hardest)
		assert.is_nil(by["The Drowned City"].hardest)
	end)
	it("keeps quests with rewards, without attunements", function()
		local q = by["Ruins of Lordaeron"].quests
		assert.equals(2, #q)
		assert.is_true(q[1].choice)
		assert.same({ id = 3, name = "Grave Shroud", quality = 3 }, q[1].items[1])
	end)
	it("counts items", function()
		assert.equals(8, Logic.countItems(list))
	end)
	it("survives a missing table", function()
		local l, p = Logic.normalize(nil)
		assert.same({}, l)
		assert.equals(1, #p)
	end)
end)

describe("build", function()
	local dungeons = Logic.normalize(DB, LEVELS, RAIDS)
	local SPECS = { { key = "CAT", name = "Feral (Cat)" }, { key = "RESTO", name = "Restoration" } }
	local V = {
		[1] = { CAT = { state = "upgrade", pct = 6 }, RESTO = { state = "worse", pct = -3 } },
		[2] = { CAT = { state = "unusable" }, RESTO = { state = "upgrade", pct = 9 } },
		[3] = { CAT = { state = "upgrade", pct = 3 }, RESTO = { state = "upgrade", pct = 4 } },
		[4] = { CAT = { state = "upgrade", pct = 5 }, RESTO = { state = "upgrade", pct = 2, reqLevel = 23 } },
		[5] = { CAT = { state = "upgrade", pct = 50 } },
		[7] = { CAT = { state = "upgrade", pct = 10 }, RESTO = { state = "worse" } },
		[8] = { CAT = { state = "upgrade", pct = 2 } },
		[9] = {},
	}
	local function run(level, widen, verdict)
		return Logic.build({
			level = level,
			widen = widen,
			faction = "Alliance",
			class = "DRUID",
			specs = SPECS,
			dungeons = dungeons,
			verdict = verdict or function(id)
				return V[id]
			end,
		})
	end

	it("lists upgrades of the dungeons in reach and hides outlevelled ones", function()
		local r = run(22, 0)
		assert.same({ "dps", "healer" }, { r.specs[1].role, r.specs[2].role })
		assert.same({ "Feral", "Resto" }, { r.specs[1].short, r.specs[2].short })
		assert.equals(1, #r.dungeons) -- Shadowfang's only upgrade is Feral's, and Feral is locked there
		local ruins = r.dungeons[1]
		assert.equals("Ruins of Lordaeron", ruins.d.name)
		assert.equals(4, ruins.upgrades)
		assert.equals(4, r.upgrades)
		assert.equals(1, #r.hidden)
		assert.equals("Ragefire Chasm", r.hidden[1].name)
		assert.equals(0, r.pending)
	end)
	it("groups rows under their boss or quest, chains choose-one rewards, leaves the other faction out", function()
		local rows = run(22, 0).dungeons[1].rows
		local kinds = {}
		for _, row in ipairs(rows) do
			kinds[#kinds + 1] = row.kind == "item" and row.item.id or row.kind
		end
		assert.same({ "boss", 1, "boss", 2, "quest", 3, 4 }, kinds)
		assert.is_true(rows[6].chained)
		assert.equals(23, rows[7].reqLevel)
		assert.is_true(rows[2].cells[1].up)
		assert.is_false(rows[2].cells[2].up)
	end)
	it("dims a locked spec's verdict and lifts the lock when the slider widens", function()
		local r = run(22, 0)
		local sfk
		for _, e in ipairs(run(22, 2).dungeons) do
			if e.d.name == "Shadowfang Keep" then
				sfk = e
			end
		end
		assert.is_not_nil(sfk)
		assert.same("early", sfk.cols[1].state)
		assert.equals(1, sfk.cols[1].n)
		assert.equals("open", sfk.cols[2].state)
		assert.is_false(sfk.rows[2].cells[1].dim)
		assert.equals(4, r.upgrades)
	end)
	it("brings an outlevelled dungeon back past its top with a dimmed header", function()
		local r = run(22, 4)
		local rfc
		for _, e in ipairs(r.dungeons) do
			if e.d.name == "Ragefire Chasm" then
				rfc = e
			end
		end
		assert.is_not_nil(rfc)
		assert.is_false(rfc.real)
		assert.equals("past", rfc.cols[1].state)
		assert.equals(0, #r.hidden)
	end)
	it("counts items still loading", function()
		local r = run(22, 0, function()
			return nil
		end)
		assert.equals(0, #r.dungeons)
		assert.is_true(r.pending > 0)
	end)
end)

describe("words", function()
	it("says where a spec stands", function()
		assert.equals("open", Logic.colText({ state = "open" }))
		assert.equals("opens at 23", Logic.colText({ state = "locked", at = 23 }))
		assert.equals("1 level early", Logic.colText({ state = "early", n = 1 }))
		assert.equals("4 levels past", Logic.colText({ state = "past", n = 4 }))
	end)
	it("describes the range for the roles followed", function()
		local d = { lo = 20, hi = 30, hardest = 25 }
		assert.equals("Journal 20-30, DPS and tanks hit properly from 23", Logic.rangeText(d, { { role = "dps" } }))
		assert.equals("Journal 20-30", Logic.rangeText(d, { { role = "healer" } }))
		assert.equals("Journal 30-38, no boss levels", Logic.rangeText({ lo = 30, hi = 38 }, { { role = "tank" } }))
	end)
	it("formats percentages and spec lists", function()
		assert.equals("+14%", Logic.pctText(13.6))
		assert.equals(">999%", Logic.pctText(1500))
		assert.equals("new", Logic.pctText(nil))
		assert.equals("Feral or Resto", Logic.specList({ { short = "Feral" }, { short = "Resto" } }))
		assert.equals("doable now only", Logic.widenText(0))
		assert.equals("2 early, 2 past", Logic.widenText(2))
	end)
	it("shortens unknown spec names", function()
		assert.equals("Feral", Logic.shortName("CAT", "Feral (Cat)"))
		assert.equals("Thing", Logic.shortName("NEW", "Thing (Odd)"))
	end)
end)
