-- EverBGStats: aggregation over saved matches. Pure functions (no UI), so they can be tested outside the game.
local _, ns = ...
local BGS = ns.BGS
local S = {}
BGS.Stats = S

-- filter: { char = guid, class = token, map = name, week = weekStart, since = t }
function S.Filter(list, f)
	if not f then return list end
	local out = {}
	for _, m in ipairs(list) do
		if (not f.char or m.char == f.char)
			and (not f.class or m.class == f.class)
			and (not f.map or m.map == f.map)
			and (not f.week or m.week == f.week)
			and (not f.since or m.t >= f.since) then
			out[#out + 1] = m
		end
	end
	return out
end

local SUM_FIELDS = { "kb", "hk", "deaths", "dmg", "heal", "honor", "rankPts", "duration", "inBG", "queue" }

function S.Summary(list)
	local s = { n = #list, wins = 0, losses = 0, mvp = 0, topKB = 0, topDmg = 0, topHeal = 0, healer = 0 }
	for _, k in ipairs(SUM_FIELDS) do s[k] = 0 end
	for _, m in ipairs(list) do
		if m.result == "W" then s.wins = s.wins + 1 elseif m.result == "L" then s.losses = s.losses + 1 end
		for _, k in ipairs(SUM_FIELDS) do s[k] = s[k] + (m[k] or 0) end
		if m.topKB then s.topKB = s.topKB + 1 end
		if m.topDmg then s.topDmg = s.topDmg + 1 end
		if m.topHeal then s.topHeal = s.topHeal + 1 end
		if m.topKB or m.topDmg or m.topHeal then s.mvp = s.mvp + 1 end
		if m.role == "HEALER" then s.healer = s.healer + 1 end
	end
	s.winRate = s.n > 0 and s.wins / s.n or nil
	s.kdr = s.n > 0 and (s.deaths > 0 and s.kb / s.deaths or s.kb) or nil
	-- honor per hour: in-match (from gates open) and real (queue + whole time inside)
	s.hph = s.duration > 0 and s.honor / (s.duration / 3600) or nil
	local real = s.queue + (s.inBG > 0 and s.inBG or s.duration)
	s.realHph = real > 0 and s.honor / (real / 3600) or nil
	s.rph = s.duration > 0 and s.rankPts / (s.duration / 3600) or nil
	local st = S.Streaks(list)
	s.bestWin, s.bestLoss, s.current = st.bestWin, st.bestLoss, st.current
	s.isHealer = s.n > 0 and s.healer > s.n / 2
	return s
end

-- list may be in any order; streaks are computed chronologically.
function S.Streaks(list)
	local sorted = {}
	for i, m in ipairs(list) do sorted[i] = m end
	table.sort(sorted, function(a, b) return a.t < b.t end)
	local bestWin, bestLoss, run, runType = 0, 0, 0, nil
	for _, m in ipairs(sorted) do
		if m.result == runType then run = run + 1 else run, runType = 1, m.result end
		if runType == "W" and run > bestWin then bestWin = run end
		if runType == "L" and run > bestLoss then bestLoss = run end
	end
	return { bestWin = bestWin, bestLoss = bestLoss, current = runType and { type = runType, n = run } or nil }
end

-- Groups by key function -> sorted array of { key, n, wins, winRate, list }
function S.GroupBy(list, keyFn)
	local groups, order = {}, {}
	for _, m in ipairs(list) do
		local k = keyFn(m)
		if k then
			local g = groups[k]
			if not g then g = { key = k, n = 0, wins = 0, list = {} }; groups[k] = g; order[#order + 1] = g end
			g.n = g.n + 1
			if m.result == "W" then g.wins = g.wins + 1 end
			g.list[#g.list + 1] = m
		end
	end
	for _, g in ipairs(order) do g.winRate = g.wins / g.n end
	table.sort(order, function(a, b) if a.n ~= b.n then return a.n > b.n end return tostring(a.key) < tostring(b.key) end)
	return order
end

function S.MostPlayed(list, keyFn)
	local g = S.GroupBy(list, keyFn)
	return g[1]
end

-- best/worst win rate with a minimum sample size
function S.ByWinRate(list, keyFn, minN, worst)
	local best
	for _, g in ipairs(S.GroupBy(list, keyFn)) do
		if g.n >= (minN or 3) then
			if not best
				or (not worst and (g.winRate > best.winRate or (g.winRate == best.winRate and g.n > best.n)))
				or (worst and (g.winRate < best.winRate or (g.winRate == best.winRate and g.n > best.n))) then
				best = g
			end
		end
	end
	return best
end

-- Single-match record: highest (or lowest with low=true) value of field; returns value, match
function S.Record(list, field, low, pred)
	local bestV, bestM
	for _, m in ipairs(list) do
		local v = type(field) == "function" and field(m) or m[field]
		if v and (not pred or pred(m)) then
			if not bestV or (low and v < bestV) or (not low and v > bestV) then bestV, bestM = v, m end
		end
	end
	return bestV, bestM
end

-- Battleground objectives seen in the list (scoreboard columns like Flag Captures, Bases Assaulted).
-- Returns array of { id, name, map, maps = {name=true}, total, n, best, bestM } sorted by map, then id.
function S.Objectives(list)
	local byId, out = {}, {}
	for _, m in ipairs(list) do
		if m.obj then
			for id, v in pairs(m.obj) do
				if type(v) == "number" then
					local o = byId[id]
					if not o then
						o = { id = id, total = 0, n = 0, maps = {} }
						byId[id] = o; out[#out + 1] = o
					end
					local nm = m.objNames and m.objNames[id]
					if nm and not o.name then o.name = nm end
					if m.map and not o.maps[m.map] then o.maps[m.map] = true; o.map = o.map or m.map end
					o.total, o.n = o.total + v, o.n + 1
					if not o.best or v > o.best or (v == o.best and o.bestM and (m.t or 0) < (o.bestM.t or 0)) then
						o.best, o.bestM = v, m
					end
				end
			end
		end
	end
	for _, o in ipairs(out) do
		o.name = o.name or ("Objective " .. tostring(o.id))
		o.avg = o.n > 0 and o.total / o.n or 0
	end
	table.sort(out, function(a, b)
		if (a.map or "") ~= (b.map or "") then return (a.map or "") < (b.map or "") end
		return a.id < b.id
	end)
	return out
end

-- Sorted list of week starts that have matches (newest first)
function S.Weeks(list)
	local seen, out = {}, {}
	for _, m in ipairs(list) do
		if m.week and not seen[m.week] then seen[m.week] = true; out[#out + 1] = m.week end
	end
	table.sort(out, function(a, b) return a > b end)
	return out
end

-- Change of a value vs last week. good = true when higher is better.
-- Returns dir ("up"/"down"/nil) and whether the change is good.
function S.Trend(cur, prev, higherIsBetter)
	if cur == nil or prev == nil then return nil end
	if math.abs(cur - prev) < 1e-9 then return nil end
	local up = cur > prev
	return up and "up" or "down", (up == higherIsBetter)
end

-- Weekly report for a given week start.
function S.Weekly(list, ws, filter)
	local base = filter and S.Filter(list, filter) or list
	local cur = S.Filter(base, { week = ws })
	local prev = S.Filter(base, { week = ws - BGS.WEEK })
	local r = { week = ws, cur = S.Summary(cur), prev = S.Summary(prev), list = cur }
	local top = S.MostPlayed(cur, function(m) return m.char end)
	if top then
		r.topChar = top
		r.topSummary = S.Summary(top.list)
		local m = top.list[#top.list]
		r.topName, r.topClass = m.name, m.class
	end
	return r
end

-- Rank projection: weeks needed to reach targetRank at the recent weekly pace.
function S.Projection(points, weeklyPace, targetRank, seasonWeek)
	local target = BGS.RANKS[targetRank] and BGS.RANKS[targetRank][1]
	if not target then return nil end
	if points >= target then return 0 end
	if not weeklyPace or weeklyPace <= 0 then return nil end
	-- also respect the weekly rank cap schedule
	local pts, week = points, seasonWeek
	for _ = 1, 52 do
		pts = pts + weeklyPace
		local capPts = BGS.WeekCapPoints(week)
		if pts > capPts then pts = capPts end
		if pts >= target then return week end
		week = week + 1
	end
	return nil
end

-- ---------- Rank Points Lab ----------
-- Works only on matches where the weekly cap couldn't have held points back.
local function mean(t) local s, n = 0, 0 for _, v in ipairs(t) do s = s + v; n = n + 1 end return n > 0 and s / n or nil end
-- Rank Points on Forever are a fixed payout per match: one lump at the end for a win or a loss,
-- plus a bonus on holiday-week battlegrounds (Alterac Valley pays none). Kills, objectives and match
-- length don't change it, so the Lab reports payouts rather than guessing at "factors".
-- Base = what the match paid without the holiday bonus.
local function RankBase(m) return math.max(0, (m.rankPts or 0) - (m.rankBonus or 0)) end
S.RankBase = RankBase

function S.RankAnalysis(list)
	local a = { usable = {}, capped = 0 }
	for _, m in ipairs(list) do
		if m.capped then a.capped = a.capped + 1
		elseif m.rankPts ~= nil and (m.result == "W" or m.result == "L") then a.usable[#a.usable + 1] = m end
	end
	-- Alterac Valley pays no Rank Points: keep it out of the win/loss averages (it still gets its own row)
	local function Paying(m) return m.map ~= "Alterac Valley" end
	local wins, losses, dur, total = {}, {}, 0, 0
	local bonusSum, bonusN, bonusMaps = 0, 0, {}
	for _, m in ipairs(a.usable) do
		if Paying(m) then table.insert(m.result == "W" and wins or losses, RankBase(m)) end
		dur = dur + (m.duration or 0); total = total + m.rankPts
		if (m.rankBonus or 0) > 0 then
			bonusSum, bonusN = bonusSum + m.rankBonus, bonusN + 1
			if m.map then bonusMaps[m.map] = true end
		end
	end
	a.n, a.nWin, a.nLoss = #a.usable, #wins, #losses
	a.winAvg, a.lossAvg = mean(wins), mean(losses)
	a.perHour = dur > 0 and total / (dur / 3600) or nil
	a.winBonus = (a.winAvg and a.lossAvg) and (a.winAvg - a.lossAvg) or nil
	a.holidayN = bonusN
	a.holidayAvg = bonusN > 0 and bonusSum / bonusN or nil
	a.holidayMaps = {}
	for map in pairs(bonusMaps) do a.holidayMaps[#a.holidayMaps + 1] = map end
	table.sort(a.holidayMaps)

	-- by battleground (base payouts; per match / per hour include the holiday bonus = what you really got)
	a.maps = {}
	for _, g in ipairs(S.GroupBy(a.usable, function(m) return m.map end)) do
		local w, l, d, t, bs, bn = {}, {}, 0, 0, 0, 0
		for _, m in ipairs(g.list) do
			table.insert(m.result == "W" and w or l, RankBase(m))
			d = d + (m.duration or 0); t = t + m.rankPts
			if (m.rankBonus or 0) > 0 then bs, bn = bs + m.rankBonus, bn + 1 end
		end
		a.maps[#a.maps + 1] = { map = g.key, n = g.n, winAvg = mean(w), lossAvg = mean(l), nWin = #w, nLoss = #l,
			perHour = d > 0 and t / (d / 3600) or nil, avg = t / g.n,
			holidayN = bn, holidayAvg = bn > 0 and bs / bn or nil }
		if g.key == "Alterac Valley" then a.av = a.maps[#a.maps] end
	end
	table.sort(a.maps, function(x, y) return (x.perHour or 0) > (y.perHour or 0) end)

	-- how points arrive: during the match vs at the end, and the common in-match amounts
	local during, atEnd, amounts = 0, 0, {}
	for _, m in ipairs(a.usable) do
		for _, ev in ipairs(m.rankEvents or {}) do
			local tags = ev.tags or ""
			if ev.after or tags:find("end") then atEnd = atEnd + ev.amt
			else
				during = during + ev.amt
				local key = ev.amt .. "|" .. (tags ~= "" and tags or "none")
				amounts[key] = (amounts[key] or 0) + 1
			end
		end
	end
	a.during, a.atEnd = during, atEnd
	a.amounts = {}
	for key, count in pairs(amounts) do
		local amt, tags = key:match("^(%d+)|(.*)$")
		a.amounts[#a.amounts + 1] = { amt = tonumber(amt), tags = tags, count = count }
	end
	table.sort(a.amounts, function(x, y) return x.count > y.count end)
	return a
end

-- ---------- battleground reputation (v2.2) ----------
-- Only matches recorded since v2.1 carry m.rep. Time = time inside the battleground.
local function RepSeconds(m) return m.inBG or m.duration or 0 end

-- Per faction: { name, total, n (matches that paid it), sec, perMatch, perHour, map (most common), last }
-- sorted by total. Second return: the same entries keyed by name.
function S.Rep(list)
	local by, order = {}, {}
	for _, m in ipairs(list) do
		if type(m.rep) == "table" then
			for name, n in pairs(m.rep) do
				local f = by[name]
				if not f then f = { name = name, total = 0, n = 0, sec = 0, maps = {} }; by[name] = f; order[#order + 1] = f end
				f.total, f.n, f.sec = f.total + n, f.n + 1, f.sec + RepSeconds(m)
				if m.map then f.maps[m.map] = (f.maps[m.map] or 0) + 1 end
				if (m.t or 0) > (f.last or 0) then f.last = m.t end
			end
		end
	end
	for _, f in ipairs(order) do
		f.perMatch = f.n > 0 and f.total / f.n or nil
		f.perHour = f.sec > 0 and f.total / (f.sec / 3600) or nil
		local best, bn
		for map, c in pairs(f.maps) do if not bn or c > bn then best, bn = map, c end end
		f.map = best
	end
	table.sort(order, function(a, b) return a.total > b.total end)
	return order, by
end

-- All battleground rep together: { total, n, sec, perMatch, perHour }
function S.RepTotals(list)
	local t = { total = 0, n = 0, sec = 0 }
	for _, m in ipairs(list) do
		if type(m.rep) == "table" then
			local sum = 0
			for _, n in pairs(m.rep) do sum = sum + n end
			t.total, t.n, t.sec = t.total + sum, t.n + 1, t.sec + RepSeconds(m)
		end
	end
	t.perMatch = t.n > 0 and t.total / t.n or nil
	t.perHour = t.sec > 0 and t.total / (t.sec / 3600) or nil
	return t
end

-- Per battleground: { map, total, n, sec, perMatch, perHour }, best rep per hour first.
function S.RepByMap(list)
	local by, out = {}, {}
	for _, m in ipairs(list) do
		if type(m.rep) == "table" and m.map then
			local e = by[m.map]
			if not e then e = { map = m.map, total = 0, n = 0, sec = 0 }; by[m.map] = e; out[#out + 1] = e end
			for _, n in pairs(m.rep) do e.total = e.total + n end
			e.n, e.sec = e.n + 1, e.sec + RepSeconds(m)
		end
	end
	for _, e in ipairs(out) do
		e.perMatch = e.n > 0 and e.total / e.n or nil
		e.perHour = e.sec > 0 and e.total / (e.sec / 3600) or nil
	end
	table.sort(out, function(a, b) return (a.perHour or 0) > (b.perHour or 0) end)
	return out
end
