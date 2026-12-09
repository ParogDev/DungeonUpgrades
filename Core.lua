-- Core.lua: SavedVariables, the selftest contract, item loading, refresh triggers, /dup and the addon compartment.
local ADDON, ns = ...

DungeonUpgrades = ns

local Logic, A = ns.Logic, ns.Adapter

ns.VERSION = "0.1.0"
local REFRESH_DELAY = 0.3 -- seconds: item loads and gear changes come in bursts

local selftest = {}
ns.selftest = selftest
ns.widen = 0 -- the slider; kept for the session only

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

-- ---------------------------------------------------------------------------------------------------------
-- Items load asynchronously: a verdict is nil until the client has the item, and each item is asked for once.
-- ---------------------------------------------------------------------------------------------------------
local requested = {}
ns.requested = requested

local function linkOf(id)
	local ok, _, link = pcall(C_Item.GetItemInfo, id)
	if ok and type(link) == "string" then
		return link
	end
	if not requested[id] then
		requested[id] = true
		pcall(C_Item.RequestLoadItemDataByID, id)
	end
	return nil
end
ns.linkOf = linkOf

function ns.verdict(id)
	local link = linkOf(id)
	if not link then
		return nil
	end
	return (A.verdicts(link))
end

-- ---------------------------------------------------------------------------------------------------------
-- The model: links, dungeons and the built list. Returns the model (ns.model).
-- ---------------------------------------------------------------------------------------------------------
function ns.compute()
	local m = { links = A.links() }
	ns.model = m
	if m.links.cheapUpgrades or m.links.journal then
		return m
	end
	local dungeons, broken, problems = A.dungeons()
	if not dungeons then
		m.links.journal = broken
		return m
	end
	m.dungeonCount, m.itemCount, m.problems = #dungeons, Logic.countItems(dungeons), problems
	local specs, class = A.specs()
	m.level = UnitLevel("player")
	m.class = class
	m.result = Logic.build({
		level = m.level,
		faction = UnitFactionGroup("player"),
		widen = ns.widen,
		class = class,
		specs = specs,
		dungeons = dungeons,
		verdict = ns.verdict,
	})
	return m
end

local pendingRefresh = false
function ns.refreshSoon()
	if pendingRefresh then
		return
	end
	pendingRefresh = true
	C_Timer.After(REFRESH_DELAY, function()
		pendingRefresh = false
		if ns.UI and ns.UI.IsShown() then
			ns.guard("refresh", ns.UI.Refresh)
		end
	end)
end

-- ---------------------------------------------------------------------------------------------------------
-- selftest (docs/verify-loop.md in the scaffolding repo)
-- ---------------------------------------------------------------------------------------------------------
function selftest.snapshot(phase)
	local okB, buildVersion, buildNumber, _, interface = pcall(GetBuildInfo)
	local m = ns.model
	if not m or phase ~= "login" then
		ns.guard("compute", ns.compute)
		m = ns.model
	end
	m = type(m) == "table" and m or { links = {} }
	local r = m.result
	local specs = {}
	for _, s in ipairs(r and r.specs or {}) do
		specs[#specs + 1] = s.key .. "=" .. s.role
	end
	local requestedCount = 0
	for _ in pairs(requested) do
		requestedCount = requestedCount + 1
	end
	ns.db.selftest = {
		phase = phase,
		version = version(),
		build = okB and (tostring(buildVersion) .. "." .. tostring(buildNumber)) or "GetBuildInfo failed",
		interface = okB and interface or nil,
		project = WOW_PROJECT_ID,
		loadedAt = selftest.loadedAt,
		savedAt = date("%Y-%m-%d %H:%M:%S"),
		-- nil = the link holds; else the sentence naming where it broke
		cheapUpgradesLink = m.links.cheapUpgrades or "ok",
		journalLink = m.links.journal or "ok",
		bossLevelsNote = m.links.bossLevels,
		cheapUpgradesVersion = A.addonVersion("CheapUpgrades"),
		journalVersion = A.addonVersion("ForeverDungeonJournal"),
		dungeons = m.dungeonCount,
		items = m.itemCount,
		problems = m.problems and #m.problems > 0 and m.problems or nil,
		level = m.level,
		class = m.class,
		specs = table.concat(specs, ","),
		widen = ns.widen,
		inReach = r and r.checked,
		shown = r and #r.dungeons,
		upgrades = r and r.upgrades,
		pending = r and r.pending,
		hidden = r and #r.hidden,
		requested = requestedCount,
		evaluateHooked = A.hooked == true,
		lastError = selftest.lastError,
	}
	return ns.db.selftest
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
			("%s: Cheap Upgrades %s, Dungeon Journal %s; %s dungeons, %s items; %s shown, %s upgrades, %s loading"):format(
				s.version,
				s.cheapUpgradesLink,
				s.journalLink,
				tostring(s.dungeons),
				tostring(s.items),
				tostring(s.shown),
				tostring(s.upgrades),
				tostring(s.pending)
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
frame:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
frame:RegisterEvent("ITEM_DATA_LOAD_RESULT")
frame:SetScript("OnEvent", function(_, event, ...)
	if event == "ADDON_LOADED" then
		if ... == ADDON then
			ns.initDB(DungeonUpgradesDB)
		end
	elseif event == "PLAYER_LOGIN" then
		selftest.loadedAt = date("%Y-%m-%d %H:%M:%S")
		ns.guard("hook", A.onEvaluate, ns.refreshSoon)
		ns.guard("snapshot", selftest.snapshot, "login")
	elseif event == "PLAYER_LOGOUT" then
		ns.guard("snapshot", selftest.snapshot, "logout")
	elseif event == "ITEM_DATA_LOAD_RESULT" then
		local id = ...
		if requested[id] then
			ns.refreshSoon()
		end
	else
		ns.refreshSoon()
	end
end)
