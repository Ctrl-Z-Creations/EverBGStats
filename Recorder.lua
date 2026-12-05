-- EverBGStats: records each battleground.
-- Scoreboard numbers are secret during the match and readable once it ends (probe-confirmed),
-- so everything is captured at PVP_MATCH_COMPLETE. Never registers the combat log.
local _, ns = ...
local BGS = ns.BGS

local IsSecret = BGS.IsSecret

local function InBG()
	local ok, _, instanceType = pcall(GetInstanceInfo)
	return ok and instanceType == "pvp"
end

-- Forever's own battleground: probe saw uiMapID 2524. Keep one name for it whatever
-- GetInstanceInfo calls it, so its matches group together.
local UIMAP_NAMES = { [2524] = "Darkspear Islands" }
local function UiMapID()
	if not (C_Map and C_Map.GetBestMapForUnit) then return end
	local ok, id = pcall(C_Map.GetBestMapForUnit, "player")
	if ok and type(id) == "number" and not IsSecret(id) then return id end
end

local function MapInfo()
	local ok, name, _, _, _, _, _, _, instanceID = pcall(GetInstanceInfo)
	if not ok then return end
	local ui = UiMapID()
	if ui and UIMAP_NAMES[ui] then name = UIMAP_NAMES[ui]
	elseif type(name) == "string" and name:lower():find("darkspear") then name = "Darkspear Islands" end
	return name, instanceID, ui
end

local function PlayerInfo()
	local _, class = UnitClass("player")
	local race = UnitRace("player")
	return {
		guid = UnitGUID("player"),
		name = UnitName("player"),
		class = class,
		race = race,
		level = UnitLevel("player"),
		faction = UnitFactionGroup("player"), -- "Alliance" / "Horde"
	}
end

-- Scoreboard faction / winner numbers: 0 = Horde, 1 = Alliance.
local FACTION_NUM = { Horde = 0, Alliance = 1 }

local function IsHealer(dmg, heal)
	return (heal or 0) >= 500 and (heal or 0) >= 1.5 * (dmg or 0)
end

-- ---------- match start ----------
local function StartMatch(queueSec)
	local db = BGS.db
	local map, mapID, uiMapID = MapInfo()
	local p = db.pending
	-- A /reload inside the same match keeps the existing record.
	if p and p.map == map and time() - (p.startAt or 0) < 2 * 3600 then
		-- entering the instance can fire before the "active" queue status; fill in the queue time late
		if (p.queue or 0) == 0 and (queueSec or 0) > 0 then p.queue = queueSec end
		return
	end
	local honor = BGS.Currency(BGS.HONOR_ID)
	local rank = BGS.RankPoints()
	local me = PlayerInfo()
	local okT, tal = pcall(BGS.Talents)
	if okT and tal then me.spec, me.specIcon, me.specRole, me.talents, me.specGroup = tal.spec, tal.icon, tal.role, tal.split, tal.specGroup end
	db.pending = {
		map = map, mapID = mapID, uiMapID = uiMapID,
		startAt = time(),
		queue = queueSec or 0,
		honorStart = honor, rankStart = rank,
		rankCap = (function() local i = BGS.RankInfo() return i and i.capPts end)(),
		rankEvents = {},
		rep = {},
		me = me,
	}
end

-- ---------- queue timing ----------
local lastStatus = {}
local function OnBattlefieldStatus()
	local db = BGS.db
	local ok, maxId = pcall(GetMaxBattlefieldID)
	if not ok or type(maxId) ~= "number" then maxId = 3 end
	for i = 1, maxId do
		local okS, status = pcall(GetBattlefieldStatus, i)
		if okS and status ~= lastStatus[i] then
			if status == "queued" then
				if not db.queues[i] then db.queues[i] = time() end
			elseif status == "active" then
				local q = db.queues[i] and (time() - db.queues[i]) or 0
				if q > 6 * 3600 then q = 0 end
				db.queues[i] = nil
				if InBG() then StartMatch(q) else BGS.queuedForActive = q end
			elseif status == "none" then
				db.queues[i] = nil
			end
			lastStatus[i] = status
		end
	end
end

-- ---------- scoreboard capture ----------
local function ReadScoreboard()
	local okN, num = pcall(GetNumBattlefieldScores)
	if not okN or type(num) ~= "number" or num == 0 then return nil, "no scoreboard" end
	local rows = {}
	for i = 1, num do
		local ok, info = pcall(C_PvP.GetScoreInfo, i)
		if ok and type(info) == "table" then
			if IsSecret(info.killingBlows) or IsSecret(info.healingDone) then return nil, "secret" end
			local row = {
				name = info.name, class = info.classToken, race = info.raceName,
				faction = info.faction, guid = (not IsSecret(info.guid)) and info.guid or nil,
				kb = info.killingBlows or 0, hk = info.honorableKills or 0, deaths = info.deaths or 0,
				dmg = info.damageDone or 0, heal = info.healingDone or 0, honor = info.honorGained or 0,
			}
			if type(info.stats) == "table" then
				row.obj = {}
				for _, st in ipairs(info.stats) do
					if st.pvpStatID and not IsSecret(st.pvpStatValue) then
						row.obj[st.pvpStatID] = st.pvpStatValue
					end
				end
			end
			rows[#rows + 1] = row
		end
	end
	return rows
end

local function ObjectiveNames()
	local names = {}
	local ok, cols = pcall(C_PvP.GetMatchPVPStatColumns)
	if ok and type(cols) == "table" then
		for _, c in ipairs(cols) do
			if c.pvpStatID then names[c.pvpStatID] = c.name end
		end
	end
	return names
end

-- ---------- honor / rank outside battlegrounds, honor lost to the cap ----------
local lastHonor, lastRank
local function SyncCurrencies()
	lastHonor = BGS.Currency(BGS.HONOR_ID) or lastHonor
	lastRank = BGS.RankPoints() or lastRank
end

-- ---------- battleground reputation (v2.1) ----------
-- Rep is matched by faction NAME from the chat line, so new Forever factions
-- (Theramore Expeditionary Force on Darkspear Islands) work without knowing their IDs.
-- Real amounts are recorded as they arrive (some characters get +10%).
local function CopyRep(t)
	local c = {}
	for k, v in pairs(t) do c[k] = v end
	return c
end

local function FormatToPattern(fmt)
	if type(fmt) ~= "string" then return end
	local pat = fmt:gsub("([%(%)%.%[%]%*%+%-%?%^%$])", "%%%1")
	pat = pat:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
	return pat
end

local REP_PATTERNS -- { pattern, sign }
local function RepPatterns()
	if REP_PATTERNS then return REP_PATTERNS end
	REP_PATTERNS = {}
	local seen = {}
	local function add(pat, sign)
		if pat and not seen[pat] then seen[pat] = true; table.insert(REP_PATTERNS, { pat, sign }) end
	end
	-- the game's own (localized) strings first, then English
	add(FormatToPattern(_G.FACTION_STANDING_INCREASED), 1)
	add(FormatToPattern(_G.FACTION_STANDING_DECREASED), -1)
	add("Reputation with (.+) increased by (%d+)", 1)
	add("Reputation with (.+) decreased by (%d+)", -1)
	return REP_PATTERNS
end

function BGS.ParseRep(msg)
	if type(msg) ~= "string" or IsSecret(msg) then return end
	for _, e in ipairs(RepPatterns()) do
		local name, n = msg:match(e[1])
		n = tonumber(n)
		if name and n then
			name = name:gsub("%.$", "")
			return name, n * e[2]
		end
	end
end

-- The last saved match that belongs to this pending/settling record.
local function MatchFor(p)
	local db = BGS.db
	local m = db.lastMatch and db.matches[db.lastMatch]
	if m and p and p.recorded and p.recorded == m.t then return m end
end

local REP_AFTER_LEAVE = 20 -- seconds after leaving that a late payout still counts

local function OnRepChat(_, msg)
	local db = BGS.db
	if not db then return end
	local name, n = BGS.ParseRep(msg)
	if not name then return end
	local p = db.pending
	if not p then
		p = BGS.settling
		if not p or not p.leftAt or time() - p.leftAt > REP_AFTER_LEAVE then return end
	end
	p.rep = p.rep or {}
	p.rep[name] = (p.rep[name] or 0) + n
	-- already captured (WSG / AV pay after the end): keep the saved match in step
	local m = MatchFor(p)
	if m then
		m.rep = m.rep or {}
		m.rep[name] = p.rep[name]
	end
end

-- Find a faction's current standing by name. The ID is cached once found, so the
-- player's reputation headers only need expanding the first time.
-- Old-style returns (name, desc, standingID, barMin, barMax, barValue, ..., isHeader, ..., factionID)
-- turned into the C_Reputation table shape.
local function Legacy(ok, name, _, standing, barMin, barMax, value, _, _, isHeader, _, _, _, _, factionID)
	if not ok or type(name) ~= "string" then return end
	return { name = name, reaction = standing, currentReactionThreshold = barMin, nextReactionThreshold = barMax,
		currentStanding = value, isHeader = isHeader, factionID = factionID }
end

local function ReadFactionByID(id)
	if C_Reputation and C_Reputation.GetFactionDataByID then
		local ok, d = pcall(C_Reputation.GetFactionDataByID, id)
		if ok and type(d) == "table" and d.name then return d end
	end
	if GetFactionInfoByID then return Legacy(pcall(GetFactionInfoByID, id)) end
end

local function ScanFactions(name)
	local nf = (C_Reputation and C_Reputation.GetNumFactions) or GetNumFactions
	local get = C_Reputation and C_Reputation.GetFactionDataByIndex
	if not nf then return end
	local ok, num = pcall(nf)
	if not ok or type(num) ~= "number" then return end
	for i = 1, num do
		local d
		if get then
			local okD, t = pcall(get, i)
			if okD and type(t) == "table" then d = t end
		elseif GetFactionInfo then
			d = Legacy(pcall(GetFactionInfo, i))
		end
		if d and d.name == name and not d.isHeader then return d end
	end
end

local function FindFaction(name)
	local db = BGS.db
	db.repIDs = db.repIDs or {}
	local id = db.repIDs[name]
	if not id and BGS.REP_FACTIONS then
		for _, list in pairs(BGS.REP_FACTIONS) do
			for _, f in ipairs(list) do if f.name == name then id = f.id end end
		end
	end
	if id then
		local d = ReadFactionByID(id)
		if d and d.name == name then return d end
	end
	local d = ScanFactions(name)
	if not d and C_Reputation and C_Reputation.ExpandAllFactionHeaders then
		pcall(C_Reputation.ExpandAllFactionHeaders)
		d = ScanFactions(name)
	end
	if d and d.factionID and not IsSecret(d.factionID) then db.repIDs[name] = d.factionID end
	return d
end

-- Live standing for the character you're on (nil if the faction isn't on its reputation list yet).
function BGS.FindFaction(name)
	if type(name) ~= "string" then return end
	local ok, d = pcall(FindFaction, name)
	if ok and d and not IsSecret(d.reaction) and not IsSecret(d.currentStanding) then return d end
end

function BGS.StandingLabel(reaction)
	if type(reaction) ~= "number" then return end
	local key = "FACTION_STANDING_LABEL" .. reaction
	if GetText then
		local ok, lbl = pcall(GetText, key, UnitSex and UnitSex("player"))
		if ok and type(lbl) == "string" and lbl ~= "" and lbl ~= key then return lbl end
	end
	return _G[key]
end

-- m.repStanding[name] = { id, reaction, label, cur, min, max } (cur/min/max are the
-- standing bar: value and its thresholds), saved for every faction that paid this match.
function BGS.SaveRepStanding(m)
	if not m or not m.rep then return end
	for name in pairs(m.rep) do
		local ok, d = pcall(FindFaction, name)
		if ok and d and not IsSecret(d.reaction) and not IsSecret(d.currentStanding) then
			m.repStanding = m.repStanding or {}
			m.repStanding[name] = {
				id = d.factionID, reaction = d.reaction, label = BGS.StandingLabel(d.reaction),
				cur = d.currentStanding, min = d.currentReactionThreshold, max = d.nextReactionThreshold,
			}
		end
	end
end

-- ---------- battleground factions + quartermaster rewards (v2.2) ----------
-- IDs: classic ones confirmed by the probe; Darkspear Islands ones (2799 / 2798) from Wowhead.
-- Quartermasters: Alliance classic ones from the probe; Darkspear ones from guides (Nov 2026);
-- the classic Horde names haven't been checked on Forever yet.
BGS.REP_FACTIONS = {
	Alliance = {
		{ name = "Silverwing Sentinels", id = 890, map = "Warsong Gulch", qm = "Illiyana Moonblaze", zone = "Ashenvale" },
		{ name = "The League of Arathor", id = 509, map = "Arathi Basin", qm = "Samuel Hawke", zone = "Arathi Highlands" }, -- "The" is part of the name on Forever
		{ name = "Stormpike Guard", id = 730, map = "Alterac Valley", qm = "Thanthaldis Snowgleam", zone = "Alterac Mountains" },
		{ name = "Theramore Expeditionary Force", id = 2799, map = "Darkspear Islands", qm = "Bryanna Embreeze", zone = "Northwatch Hold, The Barrens" },
	},
	Horde = {
		{ name = "Warsong Outriders", id = 889, map = "Warsong Gulch", qm = "Kelm Hargunth", zone = "The Barrens" },
		{ name = "The Defilers", id = 510, map = "Arathi Basin", qm = "Deathmaster Dwire", zone = "Arathi Highlands" },
		{ name = "Frostwolf Clan", id = 729, map = "Alterac Valley", qm = "Jekyll Flandring", zone = "Alterac Mountains" },
		{ name = "Darkspear Raiders", id = 2798, map = "Darkspear Islands", qm = "Creeg Bothunk", zone = "Merchant Coast, The Barrens" },
	},
}

-- Built-in battleground rewards from quartermaster scans (EverRepProbe 2026-11-26; Theramore from an EverBGStats scan 2026-12-03).
-- Used until you open that quartermaster yourself; your own scan (db.repRewards) replaces it.
-- { id, name, icon, quality, price (copper), standing, required level }
BGS.REP_REWARDS_BUILTIN = {
	["Silverwing Sentinels"] = { npc = "Illiyana Moonblaze", zone = "Ashenvale", sub = "Silverwing Grove", at = 1795736765, items = {
		{ 21568, "Rune of Duty", 134415, 3, 20000, 5, 20 },
		{ 21567, "Rune of Duty", 134415, 3, 40000, 5, 40 },
		{ 21566, "Rune of Perfection", 134418, 3, 20000, 5, 20 },
		{ 21565, "Rune of Perfection", 134418, 3, 40000, 5, 40 },
		{ 17349, "Superior Healing Draught", 134819, 1, 500, 5, 35 },
		{ 17352, "Superior Mana Draught", 134861, 1, 500, 5, 35 },
		{ 19060, "Warsong Gulch Enriched Ration", 133989, 1, 2000, 5, 45 },
		{ 19062, "Warsong Gulch Field Ration", 133951, 1, 1000, 5, 25 },
		{ 19061, "Warsong Gulch Iron Ration", 133950, 1, 1500, 5, 35 },
		{ 19067, "Warsong Gulch Mageweave Bandage", 133690, 1, 1500, 5, 35 },
		{ 19066, "Warsong Gulch Runecloth Bandage", 133682, 1, 2000, 5, 45 },
		{ 19068, "Warsong Gulch Silk Bandage", 133672, 1, 1000, 5, 25 },
		{ 20428, "Caretaker's Cape", 133765, 3, 3650, 6, 18 },
		{ 19533, "Caretaker's Cape", 133765, 3, 10772, 6, 28 },
		{ 19532, "Caretaker's Cape", 133765, 3, 24934, 6, 38 },
		{ 19531, "Caretaker's Cape", 133765, 3, 50242, 6, 48 },
		{ 19530, "Caretaker's Cape", 133765, 3, 85492, 6, 58 },
		{ 20431, "Lorekeeper's Ring", 133370, 3, 20000, 6, 18 },
		{ 19525, "Lorekeeper's Ring", 133370, 3, 20000, 6, 28 },
		{ 19524, "Lorekeeper's Ring", 133370, 3, 45000, 6, 38 },
		{ 19523, "Lorekeeper's Ring", 133370, 3, 60000, 6, 48 },
		{ 19522, "Lorekeeper's Ring", 133370, 3, 75000, 6, 58 },
		{ 17348, "Major Healing Draught", 134818, 1, 1000, 6, 45 },
		{ 17351, "Major Mana Draught", 134860, 1, 1000, 6, 45 },
		{ 20439, "Protector's Band", 133352, 3, 20000, 6, 18 },
		{ 19517, "Protector's Band", 133352, 3, 20000, 6, 28 },
		{ 19515, "Protector's Band", 133352, 3, 45000, 6, 38 },
		{ 19516, "Protector's Band", 133352, 3, 60000, 6, 48 },
		{ 19514, "Protector's Band", 133352, 3, 75000, 6, 58 },
		{ 20444, "Sentinel's Medallion", 133300, 3, 20000, 6, 18 },
		{ 19541, "Sentinel's Medallion", 133300, 3, 20000, 6, 28 },
		{ 19540, "Sentinel's Medallion", 133300, 3, 45000, 6, 38 },
		{ 19539, "Sentinel's Medallion", 133300, 3, 60000, 6, 48 },
		{ 19538, "Sentinel's Medallion", 133300, 3, 75000, 6, 58 },
		{ 20434, "Lorekeeper's Staff", 135165, 3, 15211, 7, 18 },
		{ 19573, "Lorekeeper's Staff", 135165, 3, 44870, 7, 28 },
		{ 19572, "Lorekeeper's Staff", 135165, 3, 103864, 7, 38 },
		{ 19571, "Lorekeeper's Staff", 135165, 3, 209282, 7, 48 },
		{ 19570, "Lorekeeper's Staff", 135165, 3, 356148, 7, 58 },
		{ 20438, "Outrunner's Bow", 135490, 3, 9126, 7, 18 },
		{ 19565, "Outrunner's Bow", 135490, 3, 25663, 7, 28 },
		{ 19564, "Outrunner's Bow", 135490, 3, 59624, 7, 38 },
		{ 19563, "Outrunner's Bow", 135490, 3, 120587, 7, 48 },
		{ 19562, "Outrunner's Bow", 135490, 3, 205958, 7, 58 },
		{ 20440, "Protector's Sword", 135328, 3, 12910, 7, 18 },
		{ 19557, "Protector's Sword", 135328, 3, 36427, 7, 28 },
		{ 19556, "Protector's Sword", 135328, 3, 79498, 7, 38 },
		{ 19555, "Protector's Sword", 135328, 3, 160783, 7, 48 },
		{ 19554, "Protector's Sword", 135328, 3, 274611, 7, 58 },
		{ 20443, "Sentinel's Blade", 135650, 3, 13050, 7, 18 },
		{ 19549, "Sentinel's Blade", 135650, 3, 35372, 7, 28 },
		{ 19548, "Sentinel's Blade", 135650, 3, 81882, 7, 38 },
		{ 19547, "Sentinel's Blade", 135650, 3, 164981, 7, 48 },
		{ 19546, "Sentinel's Blade", 135650, 3, 280715, 7, 58 },
		{ 19581, "Berserker Bracers", 132605, 4, 24727, 8, 40 },
		{ 19580, "Berserker Bracers", 132605, 4, 48175, 8, 50 },
		{ 19578, "Berserker Bracers", 132605, 4, 88497, 8, 60 },
		{ 19597, "Dryad's Wrist Bindings", 132612, 4, 27006, 8, 40 },
		{ 19596, "Dryad's Wrist Bindings", 132612, 4, 52427, 8, 50 },
		{ 19595, "Dryad's Wrist Bindings", 132612, 4, 87549, 8, 60 },
		{ 19590, "Forest Stalker's Bracers", 132611, 4, 30909, 8, 40 },
		{ 19589, "Forest Stalker's Bracers", 132611, 4, 60218, 8, 50 },
		{ 19587, "Forest Stalker's Bracers", 132611, 4, 100919, 8, 60 },
		{ 22748, "Sentinel's Chain Leggings", 134583, 4, 242207, 8, 60 },
		{ 22753, "Sentinel's Lamellar Legguards", 134691, 4, 171358, 8, 60 },
		{ 22749, "Sentinel's Leather Pants", 134637, 4, 211086, 8, 60 },
		{ 22750, "Sentinel's Lizardhide Pants", 134586, 4, 211869, 8, 60 },
		{ 22672, "Sentinel's Plate Legguards", 134696, 4, 166347, 8, 60 },
		{ 22752, "Sentinel's Silk Leggings", 134599, 4, 170748, 8, 60 },
		{ 19584, "Windtalker's Wristguards", 132602, 4, 37090, 8, 40 },
		{ 19583, "Windtalker's Wristguards", 132602, 4, 72262, 8, 50 },
		{ 19582, "Windtalker's Wristguards", 132602, 4, 121103, 8, 60 },
	} },
	["The League of Arathor"] = { npc = "Samuel Hawke", zone = "Arathi Highlands", sub = "Refuge Pointe", at = 1795735561, items = {
		{ 20225, "Highlander's Enriched Ration", 133989, 1, 2000, 5, 45 },
		{ 20226, "Highlander's Field Ration", 133951, 1, 1000, 5, 25 },
		{ 20227, "Highlander's Iron Ration", 133950, 1, 1500, 5, 35 },
		{ 20237, "Highlander's Mageweave Bandage", 133690, 1, 1500, 5, 35 },
		{ 20243, "Highlander's Runecloth Bandage", 133682, 1, 2000, 5, 45 },
		{ 20244, "Highlander's Silk Bandage", 133672, 1, 1000, 5, 25 },
		{ 17349, "Superior Healing Draught", 134819, 1, 500, 5, 35 },
		{ 17352, "Superior Mana Draught", 134861, 1, 500, 5, 35 },
		{ 21119, "Talisman of Arathor", 133438, 3, 7230, 5, 28 },
		{ 21118, "Talisman of Arathor", 133438, 3, 15230, 5, 38 },
		{ 21117, "Talisman of Arathor", 133438, 3, 28230, 5, 48 },
		{ 20071, "Talisman of Arathor", 133438, 3, 41230, 5, 58 },
		{ 20090, "Highlander's Chain Girdle", 132509, 3, 9373, 6, 28 },
		{ 20089, "Highlander's Chain Girdle", 132509, 3, 26040, 6, 40 },
		{ 20088, "Highlander's Chain Girdle", 132509, 3, 52478, 6, 48 },
		{ 20043, "Highlander's Chain Girdle", 132509, 3, 88066, 6, 58 },
		{ 20099, "Highlander's Cloth Girdle", 132506, 3, 7207, 6, 28 },
		{ 20098, "Highlander's Cloth Girdle", 132506, 3, 16684, 6, 38 },
		{ 20097, "Highlander's Cloth Girdle", 132506, 3, 33619, 6, 48 },
		{ 20047, "Highlander's Cloth Girdle", 132506, 3, 59557, 6, 58 },
		{ 20108, "Highlander's Lamellar Girdle", 132503, 3, 10375, 6, 28 },
		{ 20107, "Highlander's Lamellar Girdle", 132503, 3, 16008, 6, 40 },
		{ 20106, "Highlander's Lamellar Girdle", 132503, 3, 34732, 6, 48 },
		{ 20042, "Highlander's Lamellar Girdle", 132503, 3, 56972, 6, 58 },
		{ 20117, "Highlander's Leather Girdle", 132506, 3, 8941, 6, 28 },
		{ 20116, "Highlander's Leather Girdle", 132506, 3, 20699, 6, 38 },
		{ 20115, "Highlander's Leather Girdle", 132506, 3, 41708, 6, 48 },
		{ 20045, "Highlander's Leather Girdle", 132506, 3, 73921, 6, 58 },
		{ 20105, "Highlander's Lizardhide Girdle", 132506, 3, 9207, 6, 28 },
		{ 20104, "Highlander's Lizardhide Girdle", 132506, 3, 21314, 6, 38 },
		{ 20103, "Highlander's Lizardhide Girdle", 132506, 3, 42952, 6, 48 },
		{ 20046, "Highlander's Lizardhide Girdle", 132506, 3, 74180, 6, 58 },
		{ 20126, "Highlander's Plate Girdle", 132503, 3, 10294, 6, 28 },
		{ 20125, "Highlander's Plate Girdle", 132503, 3, 15883, 6, 40 },
		{ 20124, "Highlander's Plate Girdle", 132503, 3, 35376, 6, 48 },
		{ 20041, "Highlander's Plate Girdle", 132503, 3, 56764, 6, 58 },
		{ 17348, "Major Healing Draught", 134818, 1, 1000, 6, 45 },
		{ 17351, "Major Mana Draught", 134860, 1, 1000, 6, 45 },
		{ 20093, "Highlander's Chain Greaves", 132545, 3, 13217, 7, 28 },
		{ 20092, "Highlander's Chain Greaves", 132545, 3, 36875, 7, 40 },
		{ 20091, "Highlander's Chain Greaves", 132545, 3, 74297, 7, 48 },
		{ 20050, "Highlander's Chain Greaves", 132545, 3, 136031, 7, 58 },
		{ 20096, "Highlander's Cloth Boots", 132564, 3, 10692, 7, 28 },
		{ 20095, "Highlander's Cloth Boots", 132564, 3, 24749, 7, 38 },
		{ 20094, "Highlander's Cloth Boots", 132564, 3, 49873, 7, 48 },
		{ 20054, "Highlander's Cloth Boots", 132564, 3, 82910, 7, 58 },
		{ 20111, "Highlander's Lamellar Greaves", 132585, 3, 15810, 7, 28 },
		{ 20110, "Highlander's Lamellar Greaves", 132585, 3, 24287, 7, 40 },
		{ 20109, "Highlander's Lamellar Greaves", 132585, 3, 48938, 7, 48 },
		{ 20049, "Highlander's Lamellar Greaves", 132585, 3, 89975, 7, 58 },
		{ 20114, "Highlander's Leather Boots", 132562, 3, 13264, 7, 28 },
		{ 20113, "Highlander's Leather Boots", 132562, 3, 30705, 7, 38 },
		{ 20112, "Highlander's Leather Boots", 132562, 3, 61868, 7, 48 },
		{ 20052, "Highlander's Leather Boots", 132562, 3, 102849, 7, 58 },
		{ 20102, "Highlander's Lizardhide Boots", 132561, 3, 13661, 7, 28 },
		{ 20101, "Highlander's Lizardhide Boots", 132561, 3, 31628, 7, 38 },
		{ 20100, "Highlander's Lizardhide Boots", 132561, 3, 63732, 7, 48 },
		{ 20053, "Highlander's Lizardhide Boots", 132561, 3, 103238, 7, 58 },
		{ 20129, "Highlander's Plate Greaves", 132585, 3, 15688, 7, 28 },
		{ 20128, "Highlander's Plate Greaves", 132585, 3, 24102, 7, 40 },
		{ 20127, "Highlander's Plate Greaves", 132585, 3, 48558, 7, 48 },
		{ 20048, "Highlander's Plate Greaves", 132585, 3, 89656, 7, 58 },
		{ 20073, "Cloak of the Honor Guard", 133754, 4, 121395, 8, 60 },
		{ 20055, "Highlander's Chain Pauldrons", 135032, 4, 184337, 8, 60 },
		{ 20061, "Highlander's Epaulets", 135055, 4, 128505, 8, 60 },
		{ 20058, "Highlander's Lamellar Spaulders", 135032, 4, 123744, 8, 60 },
		{ 20059, "Highlander's Leather Shoulders", 135055, 4, 159473, 8, 60 },
		{ 20060, "Highlander's Lizardhide Shoulders", 135055, 4, 160061, 8, 60 },
		{ 20057, "Highlander's Plate Spaulders", 135032, 4, 123274, 8, 60 },
		{ 20069, "Ironbark Staff", 135466, 4, 550995, 8, 55 },
		{ 20070, "Sageclaw", 135311, 4, 442362, 8, 55 },
	} },
	["Stormpike Guard"] = { npc = "Thanthaldis Snowgleam", zone = "Alterac Mountains", sub = "The Headland", at = 1795735737, items = {
		{ 19301, "Alterac Manna Biscuit", 133989, 1, 7000, 6, 51 },
		{ 19316, "Ice Threaded Arrow", 135855, 2, 6000, 6, 51 },
		{ 19317, "Ice Threaded Bullet", 135844, 2, 6000, 6, 51 },
		{ 17348, "Major Healing Draught", 134818, 1, 1000, 6, 45 },
		{ 17351, "Major Mana Draught", 134860, 1, 1000, 6, 45 },
		{ 19094, "Stormpike Cloth Girdle", 132493, 3, 47443, 6, 55 },
		{ 19093, "Stormpike Leather Girdle", 132515, 3, 59304, 6, 55 },
		{ 19092, "Stormpike Mail Girdle", 132507, 3, 71165, 6, 55 },
		{ 19091, "Stormpike Plate Girdle", 132524, 3, 47443, 6, 55 },
		{ 19086, "Stormpike Sage's Cloak", 133770, 3, 76045, 6, 55 },
		{ 19098, "Stormpike Sage's Pendant", 133295, 3, 71648, 6, 55 },
		{ 19084, "Stormpike Soldier's Cloak", 133770, 3, 75500, 6, 55 },
		{ 19097, "Stormpike Soldier's Pendant", 133302, 3, 71648, 6, 55 },
		{ 19102, "Crackling Staff", 135157, 3, 398525, 7, 60 },
		{ 19100, "Electrified Dagger", 135651, 3, 316503, 7, 60 },
		{ 19320, "Gnoll Skin Bandolier", 133581, 3, 350000, 7, 55 },
		{ 19319, "Harpy Hide Quiver", 134406, 3, 350000, 7, 55 },
		{ 19045, "Stormpike Battle Standard", 132486, 3, 50000, 7, 0 },
		{ 19104, "Stormstrike Hammer", 133058, 3, 321137, 7, 60 },
		{ 19325, "Don Julio's Band", 133377, 4, 755555, 8, 55 },
		{ 21563, "Don Rodrigo's Band", 133376, 4, 755555, 8, 60 },
		{ 19312, "Lei of the Lifegiver", 133941, 4, 500000, 8, 55 },
		{ 19030, "Stormpike Battle Charger", 132248, 4, 2000000, 8, 60 },
		{ 19321, "The Immovable Object", 135835, 4, 795297, 8, 60 },
		{ 19324, "The Lobotomizer", 135330, 4, 1256618, 8, 55 },
		{ 19323, "The Unstoppable Force", 133050, 4, 1564900, 8, 55 },
		{ 19315, "Therazane's Touch", 133749, 4, 500000, 8, 55 },
		{ 19308, "Tome of Arcane Domination", 133733, 4, 500000, 8, 55 },
		{ 19311, "Tome of Fiery Arcana", 133741, 4, 500000, 8, 55 },
		{ 19309, "Tome of Shadow Force", 133738, 4, 500000, 8, 55 },
		{ 19310, "Tome of the Ice Lord", 133743, 4, 500000, 8, 55 },
	} },
	["Theramore Expeditionary Force"] = { npc = "Bryanna Embreeze", zone = "The Barrens", sub = "Northwatch Hold", at = 1796338020, items = {
		{ 272055, "Darkspear Islands Enriched Ration", 133989, 1, 1900, 5, 45 },
		{ 272053, "Darkspear Islands Field Ration", 133951, 1, 950, 5, 25 },
		{ 272054, "Darkspear Islands Iron Ration", 133950, 1, 1425, 5, 35 },
		{ 272057, "Darkspear Islands Mageweave Bandage", 133690, 1, 1425, 5, 35 },
		{ 272058, "Darkspear Islands Runecloth Bandage", 133682, 1, 1900, 5, 45 },
		{ 272056, "Darkspear Islands Silk Bandage", 133672, 1, 950, 5, 25 },
		{ 271905, "Enriched Seal", 134419, 3, 22332, 5, 33 },
		{ 271903, "Enriched Seal", 134419, 3, 65890, 5, 48 },
		{ 17349, "Superior Healing Draught", 134819, 1, 475, 5, 35 },
		{ 17352, "Superior Mana Draught", 134861, 1, 475, 5, 35 },
		{ 271904, "Volunteer's Lucky Seal", 134421, 3, 22252, 5, 33 },
		{ 271906, "Volunteer's Lucky Seal", 134421, 3, 66601, 5, 48 },
		{ 271922, "Expeditionary's Cape", 133772, 3, 24344, 6, 38 },
		{ 271921, "Expeditionary's Cape", 133772, 3, 49062, 6, 48 },
		{ 271907, "Expeditionary's Cape", 133772, 3, 85609, 6, 58 },
		{ 17348, "Major Healing Draught", 134818, 1, 950, 6, 45 },
		{ 17351, "Major Mana Draught", 134860, 1, 950, 6, 45 },
		{ 271915, "Militant's Band", 133370, 3, 30805, 6, 38 },
		{ 271914, "Militant's Band", 133370, 3, 62066, 6, 48 },
		{ 271913, "Militant's Band", 133370, 3, 105611, 6, 58 },
		{ 271919, "Seal of the Expedition", 133295, 3, 32110, 6, 38 },
		{ 271918, "Seal of the Expedition", 133295, 3, 63007, 6, 48 },
		{ 271917, "Seal of the Expedition", 133295, 3, 107219, 6, 58 },
		{ 271910, "Theramore Signet", 133370, 3, 30223, 6, 38 },
		{ 271909, "Theramore Signet", 133370, 3, 60894, 6, 48 },
		{ 271908, "Theramore Signet", 133370, 3, 114550, 6, 58 },
		{ 271930, "Clever Expeditionary's Spellblade", 135654, 3, 75547, 7, 38 },
		{ 271929, "Clever Expeditionary's Spellblade", 135654, 3, 152200, 7, 48 },
		{ 271928, "Clever Expeditionary's Spellblade", 135654, 3, 286346, 7, 58 },
		{ 271938, "Guerrilla's Jagged Mace", 133042, 3, 79973, 7, 38 },
		{ 271937, "Guerrilla's Jagged Mace", 133042, 3, 161152, 7, 48 },
		{ 271936, "Guerrilla's Jagged Mace", 133042, 3, 274256, 7, 58 },
		{ 271934, "Insurgent's Manifesto", 133738, 3, 30685, 7, 38 },
		{ 271933, "Insurgent's Manifesto", 133738, 3, 61823, 7, 48 },
		{ 271932, "Insurgent's Manifesto", 133738, 3, 105195, 7, 58 },
		{ 271926, "Rebels' Rugged Reaper", 132409, 3, 102886, 7, 38 },
		{ 271925, "Rebels' Rugged Reaper", 132409, 3, 207345, 7, 48 },
		{ 271924, "Rebels' Rugged Reaper", 132409, 3, 352906, 7, 58 },
		{ 271956, "Theramore Epaulets", 135043, 4, 182190, 8, 60 },
		{ 271941, "Theramore Gauntlets", 132963, 4, 86224, 8, 50 },
		{ 271940, "Theramore Gauntlets", 132963, 4, 143991, 8, 60 },
		{ 271949, "Theramore Gloves", 132961, 4, 57455, 8, 50 },
		{ 271948, "Theramore Gloves", 132961, 4, 106053, 8, 60 },
		{ 271951, "Theramore Handguards", 132945, 4, 70838, 8, 50 },
		{ 271950, "Theramore Handguards", 132945, 4, 115072, 8, 60 },
		{ 271946, "Theramore Handwraps", 132956, 4, 49875, 8, 50 },
		{ 271945, "Theramore Handwraps", 132956, 4, 83284, 8, 60 },
		{ 271957, "Theramore Mantle", 135056, 4, 211990, 8, 60 },
		{ 271955, "Theramore Pauldrons", 135037, 4, 151012, 8, 60 },
		{ 272957, "Theramore Shoulderguards", 135045, 4, 184879, 8, 60 },
		{ 271953, "Theramore Shoulderpads", 135033, 4, 119595, 8, 60 },
		{ 271954, "Theramore Shoulders", 135055, 4, 150452, 8, 60 },
		{ 271959, "Theramore Spaulders", 135053, 4, 213528, 8, 60 },
	} },
}

-- Every faction name that counts as a battleground faction: the list above plus any name a match paid.
local function KnownRepNames()
	local known = {}
	for _, list in pairs(BGS.REP_FACTIONS) do
		for _, f in ipairs(list) do if f.name then known[f.name] = true end end
	end
	local ms = BGS.db and BGS.db.matches or {}
	for i = #ms, math.max(1, #ms - 400), -1 do
		if type(ms[i].rep) == "table" then for name in pairs(ms[i].rep) do known[name] = true end end
	end
	return known
end
BGS.KnownRepNames = KnownRepNames

local EN_STANDING = { Hated = 1, Hostile = 2, Unfriendly = 3, Neutral = 4, Friendly = 5, Honored = 6, Revered = 7, Exalted = 8 }
local function ReactionFromLabel(lbl)
	if type(lbl) ~= "string" then return end
	lbl = lbl:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("^%s+", ""):gsub("[%s%.]+$", "")
	for r = 1, 8 do
		if lbl == BGS.StandingLabel(r) or lbl == _G["FACTION_STANDING_LABEL" .. r] or lbl == _G["FACTION_STANDING_LABEL" .. r .. "_FEMALE"] then return r end
	end
	return EN_STANDING[lbl]
end

local REQ_PATTERNS
local function MatchRequirement(line)
	if not REQ_PATTERNS then
		REQ_PATTERNS = {}
		local loc = FormatToPattern(_G.ITEM_REQ_REPUTATION) -- "Requires %s - %s"
		if loc then REQ_PATTERNS[#REQ_PATTERNS + 1] = loc end
		REQ_PATTERNS[#REQ_PATTERNS + 1] = "Requires (.+) %- (.+)"
	end
	if type(line) ~= "string" or IsSecret(line) then return end
	for _, pat in ipairs(REQ_PATTERNS) do
		local fac, lbl = line:match(pat)
		if fac then return fac, lbl end
	end
end

local scanTip
local function MerchantLines(i)
	local out = {}
	if C_TooltipInfo and C_TooltipInfo.GetMerchantItem then
		local ok, data = pcall(C_TooltipInfo.GetMerchantItem, i)
		if ok and type(data) == "table" and type(data.lines) == "table" then
			for _, l in ipairs(data.lines) do
				if type(l) == "table" and type(l.leftText) == "string" and not IsSecret(l.leftText) then out[#out + 1] = l.leftText end
			end
			if #out > 0 then return out end
		end
	end
	-- fallback: our own hidden tooltip
	if not scanTip then
		local ok, tip = pcall(CreateFrame, "GameTooltip", "EverBGStatsScanTip", UIParent, "GameTooltipTemplate")
		if not ok or not tip then return out end
		scanTip = tip
	end
	scanTip:SetOwner(UIParent, "ANCHOR_NONE")
	scanTip:ClearLines()
	if pcall(scanTip.SetMerchantItem, scanTip, i) then
		for k = 1, scanTip:NumLines() do
			local fs = _G["EverBGStatsScanTipTextLeft" .. k]
			local t = fs and fs:GetText()
			if type(t) == "string" and not IsSecret(t) then out[#out + 1] = t end
		end
	end
	scanTip:Hide()
	return out
end

local function MerchantItem(i)
	local name, icon, price
	if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
		local ok, t = pcall(C_MerchantFrame.GetItemInfo, i)
		if ok and type(t) == "table" then name, icon, price = t.name, t.texture, t.price end
	end
	if not name and GetMerchantItemInfo then
		local ok, n, tx, pr = pcall(GetMerchantItemInfo, i)
		if ok then name, icon, price = n, tx, pr end
	end
	local okL, link = pcall(GetMerchantItemLink, i)
	if not okL or type(link) ~= "string" then return end
	local id = tonumber((link:match("item:(%d+)")))
	if not id or type(name) ~= "string" then return end
	local q
	if C_Item and C_Item.GetItemQualityByID then
		local ok, qq = pcall(C_Item.GetItemQualityByID, id)
		if ok and type(qq) == "number" then q = qq end
	end
	local costs = {}
	local okC, nc = pcall(GetMerchantItemCostInfo, i)
	if okC and type(nc) == "number" then
		for k = 1, nc do
			local ok, tex, value, _, cname = pcall(GetMerchantItemCostItem, i, k)
			if ok and value then costs[#costs + 1] = { icon = tex, n = value, name = cname } end
		end
	end
	return { id = id, name = name, icon = icon, q = q, price = (type(price) == "number" and price > 0) and price or nil, costs = costs }
end

-- db.repRewards[faction] = { npc, zone, at, items = { [itemID] = { id, name, icon, q, price, costs, reaction } } }
-- Runs when any merchant opens; only battleground factions' "Requires <Faction> - <Standing>" items are kept.
function BGS.ScanQuartermaster(announce)
	local db = BGS.db
	if not db or (InCombatLockdown and InCombatLockdown()) then return 0 end
	local okN, num = pcall(GetMerchantNumItems)
	if not okN or type(num) ~= "number" or num == 0 then return 0 end
	local known = KnownRepNames()
	local npc = UnitName("npc")
	local zone = GetZoneText and GetZoneText()
	local found, facs = 0, {}
	for i = 1, num do
		local it = MerchantItem(i)
		if it then
			local lines = MerchantLines(i)
			for _, line in ipairs(lines) do
				local lv = type(line) == "string" and tonumber((line:match("Requires Level (%d+)")))
				if lv then it.lvl = lv end
			end
			for _, line in ipairs(lines) do
				local fac, lbl = MatchRequirement(line)
				if fac then
					local r = known[fac] and ReactionFromLabel(lbl)
					if r then
						db.repRewards = db.repRewards or {}
						local fr = db.repRewards[fac] or { items = {} }
						db.repRewards[fac] = fr
						fr.npc, fr.zone, fr.at = npc, zone, time()
						it.reaction = r
						fr.items[it.id] = it
						found = found + 1
						facs[fac] = true
					end
					break
				end
			end
		end
	end
	if announce and found > 0 then
		local names = {}
		for f in pairs(facs) do names[#names + 1] = f end
		BGS.Print(string.format("saved %d %s rewards from %s - see Honor, Rank & Rep > Reputation.", found, table.concat(names, " / "), npc or "this vendor"))
		if BGS.Refresh then BGS.Refresh() end
	end
	return found
end

BGS.On("MERCHANT_SHOW", function()
	if not BGS.db then return end
	pcall(BGS.ScanQuartermaster, false)
	-- item and tooltip data can arrive a moment later: scan again and report
	C_Timer.After(1.5, function() pcall(BGS.ScanQuartermaster, true) end)
end)

local captured = false
local function Capture(winner, duration, attempt)
	local db = BGS.db
	local p = db.pending
	if not p or captured then return end
	attempt = attempt or 1
	local rows, why = ReadScoreboard()
	if not rows then
		if attempt < 8 then
			pcall(RequestBattlefieldScoreData)
			C_Timer.After(1, function() Capture(winner, duration, attempt + 1) end)
		elseif BGS.debug then
			BGS.Print("couldn't read scoreboard: " .. tostring(why))
		end
		return
	end

	-- find my row: GUID first, then name
	local me = p.me or PlayerInfo()
	local myRow
	for _, r in ipairs(rows) do
		if me.guid and r.guid == me.guid then myRow = r break end
	end
	if not myRow and me.name then
		for _, r in ipairs(rows) do
			if r.name == me.name or (r.name and r.name:find(me.name, 1, true) == 1) then myRow = r break end
		end
	end
	if not myRow then
		if attempt < 8 then C_Timer.After(1, function() Capture(winner, duration, attempt + 1) end) end
		return
	end
	captured = true

	if winner == nil then
		local ok, w = pcall(GetBattlefieldWinner)
		if ok and not IsSecret(w) then winner = w end
	end
	if not duration or IsSecret(duration) then
		local ok, d = pcall(C_PvP.GetActiveMatchDuration)
		duration = (ok and not IsSecret(d)) and d or (time() - p.startAt)
	end
	local myFaction = myRow.faction or FACTION_NUM[me.faction]
	local result = "L"
	if winner == myFaction then result = "W" elseif winner == 255 or winner == 2 then result = "D" end

	-- team-relative bests and comps
	local best = { kb = 0, dmg = 0, heal = 0 }
	local team, enemy = {}, {}
	local teamHealers, enemyHealers = 0, 0
	for _, r in ipairs(rows) do
		r.healer = IsHealer(r.dmg, r.heal) or nil
		if r.faction == myFaction then
			best.kb, best.dmg, best.heal = math.max(best.kb, r.kb), math.max(best.dmg, r.dmg), math.max(best.heal, r.heal)
			team[r.class or "?"] = (team[r.class or "?"] or 0) + 1
			if r.healer then teamHealers = teamHealers + 1 end
		else
			enemy[r.class or "?"] = (enemy[r.class or "?"] or 0) + 1
			if r.healer then enemyHealers = enemyHealers + 1 end
		end
	end

	local rankNow = BGS.RankPoints()
	local honorNow = BGS.Currency(BGS.HONOR_ID)
	local m = {
		t = time(), week = BGS.WeekStart(), seasonWeek = BGS.SeasonWeek(), season = BGS.db.season and BGS.db.season.num,
		map = p.map, mapID = p.mapID, uiMapID = p.uiMapID,
		char = me.guid or me.name, name = myRow.name or me.name, class = me.class, race = me.race,
		level = UnitLevel("player") or me.level, faction = me.faction,
		result = result, winner = winner,
		duration = duration, inBG = time() - p.startAt, queue = p.queue or 0,
		kb = myRow.kb, hk = myRow.hk, deaths = myRow.deaths, dmg = myRow.dmg, heal = myRow.heal,
		honor = myRow.honor, obj = myRow.obj,
		rankPts = (rankNow and p.rankStart) and math.max(0, rankNow - p.rankStart) or 0,
		rankStart = p.rankStart, rankCap = p.rankCap,
		capped = (p.rankCap and rankNow and rankNow >= p.rankCap) or nil, -- hit the weekly cap: points may have been held back
		rankEvents = p.rankEvents,
		rankChat = p.rankChat, rankBonus = BGS.SplitRankBonus(p.rankChat),
		rep = (p.rep and next(p.rep)) and CopyRep(p.rep) or nil,
		honorStart = p.honorStart,
		role = me.specRole or (myRow.healer and "HEALER" or "DAMAGER"), -- your talents first, numbers as fallback
		spec = me.spec, specIcon = me.specIcon, talents = me.talents, specGroup = me.specGroup,
		topKB = myRow.kb > 0 and myRow.kb >= best.kb or nil,
		topDmg = myRow.dmg > 0 and myRow.dmg >= best.dmg or nil,
		topHeal = myRow.heal > 0 and myRow.heal >= best.heal or nil,
		team = team, enemy = enemy, teamHealers = teamHealers, enemyHealers = enemyHealers,
		objNames = ObjectiveNames(),
		players = rows,
	}
	m.mates = BGS.MatesFrom(m)
	p.recorded = m.t
	SyncCurrencies()
	table.insert(db.matches, m)
	db.lastMatch = #db.matches
	BGS.Trim()
	if BGS.OnMatchRecorded then BGS.OnMatchRecorded(m) end
	if db.chatSummary then BGS.PrintSummary(m) end
	-- standing right after the match (refreshed again once you leave and late gains settle)
	C_Timer.After(2, function() BGS.SaveRepStanding(m) end)
end

function BGS.PrintSummary(m)
	local res = m.result == "W" and "|cff40ff40Win|r" or (m.result == "D" and "Draw" or "|cffff5050Loss|r")
	local week = BGS.Stats.Summary(BGS.Stats.Filter(BGS.db.matches, { week = m.week }))
	local main = m.role == "HEALER"
		and (BGS.Num(m.heal) .. " healing")
		or (BGS.Num(m.dmg) .. " damage")
	BGS.Print(string.format("%s in %s - %d KB, %d HK, %d deaths, %s, +%s honor. Week: %d-%d",
		res, m.map or "?", m.kb, m.hk, m.deaths, main, BGS.Num(m.honor), week.wins, week.losses))
end

-- After leaving, currencies have settled: refresh rank points (and honor) for the last match.
local function SettleLastMatch(final)
	local db = BGS.db
	local m = db.lastMatch and db.matches[db.lastMatch]
	local p = BGS.settling
	-- only touch the match this pending record belongs to (not one you left early)
	if m and p and p.recorded == m.t and time() - m.t <= 300 then
		local rankNow = BGS.RankPoints()
		if rankNow and p.rankStart then
			local d = rankNow - p.rankStart
			if d > (m.rankPts or 0) then m.rankPts = d end
			if p.rankCap and rankNow >= p.rankCap then m.capped = true end
		end
		m.rankEvents = p.rankEvents
		m.rankChat = p.rankChat
		m.rankBonus = BGS.SplitRankBonus(p.rankChat)
	end
	if not final then return end
	if m and p and p.recorded == m.t then pcall(BGS.SaveRepStanding, m) end
	BGS.settling = nil
	SyncCurrencies()
	if BGS.Refresh then BGS.Refresh() end
end

-- ---------- rank point timeline: when each gain lands and what just happened ----------
-- Tags from the last few seconds (honorable kill, your flag cap/return, base assault, match end)
-- let the Rank Points Lab work out what grants points.
local recentTags = {}
local function Tag(tag)
	table.insert(recentTags, { t = GetTime(), tag = tag })
	if #recentTags > 30 then table.remove(recentTags, 1) end
end
BGS.RankTag = Tag
local function TagsWithin(sec)
	local now, out, seen = GetTime(), {}, {}
	for i = #recentTags, 1, -1 do
		local e = recentTags[i]
		if now - e.t > sec then break end
		if not seen[e.tag] then seen[e.tag] = true; out[#out + 1] = e.tag end
	end
	return #out > 0 and table.concat(out, ",") or nil
end

local function OnRankGain(amount)
	local db = BGS.db
	local p = db.pending or BGS.settling
	local ev = { t = time(), amt = amount, tags = TagsWithin(5) }
	if p then
		ev.rel = time() - (p.startAt or time())
		ev.after = BGS.settling and not db.pending or nil -- arrived after you left
		p.rankEvents = p.rankEvents or {}
		table.insert(p.rankEvents, ev)
	else
		db.rankLog = db.rankLog or {}
		table.insert(db.rankLog, ev)
		if #db.rankLog > 200 then table.remove(db.rankLog, 1) end
	end
end

local function TrackCurrencies()
	local h, hMax = BGS.Currency(BGS.HONOR_ID)
	local r = BGS.RankPoints()
	local inBG = BGS.db.pending ~= nil or BGS.settling ~= nil
	local w = BGS.WeekData(BGS.WeekStart())
	if h and lastHonor and h > lastHonor and not inBG then w.otherHonor = (w.otherHonor or 0) + (h - lastHonor) end
	if r and lastRank and r > lastRank and not inBG then w.otherRank = (w.otherRank or 0) + (r - lastRank) end
	if r and lastRank and r > lastRank then OnRankGain(r - lastRank) end
	if h then lastHonor = h; BGS.honorMax = hMax end
	if r then lastRank = r end
end

local function OnHonorChat(_, msg)
	if type(msg) ~= "string" or IsSecret(msg) then return end
	Tag("hk")
	local n = tonumber(msg:match("(%d+)%s+[Hh]onor"))
	if not n then return end
	local h, hMax = BGS.Currency(BGS.HONOR_ID)
	-- If we were already at the cap, this honor is wasted.
	if h and hMax and hMax > 0 and lastHonor and lastHonor >= hMax then
		local w = BGS.WeekData(BGS.WeekStart())
		w.lostToCap = (w.lostToCap or 0) + n
	end
end

-- ---------- instance transitions ----------
local wasInBG = false
local function OnWorld()
	local now = InBG()
	if now and not wasInBG then
		captured = false
		StartMatch(BGS.queuedForActive)
		BGS.queuedForActive = nil
	elseif wasInBG and not now then
		local p = BGS.db.pending
		if p and not captured then
			-- left before the end: count it, don't record stats
			local w = BGS.WeekData(BGS.WeekStart())
			w.left = (w.left or 0) + 1
		end
		if p then p.leftAt = time() end
		BGS.settling = p
		BGS.db.pending = nil
		-- end-of-match rank points can land a little after you leave: check twice
		C_Timer.After(10, function() SettleLastMatch(false) end)
		C_Timer.After(30, function() SettleLastMatch(true) end)
	end
	wasInBG = now
end

-- Keep full 20-player scoreboards only for the most recent matches; older ones keep
-- everything the stats use (your numbers, result, map, team comps, "led your team").
BGS.KEEP_SCOREBOARDS = 200
-- Matches that hold a personal best keep their scoreboard forever (so the Personal Best cards can open them).
local RECORD_FIELDS = {
	{ "kb" }, { "hk" }, { "honor" }, { "dmg" }, { "heal" }, { "rankPts" },
	{ function(m) return m.obj and m.obj[42] end }, { function(m) return m.obj and m.obj[44] end },
	{ "duration", true, function(m) return m.result == "W" end }, -- fastest win
	{ "duration" },                                                 -- longest match
}

local function PinnedRecords(list)
	local pinned = {}
	local byChar = { all = list }
	for _, m in ipairs(list) do
		local k = m.char or "?"
		byChar[k] = byChar[k] or {}
		table.insert(byChar[k], m)
	end
	for _, group in pairs(byChar) do
		for _, def in ipairs(RECORD_FIELDS) do
			local v, m = BGS.Stats.Record(group, def[1], def[2], def[3])
			if m and v and (def[2] or v > 0) then pinned[m] = true end
		end
		-- every battleground objective (flags, bases, towers, graveyards...)
		for _, o in ipairs(BGS.Stats.Objectives(group)) do
			if o.bestM and o.best and o.best > 0 then pinned[o.bestM] = true end
		end
	end
	return pinned
end

-- Teammates' names (your side, not you): tiny, and lets "best duo"-style stats work on full history.
function BGS.MatesFrom(m)
	if not m.players then return m.mates end
	local myFaction = (m.faction == "Horde") and 0 or 1
	local mates = {}
	for _, r in ipairs(m.players) do
		if r.faction == myFaction and r.name ~= m.name then mates[#mates + 1] = r.name end
	end
	return mates
end

function BGS.Trim()
	local list = BGS.db.matches
	local cutoff = #list - BGS.KEEP_SCOREBOARDS
	if cutoff < 1 then return end
	local pinned = PinnedRecords(list)
	for i = 1, cutoff do
		local m = list[i]
		if m.players and not pinned[m] then
			m.mates = m.mates or BGS.MatesFrom(m)
			m.players = nil
			m.trimmed = true
		end
	end
end

function BGS.RecorderInit()
	local db = BGS.db
	BGS.Trim()
	-- leftover /bgs scan results are only useful for a few days
	if db.scan and time() - (db.scan.at or 0) > 3 * 86400 then db.scan = nil end
	-- stale pending (crash / logged out mid-match long ago)
	if db.pending and time() - (db.pending.startAt or 0) > 2 * 3600 then db.pending = nil end
	lastHonor = BGS.Currency(BGS.HONOR_ID)
	lastRank = BGS.RankPoints()
	wasInBG = false
	OnWorld()
	if not InBG() then db.pending = nil end
end

BGS.On("PLAYER_ENTERING_WORLD", function() if BGS.db then OnWorld() end end)
BGS.On("ZONE_CHANGED_NEW_AREA", function() if BGS.db then OnWorld() end end)
BGS.On("UPDATE_BATTLEFIELD_STATUS", function() if BGS.db then OnBattlefieldStatus() end end)
BGS.On("CURRENCY_DISPLAY_UPDATE", function() if BGS.db then TrackCurrencies() end end)
BGS.On("UPDATE_FACTION", function() if BGS.db then TrackCurrencies() end end)
BGS.On("MAJOR_FACTION_RENOWN_LEVEL_CHANGED", function() if BGS.db then TrackCurrencies() end end)
BGS.On("CHAT_MSG_COMBAT_HONOR_GAIN", function(...) if BGS.db then OnHonorChat(...) end end)

local function OnBGSystem(_, msg)
	if type(msg) ~= "string" or IsSecret(msg) then return end
	local me = UnitName("player")
	if not me or not msg:find(me, 1, true) then return end
	local l = msg:lower()
	if l:find("captured") then Tag("cap")
	elseif l:find("returned") then Tag("return")
	elseif l:find("assault") or l:find("claims") or l:find("taken") then Tag("assault")
	elseif l:find("defend") then Tag("defend") end
end
BGS.On("CHAT_MSG_BG_SYSTEM_ALLIANCE", OnBGSystem)
BGS.On("CHAT_MSG_BG_SYSTEM_HORDE", OnBGSystem)
BGS.On("CHAT_MSG_BG_SYSTEM_NEUTRAL", OnBGSystem)

-- Holiday bonus: the game pays the end-of-match lump as separate chat lines, e.g. on a holiday
-- weekend in Arathi Basin "You gain 100 Rank Points." + "You gain 50 Rank Points." at the same moment.
-- The biggest line in the final burst is the normal payout; anything else in that burst is the bonus.
-- Returns the bonus (nil when there was only one line or no chat at all).
function BGS.SplitRankBonus(lines)
	if type(lines) ~= "table" or #lines < 2 then return nil end
	local lastT = 0
	for _, e in ipairs(lines) do if (e.t or 0) > lastT then lastT = e.t end end
	local sum, max, n = 0, 0, 0
	for _, e in ipairs(lines) do
		if (e.t or 0) >= lastT - 3 and (e.amt or 0) > 0 then
			sum, n = sum + e.amt, n + 1
			if e.amt > max then max = e.amt end
		end
	end
	if n < 2 then return nil end
	local bonus = sum - max
	return bonus > 0 and bonus or nil
end

-- "You gain 25 Rank Points." -> 25 (English wording; other languages just won't split out the bonus)
function BGS.ParseRankGain(msg)
	local n = msg:match("(%d[%d,%.]*)%s+[Rr]ank [Pp]oints?")
	return n and tonumber((n:gsub("[,%.]", ""))) or nil
end

-- Keep the last few chat lines that mention rank points, to learn the game's wording.
local function OnRankChat(_, msg)
	if type(msg) ~= "string" or IsSecret(msg) or not BGS.db then return end
	local l = msg:lower()
	if l:find("rank point") or l:find("renown") then -- e.g. "You gain 25 Rank Points." (not spell "(Rank 1)")
		BGS.db.rankChat = BGS.db.rankChat or {}
		table.insert(BGS.db.rankChat, { t = time(), msg = msg })
		if #BGS.db.rankChat > 40 then table.remove(BGS.db.rankChat, 1) end
		-- during a match (or the settle window after it), keep each gain for the holiday-bonus split
		local p = BGS.db.pending or BGS.settling
		local amt = BGS.ParseRankGain(msg)
		if p and amt then
			p.rankChat = p.rankChat or {}
			table.insert(p.rankChat, { t = time(), amt = amt })
		end
	end
end
BGS.On("CHAT_MSG_COMBAT_FACTION_CHANGE", OnRankChat)
BGS.On("CHAT_MSG_COMBAT_FACTION_CHANGE", OnRepChat)
BGS.On("CHAT_MSG_SYSTEM", OnRankChat)

BGS.On("PVP_MATCH_COMPLETE", function(_, winner, duration)
	Tag("end")
	if not BGS.db or not BGS.db.pending then return end
	if IsSecret(winner) then winner = nil end
	if IsSecret(duration) then duration = nil end
	pcall(RequestBattlefieldScoreData)
	C_Timer.After(1.5, function() Capture(winner, duration) end)
end)

-- Fallback if PVP_MATCH_COMPLETE is missed (e.g. /reload right at the end).
BGS.On("UPDATE_BATTLEFIELD_SCORE", function()
	if not BGS.db or not BGS.db.pending or captured then return end
	local ok, w = pcall(GetBattlefieldWinner)
	if ok and w ~= nil and not IsSecret(w) then
		C_Timer.After(1.5, function() Capture(w, nil) end)
	end
end)
