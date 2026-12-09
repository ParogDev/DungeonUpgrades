-- Adapter.lua: the only file that touches the two foreign addons, Cheap Upgrades (verdicts) and the Dungeon Journal
-- (loot tables). Both are other people's addons: nothing here changes them, every call is pcall'ed, and a shape
-- that moved is reported as the link that broke (ns.Adapter.links), not as an error.
local _, ns = ...

local A = {}
ns.Adapter = A

-- Each check returns nil when the link holds, else a sentence naming where it broke.
function A.cheapUpgradesLink()
	local cu = _G.CheapUpgrades
	if type(cu) ~= "table" then
		return "CheapUpgrades global absent: Cheap Upgrades is not loaded"
	end
	for _, fn in ipairs({ "WatchedContexts", "WatchedInfo" }) do
		if type(cu[fn]) ~= "function" then
			return "CheapUpgrades." .. fn .. " absent: Cheap Upgrades changed its API"
		end
	end
	local ok, list = pcall(cu.WatchedContexts, cu)
	if not ok then
		return "CheapUpgrades:WatchedContexts failed: " .. tostring(list)
	end
	if type(list) ~= "table" or not list[1] then
		return "CheapUpgrades:WatchedContexts empty: Cheap Upgrades has not evaluated your gear yet"
	end
	local spec = list[1].spec
	if type(spec) ~= "table" or type(spec.key) ~= "string" then
		return "CheapUpgrades context has no spec.key: Cheap Upgrades changed its context shape"
	end
	return nil
end

function A.journalLink()
	local fdj = _G.ForeverDungeonJournal_NS
	if type(fdj) ~= "table" then
		return "ForeverDungeonJournal_NS global absent: the Dungeon Journal is not loaded"
	end
	if type(fdj.DB) ~= "table" then
		return "ForeverDungeonJournal_NS.DB absent: the Dungeon Journal changed where it keeps its dungeons"
	end
	if not next(fdj.DB) then
		return "ForeverDungeonJournal_NS.DB empty: the Dungeon Journal has not loaded its data"
	end
	return nil
end

-- nil when BOSS_LEVELS is there (only a note: without it every window falls back to the journal's range).
function A.bossLevelsNote()
	local fdj = _G.ForeverDungeonJournal_NS
	if type(fdj) == "table" and type(fdj.BOSS_LEVELS) ~= "table" then
		return "ForeverDungeonJournal_NS.BOSS_LEVELS absent: windows use the journal's range"
	end
	return nil
end

function A.links()
	return { cheapUpgrades = A.cheapUpgradesLink(), journal = A.journalLink(), bossLevels = A.bossLevelsNote() }
end

-- The journal's dungeons in Logic's shape (Logic.normalize), or nil, problem.
function A.dungeons()
	local broken = A.journalLink()
	if broken then
		return nil, broken
	end
	local fdj = _G.ForeverDungeonJournal_NS
	local ok, list, problems = pcall(ns.Logic.normalize, fdj.DB, fdj.BOSS_LEVELS, fdj.RAIDS)
	if not ok then
		return nil, "reading ForeverDungeonJournal_NS.DB failed: " .. tostring(list)
	end
	return list, nil, problems
end

-- Cheap Upgrades' followed specs: list of { key, name, ctx }, and the class.
function A.specs()
	local cu = _G.CheapUpgrades
	local ok, list = pcall(cu.WatchedContexts, cu)
	local out, class = {}, nil
	if ok and type(list) == "table" then
		for _, ctx in ipairs(list) do
			if type(ctx) == "table" and type(ctx.spec) == "table" and ctx.spec.key then
				out[#out + 1] = { key = ctx.spec.key, name = ctx.spec.name, ctx = ctx }
				class = class or ctx.class
			end
		end
	end
	return out, class
end

-- Verdicts for one item link, per followed spec key: { [key] = { state, pct, reqLevel, slot } }. slot is Cheap
-- Upgrades' slot number (its Scoring.SLOTS: 11/12 rings, 13/14 trinkets, 16/17 the hands).
function A.verdicts(link)
	local cu = _G.CheapUpgrades
	local ok, list = pcall(cu.WatchedInfo, cu, link)
	local out = {}
	if not ok then
		return out, tostring(list)
	end
	for _, e in ipairs(type(list) == "table" and list or {}) do
		local key = e.ctx and e.ctx.spec and e.ctx.spec.key
		local info = e.info
		if key and type(info) == "table" then
			out[key] = {
				state = info.state,
				pct = info.pct,
				reqLevel = info.reqLevel,
				slot = type(info.slot) == "number" and info.slot or nil,
			}
		end
	end
	return out
end

-- Calls fn whenever Cheap Upgrades evaluates again (gear, level, followed specs or weights changed).
-- hooksecurefunc runs after theirs and leaves their function as it was.
function A.onEvaluate(fn)
	local cu = _G.CheapUpgrades
	if A.hooked or type(cu) ~= "table" or type(cu.Evaluate) ~= "function" then
		return false
	end
	hooksecurefunc(cu, "Evaluate", fn)
	A.hooked = true
	return true
end

-- Opens the Dungeon Journal at the boss that drops itemID (its own search jump). Returns whether it did.
function A.openInJournal(itemID)
	local fdj = _G.ForeverDungeonJournal_NS
	if type(fdj) ~= "table" then
		return false
	end
	for _, fn in ipairs({ "OpenItemSource", "JumpToBossDrop" }) do
		if type(fdj[fn]) == "function" then
			local ok, did = pcall(fdj[fn], itemID)
			if ok and did then
				return true
			end
		end
	end
	return false
end

-- Whether the character has finished a quest (its reward is then no longer on offer).
function A.questDone(id)
	if type(C_QuestLog) ~= "table" or type(C_QuestLog.IsQuestFlaggedCompleted) ~= "function" then
		return false
	end
	local ok, done = pcall(C_QuestLog.IsQuestFlaggedCompleted, id)
	return ok and done == true
end

function A.addonVersion(name)
	local ok, v = pcall(C_AddOns.GetAddOnMetadata, name, "Version")
	return ok and v or nil
end
