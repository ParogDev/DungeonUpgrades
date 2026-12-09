local mock = require("tests.wow_mock")

local DB = {
	["Wailing Caverns"] = {
		level = "15-24",
		bosses = { { name = "Lord Cobrahn", loot = { { 101, "Leggings of the Fang", "Legs, Leather", 3 } } } },
		quests = {},
	},
}
local LEVELS = { ["Wailing Caverns"] = { ["Lord Cobrahn"] = "20" } }

local function start()
	mock.install()
	local ns = mock.loadAddon()
	mock.fire("ADDON_LOADED", "DungeonUpgrades")
	return ns
end

describe("Core", function()
	it("names the missing addons as broken links", function()
		local ns = start()
		mock.fire("PLAYER_LOGIN")
		local s = DungeonUpgradesDB.selftest
		assert.equals("0.1.0", s.version)
		assert.equals("login", s.phase)
		assert.matches("CheapUpgrades global absent", s.cheapUpgradesLink)
		assert.matches("ForeverDungeonJournal_NS global absent", s.journalLink)
		assert.is_nil(s.dungeons)
		assert.is_false(s.evaluateHooked)
		assert.is_not_nil(ns.Logic)
	end)

	it("names a Cheap Upgrades API change", function()
		start()
		mock.cheapUpgrades({ "CAT" }, {}).WatchedInfo = nil
		mock.journal(DB, LEVELS)
		mock.fire("PLAYER_LOGIN")
		assert.matches("CheapUpgrades.WatchedInfo absent", DungeonUpgradesDB.selftest.cheapUpgradesLink)
		assert.equals("ok", DungeonUpgradesDB.selftest.journalLink)
	end)

	it("loads items, then counts dungeons and upgrades", function()
		local ns = start()
		local cu = mock.cheapUpgrades({ "CAT", "RESTO" }, { [101] = { CAT = { state = "upgrade", pct = 8 } } })
		mock.journal(DB, LEVELS)
		mock.fire("PLAYER_LOGIN")
		local s = DungeonUpgradesDB.selftest
		assert.equals("ok", s.cheapUpgradesLink)
		assert.equals("ok", s.journalLink)
		assert.equals(1, s.dungeons)
		assert.equals(1, s.items)
		assert.equals("CAT=dps,RESTO=healer", s.specs)
		assert.equals(1, s.pending)
		assert.same({ 101 }, mock.requested)
		assert.is_true(s.evaluateHooked)

		mock.cached[101] = true
		mock.fire("ITEM_DATA_LOAD_RESULT", 101, true)
		cu:Evaluate()
		assert.equals(1, cu.evaluations) -- their function still runs
		mock.fire("PLAYER_LOGOUT")
		s = DungeonUpgradesDB.selftest
		assert.equals("logout", s.phase)
		assert.equals(0, s.pending)
		assert.equals(1, s.shown)
		assert.equals(1, s.upgrades)
		assert.equals(1, s.requested)
		assert.is_nil(s.lastError)
		assert.is_not_nil(ns.model.result)
	end)

	it("answers /dup status in chat", function()
		start()
		mock.fire("PLAYER_LOGIN")
		SlashCmdList.DUNGEONUPGRADES("status")
		assert.matches("Cheap Upgrades CheapUpgrades global absent", mock.chat[1])
	end)
end)
