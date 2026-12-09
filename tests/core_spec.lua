local mock = require("tests.wow_mock")

local DB = {
	["Wailing Caverns"] = {
		level = "15-24",
		bosses = {
			{
				name = "Lord Cobrahn",
				npcID = 3669,
				loot = {
					{ 101, "Leggings of the Fang", "Legs, Leather", 3 },
					{ 102, "Cobrahn's Grasp", "Waist, Mail", 3 },
				},
			},
		},
		quests = {
			{
				name = "Leaders of the Fang",
				id = 914,
				level = 22,
				faction = "Both",
				rewardItems = { { 201, "Crescent Staff", 3 } },
			},
		},
	},
}
local LEVELS = { ["Wailing Caverns"] = { ["Lord Cobrahn"] = "20" } }
local CHANCES = { [3669] = { 101, 305 } }

local function start(chances)
	mock.install()
	local ns = mock.loadAddon(chances)
	mock.fire("ADDON_LOADED", "DungeonUpgrades")
	return ns
end

-- frames until the loader is done (or n frames)
local function runLoader(ns, n)
	for _ = 1, n or 200 do
		if ns.slicer:finished() then
			return
		end
		mock.update(1)
	end
end

describe("Core", function()
	it("names the missing addons as broken links", function()
		local ns = start(CHANCES)
		mock.fire("PLAYER_LOGIN")
		local s = DungeonUpgradesDB.selftest
		assert.equals("0.2.0", s.version)
		assert.equals("login", s.phase)
		assert.matches("CheapUpgrades global absent", s.cheapUpgradesLink)
		assert.matches("ForeverDungeonJournal_NS global absent", s.journalLink)
		assert.is_nil(s.dungeons)
		assert.is_false(s.evaluateHooked)
		mock.runTimers() -- the delayed start finds the links broken and waits
		assert.equals(0, ns.load.runs)
	end)

	it("names a Cheap Upgrades API change", function()
		start(CHANCES)
		mock.cheapUpgrades({ "CAT" }, {}).WatchedInfo = nil
		mock.journal(DB, LEVELS)
		mock.fire("PLAYER_LOGIN")
		assert.matches("CheapUpgrades.WatchedInfo absent", DungeonUpgradesDB.selftest.cheapUpgradesLink)
		assert.equals("ok", DungeonUpgradesDB.selftest.journalLink)
	end)

	it("scores nothing at login, then loads items in slices a few seconds later", function()
		local ns = start(CHANCES)
		local cu = mock.cheapUpgrades({ "CAT", "RESTO" }, {
			[101] = { CAT = { state = "upgrade", pct = 8, slot = 7 } },
			[102] = { CAT = { state = "upgrade", pct = 4, slot = 6 } },
			[201] = { RESTO = { state = "upgrade", pct = 12, slot = 16 } },
		})
		mock.journal(DB, LEVELS)
		mock.fire("PLAYER_LOGIN")
		local s = DungeonUpgradesDB.selftest
		assert.equals("ok", s.cheapUpgradesLink)
		assert.equals(1, s.dungeons)
		assert.equals(3, s.items)
		assert.equals("CAT=dps,RESTO=healer", s.specs)
		assert.matches("^1 npcs; 1 items known, 1 estimated; 0 bosses without data", s.dropChances)
		assert.same({}, mock.requested) -- nothing asked of the client at login
		assert.is_true(s.evaluateHooked)

		mock.cached[101] = true
		mock.cached[201] = true
		mock.runTimers() -- START_DELAY after login
		assert.equals(1, ns.load.runs)
		assert.equals("login", ns.load.startedBy)
		runLoader(ns, 5)
		assert.same({ 102 }, mock.requested) -- only the item the client did not have
		assert.is_false(ns.slicer:finished())
		mock.cached[102] = true
		mock.fire("ITEM_DATA_LOAD_RESULT", 102, true)
		runLoader(ns)
		assert.is_true(ns.slicer:finished())

		mock.fire("PLAYER_LOGOUT")
		s = DungeonUpgradesDB.selftest
		assert.equals("logout", s.phase)
		assert.equals(0, s.pending)
		assert.equals(1, s.open)
		assert.equals(3, s.loadItems)
		assert.equals(0, s.loadFailed)
		assert.equals(3, s.budgetMs)
		assert.is_true(s.slices >= 2)
		assert.is_true(s.loadMs > 0)
		assert.is_true(s.worstFrameMs <= 3 + 1) -- one item may overrun the budget, never by a whole slice
		assert.is_false(s.loading)
		assert.is_nil(s.lastError)

		-- the summary for a session outside the game: Leggings 30.5% x 8 = 2.44, Grasp (1 of 2, estimated) 50% x 4 = 2,
		-- so 2 of 4.44 rests on an estimate: "~"
		local sum = DungeonUpgradesDB.summary
		assert.equals(22, sum.level)
		assert.same(
			-- Cobrahn has Wowhead data without his Grasp: a rare 0.25% estimate, not 1 of his 2 items
			{ "Wailing Caverns +2.4% (2 of 2, open): Leggings of the Fang 2.4, Cobrahn's Grasp 0.0" },
			sum.specs.CAT
		)
		assert.same({}, sum.specs.RESTO) -- the staff is a quest reward: never in the per-run score

		-- Cheap Upgrades evaluates again (gear changed): scoring restarts after a short pause
		cu:Evaluate()
		assert.equals(1, cu.evaluations) -- their function still runs
		mock.runTimers()
		assert.equals(2, ns.load.runs)
		assert.equals("evaluate", ns.load.startedBy)
		assert.equals(0, ns.compute().result.pending) -- the old verdicts stay shown while rescoring
		assert.is_false(ns.slicer:finished())
		runLoader(ns)
		assert.is_true(ns.slicer:finished())
	end)

	it("gives up on an item the server does not know", function()
		local ns = start(CHANCES)
		mock.cheapUpgrades({ "CAT" }, {})
		mock.journal(DB, LEVELS)
		mock.fire("PLAYER_LOGIN")
		mock.cached[101], mock.cached[201] = true, true
		mock.runTimers()
		runLoader(ns, 5)
		mock.fire("ITEM_DATA_LOAD_RESULT", 102, false)
		runLoader(ns)
		assert.is_true(ns.slicer:finished())
		mock.fire("PLAYER_LOGOUT")
		assert.equals(1, DungeonUpgradesDB.selftest.loadFailed)
	end)

	it("runs on estimates when the drop chances file is missing", function()
		start(nil)
		mock.cheapUpgrades({ "CAT" }, {})
		mock.journal(DB, LEVELS)
		mock.fire("PLAYER_LOGIN")
		assert.matches("ns.DropChances absent", DungeonUpgradesDB.selftest.dropChances)
	end)

	it("answers /dup status in chat", function()
		start(CHANCES)
		mock.fire("PLAYER_LOGIN")
		SlashCmdList.DUNGEONUPGRADES("status")
		assert.matches("Cheap Upgrades CheapUpgrades global absent", mock.chat[1])
	end)
end)
