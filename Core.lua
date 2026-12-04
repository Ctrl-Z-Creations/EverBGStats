-- EverBGStats: core namespace, saved data, shared helpers and static tables.
local ADDON, ns = ...
local BGS = {}
ns.BGS = BGS
_G.EverBGStats = BGS

BGS.ADDON = ADDON
BGS.HONOR_ID = 1792      -- "Honor Points" (probe-confirmed)
BGS.RANKPTS_ID = 3468    -- "Rank Points" currency: exists but stays 0 - real points live on the renown track below
BGS.RANK_FACTION = 2800  -- Major Faction "PvP Rank Points" (renown level = PvP rank; found with /bgs scan)
BGS.WEEK = 7 * 86400
-- Forever launched Nov 4, 2026; season 1 week 1 is the reset week containing launch.
BGS.SEASON_ANCHOR = 1793793600

local DEFAULTS = {
	matches = {},          -- one row per finished match (see Recorder.lua)
	weeks = {},            -- [weekStart] = { otherHonor, otherRank, lostToCap, left }
	pending = nil,         -- in-progress match (survives /reload)
	queues = {},           -- [index] = time() queued
	lastWeekSeen = nil,
	weeklyPopup = true,
	chatSummary = true,
	minimap = { angle = 215, hide = false },
	seasonWeekOffset = 0,  -- manual correction if our season-week guess is off
	point = nil,
}

local function Merge(dst, src)
	for k, v in pairs(src) do
		if dst[k] == nil then
			if type(v) == "table" then dst[k] = {}; Merge(dst[k], v) else dst[k] = v end
		elseif type(v) == "table" and type(dst[k]) == "table" then
			Merge(dst[k], v)
		end
	end
end

-- ---------- data version + migrations ----------
-- Bump DATA_VERSION whenever stored data changes shape, and add MIGRATIONS[n] that upgrades
-- version n-1 data to n. Each runs once per account at login, oldest first.
-- Rules: never rename the addon folder or EverBGStatsDB (players would start empty).
BGS.DATA_VERSION = 1
local MIGRATIONS = {
	-- 1: first versioned format. Everything saved before this was Forever season 1.
	[1] = function(db)
		for _, m in ipairs(db.matches or {}) do
			if m.season == nil then m.season = 1 end
		end
	end,
}

local function Migrate(db)
	local from = db.version or 0
	if from > BGS.DATA_VERSION then
		-- saved by a newer EverBGStats (e.g. the player went back to an older copy): leave it untouched
		BGS.Print("|cffff6060your saved data is from a newer version of EverBGStats - please update the addon.|r")
		return
	end
	for v = from + 1, BGS.DATA_VERSION do
		local fn = MIGRATIONS[v]
		if fn then
			local ok, err = pcall(fn, db)
			if not ok then
				BGS.Print("|cffff6060data upgrade to version " .. v .. " failed: " .. tostring(err) .. "|r")
				return -- stop here; the next login tries again from this step
			end
		end
		db.version = v
	end
end

function BGS.InitDB()
	EverBGStatsDB = EverBGStatsDB or {}
	Merge(EverBGStatsDB, DEFAULTS)
	BGS.db = EverBGStatsDB
	-- settings only the old developer commands could set: clear them so everyone sees the shipped look
	for _, k in ipairs({ "previewFaction", "cardStyle", "bannerStyle", "cornerStyle", "decor", "skin", "scan" }) do
		EverBGStatsDB[k] = nil
	end
	Migrate(EverBGStatsDB)
end

-- ---------- printing / formatting ----------
local PREFIX = "|cffe8b04bEverBGStats|r: "
function BGS.Print(msg) print(PREFIX .. tostring(msg)) end

function BGS.IsSecret(v)
	if not issecretvalue then return false end
	local ok, s = pcall(issecretvalue, v)
	return ok and s or false
end

function BGS.Num(n)
	if n == nil then return "-" end
	n = math.floor(n + 0.5)
	if BreakUpLargeNumbers then
		local ok, s = pcall(BreakUpLargeNumbers, n)
		if ok then return s end
	end
	local s = tostring(n)
	local k
	repeat s, k = s:gsub("^(-?%d+)(%d%d%d)", "%1,%2") until k == 0
	return s
end

function BGS.Pct(x) if not x then return "-" end return string.format("%d%%", math.floor(x * 100 + 0.5)) end

function BGS.Dur(sec)
	if not sec or sec <= 0 then return "-" end
	sec = math.floor(sec + 0.5)
	if sec >= 3600 then return string.format("%dh %02dm", sec / 3600, (sec % 3600) / 60) end
	return string.format("%d:%02d", sec / 60, sec % 60)
end

function BGS.Hours(sec)
	if not sec or sec <= 0 then return "0m" end
	local h, m = math.floor(sec / 3600), math.floor((sec % 3600) / 60)
	if h > 0 then return string.format("%dh %dm", h, m) end
	return string.format("%dm", m)
end

function BGS.Ratio(a, b)
	if not a then return "-" end
	if not b or b == 0 then return string.format("%.2f", a) end
	return string.format("%.2f", a / b)
end

function BGS.ClassColor(token)
	local c = token and RAID_CLASS_COLORS and RAID_CLASS_COLORS[token]
	if c then return c.r, c.g, c.b end
	return 0.8, 0.8, 0.8
end

function BGS.ClassText(token, text)
	local r, g, b = BGS.ClassColor(token)
	return string.format("|cff%02x%02x%02x%s|r", r * 255, g * 255, b * 255, text or token or "?")
end

local CLASS_ICONS = "Interface\\GLUES\\CHARACTERCREATE\\UI-CHARACTERCREATE-CLASSES"
function BGS.SetClassIcon(tex, token)
	local c = token and CLASS_ICON_TCOORDS and CLASS_ICON_TCOORDS[token]
	if c then
		tex:SetTexture(CLASS_ICONS)
		tex:SetTexCoord(c[1], c[2], c[3], c[4])
	else
		tex:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark")
		tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	end
end

function BGS.Short(name)
	-- "Indobarb Stormanvil" -> "Indobarb"
	if not name then return "?" end
	return (name:match("^(%S+)")) or name
end

-- ---------- time ----------
function BGS.SecondsToReset()
	if C_DateAndTime and C_DateAndTime.GetSecondsUntilWeeklyReset then
		local ok, s = pcall(C_DateAndTime.GetSecondsUntilWeeklyReset)
		if ok and type(s) == "number" and not BGS.IsSecret(s) then return s end
	end
end

-- Start of the reset week containing time t (rounded to the hour, so jitter doesn't split weeks).
function BGS.WeekStart(t)
	t = t or time()
	local toReset = BGS.SecondsToReset()
	local nextReset
	if toReset then
		nextReset = math.floor((time() + toReset) / 3600 + 0.5) * 3600
		BGS.db.resetAnchor = nextReset
	else
		nextReset = BGS.db.resetAnchor or (math.floor(time() / BGS.WEEK) + 1) * BGS.WEEK
	end
	local weeks = math.ceil((nextReset - t) / BGS.WEEK)
	if weeks < 1 then weeks = 1 end
	local start = nextReset - weeks * BGS.WEEK
	if t < start then start = start - BGS.WEEK end
	if t >= start + BGS.WEEK then start = start + BGS.WEEK end
	return start
end

-- Live rank data from the game (same calls the PvP window uses). Returns nil if unavailable.
function BGS.RankInfo()
	if not (C_MajorFactions and C_MajorFactions.GetMajorFactionProgressionInfo) then return end
	local ok, p = pcall(C_MajorFactions.GetMajorFactionProgressionInfo, BGS.RANK_FACTION)
	if not ok or type(p) ~= "table" or BGS.IsSecret(p.renownLevel) or p.renownLevel == nil then return end
	local function total(level)
		if C_MajorFactions.GetTotalReputationForRenownLevel then
			local okT, v = pcall(C_MajorFactions.GetTotalReputationForRenownLevel, BGS.RANK_FACTION, level)
			if okT and type(v) == "number" and not BGS.IsSecret(v) then return v end
		end
		if level < 1 then return 0 end
		return BGS.RANKS[level] and BGS.RANKS[level][1] or 0
	end
	local rank = p.renownLevel
	local info = {
		rank = rank,
		maxRank = p.maxLevel or 14,
		inRank = p.renownReputationEarned or 0,
		rankSize = p.renownLevelThreshold or 0,
		capRank = p.currentWeekProgressiveMaxLevel,
		prevCapRank = p.previousWeekProgressiveMaxLevel,
		weekNumber = p.weekNumber, -- 0 = first week of the season
	}
	info.points = total(rank) + info.inRank
	if info.capRank then info.capPts = total(info.capRank) end
	info.maxPts = total(info.maxRank)
	return info
end

-- Total rank points this season (renown track; falls back to the currency).
function BGS.RankPoints()
	local info = BGS.RankInfo()
	if info then return info.points end
	return (BGS.Currency(BGS.RANKPTS_ID))
end

-- ---------- your talents (Classic-style trees in the modern talent system; found with /bgs scan) ----------
-- Spec = the tree with the most points. Healing trees decide the healer role.
BGS.HEAL_TREES = { Restoration = true, Holy = true, Discipline = true }

function BGS.Talents()
	if not (C_ClassTalents and C_ClassTalents.GetActiveConfigID and C_Traits and C_Traits.GetConfigInfo) then return end
	local ok, configID = pcall(C_ClassTalents.GetActiveConfigID)
	if not ok or not configID then return end
	local okC, cfg = pcall(C_Traits.GetConfigInfo, configID)
	local treeID = okC and type(cfg) == "table" and cfg.treeIDs and cfg.treeIDs[1]
	if not treeID then return end
	local okG, groups = pcall(C_Traits.GetGroupDisplayInfoByTreeID, treeID)
	if not okG or type(groups) ~= "table" or #groups == 0 then return end
	local trees, byGroup = {}, {}
	for _, g in ipairs(groups) do
		local t = { name = g.displayName, icon = g.icon, groupID = g.groupID, order = g.orderIndex or 0, points = 0 }
		trees[#trees + 1] = t
		byGroup[g.groupID] = t
	end
	table.sort(trees, function(a, b) return a.order < b.order end)
	-- Count purchased ranks per tree: each talent node lists the tree group it belongs to.
	local okN, nodes = pcall(C_Traits.GetTreeNodes, treeID)
	if okN and type(nodes) == "table" then
		for _, nodeID in ipairs(nodes) do
			local okI, info = pcall(C_Traits.GetNodeInfo, configID, nodeID)
			if okI and type(info) == "table" and (info.ranksPurchased or 0) > 0 then
				for _, gid in ipairs(info.groupIDs or {}) do
					local t = byGroup[gid]
					if t then t.points = t.points + info.ranksPurchased break end
				end
			end
		end
	end
	local top, tie = nil, false
	for _, t in ipairs(trees) do
		if t.points > 0 then
			if not top or t.points > top.points then top, tie = t, false
			elseif t.points == top.points then tie = true end
		end
	end
	local pts = {}
	for i, t in ipairs(trees) do pts[i] = t.points end
	local res = { trees = trees, split = table.concat(pts, "/") }
	if C_SpecializationInfo and C_SpecializationInfo.GetActiveSpecGroup then
		local okS, g = pcall(C_SpecializationInfo.GetActiveSpecGroup)
		if okS then res.specGroup = g end
	end
	if top and not tie then
		res.spec, res.icon = top.name, top.icon
		-- A handful of early points doesn't say much about how you play; trust talents from 5 points up.
		if top.points >= 5 then res.role = BGS.HEAL_TREES[top.name] and "HEALER" or "DAMAGER" end
	end
	return res
end

function BGS.RankReward(level)
	if not (C_MajorFactions and C_MajorFactions.GetRenownRewardsForLevel) then return end
	local ok, list = pcall(C_MajorFactions.GetRenownRewardsForLevel, BGS.RANK_FACTION, level)
	if ok and type(list) == "table" and list[1] then return list[1].description or list[1].name, list[1].icon end
end

function BGS.SeasonWeek(t)
	if not t then
		local info = BGS.RankInfo()
		if info and type(info.weekNumber) == "number" then return info.weekNumber + 1 end
	end
	local ws = BGS.WeekStart(t)
	local anchorWeek = (BGS.db.season and BGS.db.season.anchorWeek) or BGS.WeekStart(BGS.SEASON_ANCHOR)
	local w = math.floor((ws - anchorWeek) / BGS.WEEK + 0.5) + 1 + (BGS.db.seasonWeekOffset or 0)
	if w < 1 then w = 1 end
	return w
end

function BGS.WeekLabel(ws)
	return date("%b %d", ws) .. " - " .. date("%b %d", ws + BGS.WEEK - 86400)
end

-- ---------- currencies ----------
function BGS.Currency(id)
	if not (C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo) then return end
	local ok, info = pcall(C_CurrencyInfo.GetCurrencyInfo, id)
	if not ok or type(info) ~= "table" then return end
	local q, m = info.quantity, info.maxQuantity
	if BGS.IsSecret(q) then return end
	return q or 0, (not BGS.IsSecret(m)) and m or 0
end

-- ---------- PvP rank table (Icy Veins; no API exposes it) ----------
BGS.RANKS = {
	{ 750,   "Private",              "Scout" },
	{ 1650,  "Corporal",             "Grunt" },
	{ 2700,  "Sergeant",             "Sergeant" },
	{ 3900,  "Master Sergeant",      "Senior Sergeant" },
	{ 5250,  "Sergeant Major",       "First Sergeant" },
	{ 6750,  "Knight",               "Stone Guard" },
	{ 8400,  "Knight-Lieutenant",    "Blood Guard" },
	{ 10200, "Knight-Captain",       "Legionnaire" },
	{ 12150, "Knight-Champion",      "Centurion" },
	{ 14250, "Lieutenant Commander", "Champion" },
	{ 16600, "Commander",            "Lieutenant General" },
	{ 19100, "Marshal",              "General" },
	{ 21750, "Field Marshal",        "Warlord" },
	{ 24750, "Grand Marshal",        "High Warlord" },
}
BGS.WEEK_CAP = { 3, 5, 6, 7, 8, 9, 11, 12, 13 } -- week 10+ = 14

function BGS.RankFor(points)
	local r = 0
	for i, row in ipairs(BGS.RANKS) do if points >= row[1] then r = i end end
	return r
end

function BGS.RankName(rank, faction)
	if rank < 1 then return "Civilian" end
	local row = BGS.RANKS[rank]
	return (faction == "Horde") and row[3] or row[2]
end

function BGS.WeekRankCap(seasonWeek)
	local info = BGS.RankInfo()
	if info and info.capRank and info.weekNumber and seasonWeek == info.weekNumber + 1 then return info.capRank end
	return BGS.WEEK_CAP[seasonWeek] or 14
end

-- The weekly cap is on points: the total needed for that week's max rank
-- (in-game: "Cap increase this week: 2700" in week 1 = Rank 3).
function BGS.WeekCapPoints(seasonWeek)
	local info = BGS.RankInfo()
	if info and info.capPts and info.weekNumber and seasonWeek == info.weekNumber + 1 then return info.capPts end
	local r = BGS.WeekRankCap(seasonWeek)
	return r > 0 and BGS.RANKS[r][1] or 0
end

-- ---------- data source ----------
function BGS.Matches()
	return BGS.db.matches
end

function BGS.WeekExtra(ws)
	return BGS.db.weeks[ws] or {}
end

function BGS.WeekData(ws)
	local w = BGS.db.weeks[ws]
	if not w then
		w = { otherHonor = 0, otherRank = 0, lostToCap = 0, left = 0 }
		BGS.db.weeks[ws] = w
	end
	return w
end

-- ---------- events ----------
local frame = CreateFrame("Frame")
BGS.frame = frame
local handlers = {}
function BGS.On(event, fn)
	handlers[event] = handlers[event] or {}
	table.insert(handlers[event], fn)
	pcall(frame.RegisterEvent, frame, event)
end
frame:SetScript("OnEvent", function(_, event, ...)
	for _, fn in ipairs(handlers[event] or {}) do
		local ok, err = pcall(fn, event, ...)
		if not ok and BGS.debug then BGS.Print("|cffff6060" .. event .. ": " .. tostring(err) .. "|r") end
	end
end)

BGS.On("PLAYER_LOGIN", function()
	BGS.InitDB()
	if BGS.RecorderInit then BGS.RecorderInit() end
	if BGS.BuildMinimap then BGS.BuildMinimap() end
	C_Timer.After(6, function() if BGS.CheckWeeklyPopup then BGS.CheckWeeklyPopup() end end)
end)

-- ---------- slash ----------
SLASH_EVERBGSTATS1 = "/bgs"
SLASH_EVERBGSTATS2 = "/everbgstats"
SlashCmdList.EVERBGSTATS = function(msg)
	local cmd, arg = (msg or ""):lower():match("^(%S*)%s*(.-)$")
	if cmd == "" then BGS.Toggle()
	elseif cmd == "week" or cmd == "weekly" then BGS.Show("weekly")
	elseif cmd == "history" then BGS.Show("history")
	elseif cmd == "records" then BGS.Show("records")
	elseif cmd == "honor" or cmd == "rank" then BGS.Show("honor")
	elseif cmd == "popup" then
		BGS.db.weeklyPopup = not BGS.db.weeklyPopup
		BGS.Print("weekly report popup " .. (BGS.db.weeklyPopup and "on" or "off"))
	elseif cmd == "chat" then
		BGS.db.chatSummary = not BGS.db.chatSummary
		BGS.Print("post-match chat summary " .. (BGS.db.chatSummary and "on" or "off"))
	elseif cmd == "minimap" then
		BGS.db.minimap.hide = not BGS.db.minimap.hide
		if BGS.UpdateMinimap then BGS.UpdateMinimap() end
	elseif cmd == "season" then
		local n = tonumber(arg)
		if n then
			BGS.db.seasonWeekOffset = 0
			BGS.db.seasonWeekOffset = n - BGS.SeasonWeek()
		end
		BGS.Print(string.format("season week %d (weekly rank cap %d). Set with /bgs season N.",
			BGS.SeasonWeek(), BGS.WeekRankCap(BGS.SeasonWeek())))
	elseif cmd == "status" then
		local p = BGS.db.pending
		BGS.Print(string.format("%d matches saved. In progress: %s", #BGS.db.matches,
			p and (p.map or "?") or "none"))
	elseif cmd == "settings" or cmd == "options" or cmd == "config" then
		BGS.Show("settings")
	elseif cmd == "glow" then
		if BGS.GlowCommand then BGS.GlowCommand(arg) end
	elseif cmd == "export" then
		BGS.ShowExport()
	elseif cmd == "reset" then
		BGS.ConfirmReset()
	elseif cmd == "debug" then
		BGS.debug = not BGS.debug
		BGS.Print("debug " .. (BGS.debug and "on" or "off"))
	else
		BGS.Print("/bgs - open | week | history | records | honor | settings | export | reset | popup | chat | minimap | glow on|off | season N | status")
	end
end
