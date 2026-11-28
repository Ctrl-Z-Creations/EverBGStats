-- EverBGStats: automatic PvP season detection.
-- Rank Points are never spent, so they only go down when a new season resets them.
-- A drop (confirmed by a second read) or a change in the game's season ID starts a new season:
-- the season-week count restarts from the current reset week.
local _, ns = ...
local BGS = ns.BGS

local CONFIRM_DELAY = 30   -- seconds between the two reads that must agree before we call it a reset
local MIN_POINTS = 100     -- ignore tiny drops (e.g. reading 0 before currency data has loaded)

-- GetCurrentArenaSeason() returns 1 in Forever's season 1 (seen in /bgs scan); display season ID as backup.
local function SeasonID()
	if GetCurrentArenaSeason then
		local ok, id = pcall(GetCurrentArenaSeason)
		if ok and type(id) == "number" and not BGS.IsSecret(id) and id > 0 then return id end
	end
	if C_SeasonInfo and C_SeasonInfo.GetCurrentDisplaySeasonID then
		local ok, id = pcall(C_SeasonInfo.GetCurrentDisplaySeasonID)
		if ok and type(id) == "number" and not BGS.IsSecret(id) and id > 0 then return 1000 + id end
	end
end

local function StartNewSeason(reason)
	local s = BGS.db.season
	s.num = (s.num or 1) + 1
	s.anchorWeek = BGS.WeekStart()
	s.startedAt = time()
	s.lastPts = BGS.RankPoints() or 0
	s.id = SeasonID() or s.id
	if s.id and s.id < 1000 then s.num = s.id end
	BGS.db.seasonWeekOffset = 0
	BGS.Print(string.format("new PvP season detected (%s) - season %d, week 1. Rank caps restart from Rank 3.", reason, s.num))
	if BGS.Refresh then BGS.Refresh() end
end

local pendingDrop = false
function BGS.CheckSeason()
	local db = BGS.db
	if not db then return end
	local s = db.season
	local pts = BGS.RankPoints()
	local id = SeasonID()

	-- 1) the game's season ID changed
	if id and s.id and id ~= s.id then
		StartNewSeason("season ID " .. s.id .. " -> " .. id)
		return
	end
	if id and not s.id then
		s.id = id
		if id < 1000 then s.num = id end
	end

	if not pts then return end
	-- 2) rank points dropped: confirm with a second read before acting
	if s.lastPts and s.lastPts >= MIN_POINTS and pts < s.lastPts then
		if not pendingDrop then
			pendingDrop = true
			C_Timer.After(CONFIRM_DELAY, function()
				pendingDrop = false
				local again = BGS.RankPoints()
				if again and again < s.lastPts then
					StartNewSeason(string.format("rank points %s -> %s", BGS.Num(s.lastPts), BGS.Num(again)))
				end
			end)
		end
		return
	end
	if not s.lastPts or pts > s.lastPts then s.lastPts = pts end
end

BGS.On("PLAYER_LOGIN", function()
	local db = BGS.db
	if not db then return end
	if db.season and not db.season.idv2 then db.season.id = nil; db.season.idv2 = true end
	if not db.season then
		-- first run: season 1 started with Forever's launch
		db.season = { num = 1, anchorWeek = BGS.WeekStart(BGS.SEASON_ANCHOR), startedAt = BGS.SEASON_ANCHOR, idv2 = true }
	end
	-- currency data can arrive late after login; check once it has settled
	C_Timer.After(15, BGS.CheckSeason)
end)

BGS.On("UPDATE_FACTION", function()
	if BGS.db and BGS.db.season then BGS.CheckSeason() end
end)
