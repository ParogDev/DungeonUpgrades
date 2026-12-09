-- Minimal WoW client globals so Logic, Adapter and Core load under busted, plus stand-ins for Cheap Upgrades and
-- the Dungeon Journal. Dumb tables, not a client; the window and the real check are the in-game reload.
local M = {}

local function newFrame()
	local f = { _events = {} }
	function f:RegisterEvent(e)
		self._events[e] = true
	end
	function f:SetScript(k, fn)
		self["_" .. k] = fn
	end
	M.frames[#M.frames + 1] = f
	return f
end

function M.install()
	M.frames, M.timers, M.chat, M.requested = {}, {}, {}, {}
	M.cached = {} -- [itemID] = true once the client "has" the item
	_G.CreateFrame = newFrame
	_G.DEFAULT_CHAT_FRAME = {
		AddMessage = function(_, line)
			M.chat[#M.chat + 1] = line
		end,
	}
	_G.SlashCmdList = {}
	_G.WOW_PROJECT_ID = 18
	_G.GetBuildInfo = function()
		return "1.60.1", "70938", "Dec 1 2026", 16001
	end
	_G.C_AddOns = {
		GetAddOnMetadata = function(name)
			return name == "DungeonUpgrades" and "@project-version@" or "1.0"
		end,
	}
	_G.C_Timer = {
		After = function(_, fn)
			M.timers[#M.timers + 1] = fn
		end,
	}
	_G.C_Item = {
		GetItemInfo = function(id)
			if M.cached[id] then
				return "item " .. id, "|Hitem:" .. id .. "|h"
			end
			return nil
		end,
		RequestLoadItemDataByID = function(id)
			M.requested[#M.requested + 1] = id
		end,
	}
	_G.UnitLevel = function()
		return 22
	end
	_G.UnitFactionGroup = function()
		return "Alliance"
	end
	_G.hooksecurefunc = function(t, name, fn)
		local orig = t[name]
		t[name] = function(...)
			local r = orig(...)
			fn(...)
			return r
		end
	end
	_G.date = os.date
	-- a clock that moves 0.1 ms per reading and 16 ms per frame (M.update)
	M.clock = 0
	_G.debugprofilestop = function()
		M.clock = M.clock + 0.1
		return M.clock
	end
	M.completed = {}
	_G.C_QuestLog = {
		IsQuestFlaggedCompleted = function(id)
			return M.completed[id] == true
		end,
	}
	_G.CheapUpgrades = nil
	_G.ForeverDungeonJournal_NS = nil
	_G.DungeonUpgrades = nil
	_G.DungeonUpgradesDB = nil
end

-- Cheap Upgrades with the given followed specs; verdicts: [itemID] = { [key] = info }.
function M.cheapUpgrades(specKeys, verdicts)
	local ctxs = {}
	for _, key in ipairs(specKeys) do
		ctxs[#ctxs + 1] = { class = "DRUID", level = 22, spec = { key = key, name = key } }
	end
	local cu = { evaluations = 0 }
	function cu:WatchedContexts()
		return ctxs
	end
	function cu:WatchedInfo(link)
		local id = tonumber(link:match("item:(%d+)"))
		local out = {}
		for _, ctx in ipairs(ctxs) do
			local info = verdicts[id] and verdicts[id][ctx.spec.key]
			if info then
				out[#out + 1] = { ctx = ctx, info = info }
			end
		end
		return out
	end
	function cu:Evaluate()
		self.evaluations = self.evaluations + 1
	end
	_G.CheapUpgrades = cu
	return cu
end

function M.journal(db, levels)
	_G.ForeverDungeonJournal_NS = { DB = db, BOSS_LEVELS = levels, RAIDS = {} }
	return _G.ForeverDungeonJournal_NS
end

-- chances: what Data/DropChances.lua would set (nil = the file is missing).
function M.loadAddon(chances)
	local ns = {}
	ns.DropChances = chances
	for _, file in ipairs({ "Logic.lua", "Adapter.lua", "Core.lua" }) do
		assert(loadfile(file))("DungeonUpgrades", ns)
	end
	return ns
end

-- Runs n frames of every OnUpdate script (the loader's driver), 16 ms apart.
function M.update(n)
	for _ = 1, n or 1 do
		M.clock = M.clock + 16
		for _, f in ipairs(M.frames) do
			if f._OnUpdate then
				f._OnUpdate(f, 0.016)
			end
		end
	end
end

function M.fire(event, ...)
	for _, f in ipairs(M.frames) do
		if f._events[event] and f._OnEvent then
			f._OnEvent(f, event, ...)
		end
	end
end

function M.runTimers()
	local list = M.timers
	M.timers = {}
	for _, fn in ipairs(list) do
		fn()
	end
end

return M
