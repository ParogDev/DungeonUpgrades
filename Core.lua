-- Core.lua: SavedVariables, the selftest contract, the sliced item loader, refresh triggers, /dup and the addon
-- compartment.
local ADDON, ns = ...

DungeonUpgrades = ns

local Logic, A = ns.Logic, ns.Adapter

ns.VERSION = "0.2.0"
local BUDGET_MS = 3 -- the most the loader may spend in one frame
local REBUILD_MS = 500 -- while loading, the list is rebuilt (and re-sorted) at most twice a second
local START_DELAY = 5 -- seconds after PLAYER_LOGIN before scoring starts, unless the window opens first
local RESTART_DELAY = 0.5 -- Cheap Upgrades evaluates in bursts (gear swaps, level up)

local selftest = {}
ns.selftest = selftest
ns.filter = "open" -- "open" | "all"; kept for the session only
ns.sort = nil -- nil (first spec's score) | "level" | spec index

local function version()
	local ok, v = pcall(C_AddOns.GetAddOnMetadata, ADDON, "Version")
	if not ok or type(v) ~= "string" or v:find("@", 1, true) then
		return ns.VERSION
	end
	return v
end
ns.version = version

function ns.print(line)
	DEFAULT_CHAT_FRAME:AddMessage("|cffffd100Dungeon Upgrades|r " .. line)
end

function ns.initDB(saved)
	local db = type(saved) == "table" and saved or {}
	db.selftest = db.selftest or {}
	ns.db = db
	DungeonUpgradesDB = db
	return db
end

function ns.guard(where, fn, ...)
	local ok, err = pcall(fn, ...)
	if not ok then
		selftest.lastError = { where = where, error = tostring(err), at = date("%Y-%m-%d %H:%M:%S") }
	end
	return ok, err
end

local function now()
	return debugprofilestop()
end

-- ---------------------------------------------------------------------------------------------------------
-- The journal's dungeons with drop chances, read once.
-- ---------------------------------------------------------------------------------------------------------
local function dungeons()
	if ns.dungeons then
		return ns.dungeons
	end
	local list, broken, problems = A.dungeons()
	if not list then
		return nil, broken
	end
	ns.chanceIndex = Logic.chanceIndex(ns.DropChances)
	ns.chanceStats = Logic.attachChances(list, ns.chanceIndex)
	ns.dungeons, ns.problems = list, problems
	return list
end
ns.loadDungeons = dungeons

-- ---------------------------------------------------------------------------------------------------------
-- Items. A verdict is nil until the loader has scored the item; the loader asks the client for an item only when
-- it reaches it, and scores at most BUDGET_MS of items per frame.
-- ---------------------------------------------------------------------------------------------------------
local verdicts = {}
ns.verdicts = verdicts

function ns.verdict(id)
	return verdicts[id]
end

local function cachedLink(id)
	local ok, _, link = pcall(C_Item.GetItemInfo, id)
	if ok and type(link) == "string" then
		return link
	end
	return nil
end

-- For the tooltip: the link if the client has it (asks for it otherwise).
function ns.linkOf(id)
	local link = cachedLink(id)
	if not link then
		pcall(C_Item.RequestLoadItemDataByID, id)
	end
	return link
end

-- Scored in this run. A restart (Cheap Upgrades evaluated again) scores every item afresh, but the previous
-- verdicts stay shown until each is replaced, so the list does not empty out.
local fresh = {}

local function work(id)
	if fresh[id] then
		return "done"
	end
	local link = cachedLink(id)
	if not link then
		pcall(C_Item.RequestLoadItemDataByID, id)
		return "wait"
	end
	local t0 = now()
	verdicts[id] = A.verdicts(link)
	fresh[id] = true
	local ms = now() - t0
	ns.scoreCalls = (ns.scoreCalls or 0) + 1
	ns.scoreMs = (ns.scoreMs or 0) + ms
	return "done"
end

-- An item the client could not load (failed or timed out) gets verdict false: left out of scores, no longer
-- pending, and counted in the footer. A later run tries it again.
local function failed(id)
	if verdicts[id] == nil then
		verdicts[id] = false
	end
end

function ns.unreadable()
	local n = 0
	for _, v in pairs(verdicts) do
		if v == false then
			n = n + 1
		end
	end
	return n
end

ns.slicer = Logic.Slicer.new({
	clock = now,
	budget = BUDGET_MS,
	work = work,
	maxWaiting = 40,
	waitTimeout = 15000,
	onFail = failed,
})
local driver = CreateFrame("Frame")
ns.driver = driver
local load = { runs = 0 }
ns.load = load

-- ---------------------------------------------------------------------------------------------------------
-- The model: links, dungeons and the built overview. Returns the model (ns.model).
-- ---------------------------------------------------------------------------------------------------------
local questDone
local function input()
	local specs, class = A.specs()
	questDone = {}
	return {
		level = UnitLevel("player"),
		faction = UnitFactionGroup("player"),
		class = class,
		specs = specs,
		dungeons = ns.dungeons,
		verdict = ns.verdict,
		done = function(id)
			local v = questDone[id]
			if v == nil then
				v = A.questDone(id)
				questDone[id] = v
			end
			return v
		end,
		filter = ns.filter,
		sort = ns.sort,
	}
end
ns.input = input

function ns.compute()
	local m = { links = A.links() }
	ns.model = m
	if m.links.cheapUpgrades or m.links.journal then
		return m
	end
	local list, broken = dungeons()
	if not list then
		m.links.journal = broken
		return m
	end
	m.dungeonCount, m.itemCount, m.problems = #list, Logic.countItems(list), ns.problems
	m.noData = ns.chanceIndex == nil
	local t0 = now()
	local inp = input()
	m.level, m.class = inp.level, inp.class
	m.result = Logic.build(inp)
	m.buildMs = now() - t0
	if not load.worstBuildMs or m.buildMs > load.worstBuildMs then
		load.worstBuildMs = m.buildMs
	end
	m.started = load.runs > 0
	m.loading = m.started and not ns.slicer:finished()
	m.done, m.total = ns.slicer:progress()
	return m
end

function ns.detail(d)
	return Logic.detail(d, input())
end

local function redraw()
	if ns.UI and ns.UI.IsShown() then
		ns.guard("refresh", ns.UI.Refresh, ns.model)
	end
end

-- ---------------------------------------------------------------------------------------------------------
-- The driver: one slice per frame, a rebuild at most every REBUILD_MS (on a frame of its own, never with a slice).
-- ---------------------------------------------------------------------------------------------------------
local dirty, lastBuild = false, 0

local function finish()
	driver:SetScript("OnUpdate", nil)
	local s = ns.slicer
	load.loadMs = s.loadMs and math.floor(s.loadMs + 0.5)
	load.worstFrameMs = math.floor(s.worstFrameMs * 100 + 0.5) / 100
	load.slices = s.slices
	load.items = s.total
	load.failed = s.failed
	load.scoreCalls = ns.scoreCalls
	load.scoreMsAvg = ns.scoreCalls and ns.scoreCalls > 0 and math.floor(ns.scoreMs / ns.scoreCalls * 1000) / 1000
		or nil
	ns.guard("compute", ns.compute)
	redraw()
end

local function onUpdate()
	local s = ns.slicer
	if dirty and now() - lastBuild >= REBUILD_MS then
		dirty = false
		lastBuild = now()
		local ok = ns.guard("compute", ns.compute)
		if ok then
			redraw()
		end
		s:note(now() - lastBuild)
		return
	end
	if s:step() > 0 then
		dirty = true
	end
	if s:finished() then
		finish()
	end
end

-- Starts (or restarts) scoring every item. why: "login", "window", "evaluate". Returns whether it started.
function ns.start(why)
	ns.wanted = true
	if A.cheapUpgradesLink() or A.journalLink() then
		return false -- not now: Cheap Upgrades' Evaluate hook restarts it once it has scored your gear
	end
	local list = dungeons()
	if not list then
		return false
	end
	local specs, class = A.specs()
	local ids = Logic.workOrder(list, UnitLevel("player") or 1, Logic.specsOf(specs, class))
	for k in pairs(fresh) do
		fresh[k] = nil
	end
	ns.scoreCalls, ns.scoreMs = 0, 0
	load.runs = load.runs + 1
	load.startedBy = why
	load.budgetMs = BUDGET_MS
	load.worstBuildMs = nil
	ns.slicer:reset(ids)
	dirty, lastBuild = true, 0
	driver:SetScript("OnUpdate", onUpdate)
	if ns.slicer:finished() then
		finish()
	end
	return true
end

-- The window opened: start now unless scoring already ran or runs.
function ns.ensureStarted()
	if load.runs == 0 then
		ns.start("window")
	end
end

local restartPending = false
function ns.restartSoon()
	if restartPending or not ns.wanted then
		return
	end
	restartPending = true
	C_Timer.After(RESTART_DELAY, function()
		restartPending = false
		ns.guard("start", ns.start, "evaluate")
	end)
end

-- ---------------------------------------------------------------------------------------------------------
-- selftest (docs/verify-loop.md in the scaffolding repo)
-- ---------------------------------------------------------------------------------------------------------
function selftest.snapshot(phase)
	local okB, buildVersion, buildNumber, _, interface = pcall(GetBuildInfo)
	ns.guard("compute", ns.compute)
	local m = type(ns.model) == "table" and ns.model or { links = {} }
	local r = m.result
	local specs = {}
	for _, s in ipairs(r and r.specs or {}) do
		specs[#specs + 1] = s.key .. "=" .. s.role
	end
	local cs = ns.chanceStats
	local npcs = 0
	for _ in pairs(ns.DropChances or {}) do
		npcs = npcs + 1
	end
	ns.db.selftest = {
		phase = phase,
		version = version(),
		build = okB and (tostring(buildVersion) .. "." .. tostring(buildNumber)) or "GetBuildInfo failed",
		interface = okB and interface or nil,
		project = WOW_PROJECT_ID,
		loadedAt = selftest.loadedAt,
		savedAt = date("%Y-%m-%d %H:%M:%S"),
		-- "ok" = the link holds; else the sentence naming where it broke
		cheapUpgradesLink = m.links.cheapUpgrades or "ok",
		journalLink = m.links.journal or "ok",
		bossLevelsNote = m.links.bossLevels,
		dropChances = ns.DropChances and ("%d npcs; %d items known, %d estimated; %d bosses without data"):format(
			npcs,
			cs and cs.known or 0,
			cs and cs.estimated or 0,
			cs and cs.bossesWithout or 0
		) or "ns.DropChances absent: Data/DropChances.lua did not load, every chance is an estimate",
		cheapUpgradesVersion = A.addonVersion("CheapUpgrades"),
		journalVersion = A.addonVersion("ForeverDungeonJournal"),
		dungeons = m.dungeonCount,
		items = m.itemCount,
		problems = m.problems and #m.problems > 0 and m.problems or nil,
		level = m.level,
		class = m.class,
		specs = table.concat(specs, ","),
		filter = ns.filter,
		open = r and r.counts.open,
		soon = r and r.counts.soon,
		pending = r and r.pending,
		buildMs = m.buildMs and math.floor(m.buildMs * 100 + 0.5) / 100,
		-- the loader: wall time from start to done, the biggest single frame, frames used, the per-frame budget
		loadMs = load.loadMs,
		worstFrameMs = load.worstFrameMs,
		slices = load.slices,
		budgetMs = load.budgetMs,
		worstBuildMs = load.worstBuildMs and math.floor(load.worstBuildMs * 100 + 0.5) / 100,
		loadItems = load.items,
		loadFailed = load.failed,
		scoreMsAvg = load.scoreMsAvg,
		loadRuns = load.runs,
		startedBy = load.startedBy,
		loading = m.loading,
		evaluateHooked = A.hooked == true,
		lastError = selftest.lastError,
	}
	return ns.db.selftest
end

-- The ranked summary at logout, for reading outside the game. Only when scoring finished at least once.
function ns.saveSummary()
	if load.runs == 0 or not ns.slicer:finished() or not ns.dungeons then
		return
	end
	local inp = input()
	ns.db.summary = {
		version = version(),
		savedAt = date("%Y-%m-%d %H:%M:%S"),
		level = inp.level,
		note = "Score = expected upgrade % per run (per gear slot the best drop's chance x upgrade %); ~ = mostly estimated chances",
		specs = Logic.summary(inp, 5),
	}
end

-- ---------------------------------------------------------------------------------------------------------
-- /dup and the addon compartment
-- ---------------------------------------------------------------------------------------------------------
function ns.toggle()
	if ns.UI then
		ns.guard("toggle", ns.UI.Toggle)
	end
end

SLASH_DUNGEONUPGRADES1 = "/dup"
SLASH_DUNGEONUPGRADES2 = "/dungeonupgrades"
SlashCmdList.DUNGEONUPGRADES = function(msg)
	msg = type(msg) == "string" and msg:lower():match("^%s*(.-)%s*$") or ""
	if msg == "status" then
		local s = selftest.snapshot("command")
		ns.print(
			("%s: Cheap Upgrades %s, Dungeon Journal %s; %s dungeons, %s items; %s open, %s loading; load %s ms, worst frame %s ms"):format(
				s.version,
				s.cheapUpgradesLink,
				s.journalLink,
				tostring(s.dungeons),
				tostring(s.items),
				tostring(s.open),
				tostring(s.pending),
				tostring(s.loadMs),
				tostring(s.worstFrameMs)
			)
		)
	else
		ns.toggle()
	end
end

function DungeonUpgrades_OnAddonCompartmentClick()
	ns.toggle()
end

-- ---------------------------------------------------------------------------------------------------------
-- Wiring
-- ---------------------------------------------------------------------------------------------------------
local frame = CreateFrame("Frame")
ns.frame = frame
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("PLAYER_LOGOUT")
frame:RegisterEvent("PLAYER_LEVEL_UP")
frame:RegisterEvent("ITEM_DATA_LOAD_RESULT")
frame:SetScript("OnEvent", function(_, event, ...)
	if event == "ADDON_LOADED" then
		if ... == ADDON then
			ns.initDB(DungeonUpgradesDB)
		end
	elseif event == "PLAYER_LOGIN" then
		selftest.loadedAt = date("%Y-%m-%d %H:%M:%S")
		ns.guard("hook", A.onEvaluate, ns.restartSoon)
		ns.guard("snapshot", selftest.snapshot, "login")
		C_Timer.After(START_DELAY, function()
			if load.runs == 0 then
				ns.guard("start", ns.start, "login")
			end
		end)
	elseif event == "PLAYER_LOGOUT" then
		ns.guard("summary", ns.saveSummary)
		ns.guard("snapshot", selftest.snapshot, "logout")
	elseif event == "ITEM_DATA_LOAD_RESULT" then
		local id, success = ...
		if ns.slicer:isWaiting(id) then
			if success then
				ns.slicer:wake(id)
			else
				ns.slicer:fail(id)
			end
		end
	elseif event == "PLAYER_LEVEL_UP" then
		-- the windows move; Cheap Upgrades evaluates again too, which restarts scoring
		ns.guard("compute", ns.compute)
		redraw()
	end
end)
