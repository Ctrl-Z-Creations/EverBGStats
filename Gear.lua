-- EverBGStats: honor and mark gear (Honor, Rank & Rep > Honor Gear).
-- Item lists and prices come from the optional EverBGStats_Data folder (GPLv2, from Lootwise);
-- opening a PvP vendor scans it and your scan wins (prices change with patches).
-- Mark counts are read live and remembered per character.
local _, ns = ...
local BGS = ns.BGS
local IsSecret = BGS.IsSecret

-- the four marks; a win gives 3 of that battleground's mark and a loss 1 (sister's probe, Dec 2026)
BGS.MARKS = {
	{ key = "WSG", id = 20558, map = "Warsong Gulch" },
	{ key = "AB", id = 20559, map = "Arathi Basin" },
	{ key = "AV", id = 20560, map = "Alterac Valley" },
	{ key = "DI", id = 274895, map = "Darkspear Islands" },
}
BGS.MARK_BY_KEY, BGS.MARK_BY_ID = {}, {}
for _, m in ipairs(BGS.MARKS) do BGS.MARK_BY_KEY[m.key] = m; BGS.MARK_BY_ID[m.id] = m end
BGS.MARK_CAP = 30            -- marks stop at 30 per battleground on Forever (probe: AB stayed at 30)
BGS.MARK_WIN, BGS.MARK_LOSS = 3, 1
BGS.GEAR_SLOTS = { "head", "shoulder", "chest", "hands", "legs", "wrist", "waist", "feet" }
BGS.GEAR_SLOT_NAMES = { head = "Head", shoulder = "Shoulders", chest = "Chest", hands = "Hands", legs = "Legs", wrist = "Wrists", waist = "Waist", feet = "Feet" }
BGS.SEAL_NAMES = { head = "Head", shoulder = "Shoulder", chest = "Chest", hands = "Hands", legs = "Legs", wrist = "Wrist", waist = "Belt", feet = "Feet" }
BGS.SET_SLOTS = { head = true, shoulder = true, chest = true, hands = true, legs = true, feet = true } -- the 6-piece bonus (no wrists, waist)

local function Faction() return (BGS.db and BGS.db.previewFaction) or UnitFactionGroup("player") end

-- ---------- counts ----------
local function Count(id, bank)
	local ok, n
	if C_Item and C_Item.GetItemCount then ok, n = pcall(C_Item.GetItemCount, id, bank) end
	if (not ok or type(n) ~= "number") and GetItemCount then ok, n = pcall(GetItemCount, id, bank) end
	if ok and type(n) == "number" and not IsSecret(n) then return n end
	return 0
end
BGS.ItemCount = Count

function BGS.MarkCount(key)
	local m = BGS.MARK_BY_KEY[key]
	return m and Count(m.id, true) or 0
end

-- remember this character's marks (for later: alts' marks)
function BGS.SnapMarks()
	local db, guid = BGS.db, UnitGUID("player")
	if not db or not guid then return end
	db.marks = db.marks or {}
	local row = { name = UnitName("player"), at = time() }
	for _, m in ipairs(BGS.MARKS) do row[m.key] = Count(m.id, true) end
	db.marks[guid] = row
end

function BGS.Owns(id)
	if Count(id, true) > 0 then return true end
	if IsEquippedItem then local ok, e = pcall(IsEquippedItem, id); if ok and e then return true end end
	return false
end

-- ---------- item info (names and icons load on demand) ----------
function BGS.GearInfo(id)
	local name, link, q, icon, loc
	if C_Item and C_Item.GetItemInfo then
		local ok, n, l, qq, _, _, _, _, _, el, tex = pcall(C_Item.GetItemInfo, id)
		if ok then name, link, q, loc, icon = n, l, qq, el, tex end
	elseif GetItemInfo then
		local ok, n, l, qq, _, _, _, _, _, el, tex = pcall(GetItemInfo, id)
		if ok then name, link, q, loc, icon = n, l, qq, el, tex end
	end
	if not name then
		if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
		local sc = BGS.db and BGS.db.gearScan and BGS.db.gearScan[id]
		name = sc and sc.name
	end
	if not icon then
		if C_Item and C_Item.GetItemIconByID then local ok, t = pcall(C_Item.GetItemIconByID, id); if ok then icon = t end end
		if not icon and GetItemIcon then local ok, t = pcall(GetItemIcon, id); if ok then icon = t end end
	end
	if not loc and C_Item and C_Item.GetItemInfoInstant then
		local ok, _, _, _, el = pcall(C_Item.GetItemInfoInstant, id)
		if ok then loc = el end
	end
	return name, q, icon, loc, link
end

-- ---------- the list: built-in data + your vendor scans ----------
local function ClassBit()
	local _, _, classID = UnitClass("player")
	return classID and 2 ^ (classID - 1) or 0
end

local function Data() return _G.EverBGStats_GearData end

-- every item for your faction (and class, for armor), scanned prices on top
function BGS.GearAll()
	local out, byId = {}, {}
	local D, fac = Data(), Faction()
	local bit = ClassBit()
	local mySets = {}
	if D then
		for i, s in ipairs(D.sets and D.sets[fac] or {}) do
			if s.class == bit then mySets[i] = s end
		end
		for _, r in ipairs(D.items or {}) do
			local id, f, group, slot, honor, mark, marks, copper, rank, lvl, set = unpack(r, 1, 11)
			if (f == nil or f == fac) and (group ~= "armor" or mySets[set]) then
				local e = { id = id, group = group, slot = slot, honor = honor, mark = mark, marks = marks or 0,
					copper = copper or 0, rank = rank, lvl = lvl, set = set, setName = set and mySets[set] and mySets[set].name }
				out[#out + 1] = e; byId[id] = e
			end
		end
	end
	-- your scans: replace prices of known items, add new ones (only ones scanned on your faction)
	local scan = BGS.db and BGS.db.gearScan
	if scan then
		local inData = {}
		for _, r in ipairs(D and D.items or {}) do inData[r[1]] = true end
		local myClass = UnitClass("player")
		for id, sc in pairs(scan) do
			-- scans are account-wide: skip another class's set pieces (and other factions' items)
			local forMe = sc.fac == fac and (byId[id] or not inData[id])
			if forMe and sc.classes and myClass and not sc.classes:find(myClass, 1, true) then forMe = false end
			if forMe then
				local e = byId[id]
				if e then
					e.honor, e.mark, e.marks, e.copper, e.scanned = sc.honor, sc.mark, sc.marks or 0, sc.copper or 0, sc.at
					if sc.rank then e.rank = sc.rank end
					if sc.lvl then e.lvl = sc.lvl end
				else
					e = { id = id, group = sc.group or "acc", honor = sc.honor, mark = sc.mark, marks = sc.marks or 0,
						copper = sc.copper or 0, rank = sc.rank, lvl = sc.lvl, scanned = sc.at, slot = sc.slot }
					out[#out + 1] = e; byId[id] = e
				end
			end
		end
	end
	return out, mySets
end

-- the sets your class can buy, in data order: { { index, name } }
function BGS.GearSets()
	local _, mySets = BGS.GearAll()
	local list = {}
	for i, s in pairs(mySets) do list[#list + 1] = { index = i, name = s.name } end
	table.sort(list, function(a, b) return a.index < b.index end)
	return list
end

local SLOT_ORDER = {}
for i, s in ipairs(BGS.GEAR_SLOTS) do SLOT_ORDER[s] = i end
function BGS.GearItems(group, setIndex)
	local all = BGS.GearAll()
	local out = {}
	for _, e in ipairs(all) do
		if e.group == group and (group ~= "armor" or not setIndex or e.set == setIndex) then out[#out + 1] = e end
	end
	table.sort(out, function(a, b)
		if group == "armor" or group == "seal" then
			if (a.rank or 0) ~= (b.rank or 0) and group == "seal" then return (a.rank or 0) < (b.rank or 0) end
			local sa, sb = SLOT_ORDER[a.slot or ""] or 99, SLOT_ORDER[b.slot or ""] or 99
			if sa ~= sb then return sa < sb end
		else
			if (a.rank or 0) ~= (b.rank or 0) then return (a.rank or 0) < (b.rank or 0) end
			if (a.honor or 0) ~= (b.honor or 0) then return (a.honor or 0) < (b.honor or 0) end
		end
		return a.id < b.id
	end)
	return out
end

-- where a group is sold, and whether the list is built in or from your scan
function BGS.GearSource(group)
	local D, fac = Data(), Faction()
	local v = D and D.vendors and D.vendors[fac]
	local npc = v and v[group]
	local zone = v and v.zone
	local scanned = BGS.db and BGS.db.gearVendors and npc and BGS.db.gearVendors[npc]
	if scanned then return { npc = npc, zone = scanned.zone or zone, at = scanned.at } end
	-- a vendor we don't know by name (e.g. renamed): newest scan of that group
	local best
	for name, sv in pairs(BGS.db and BGS.db.gearVendors or {}) do
		if sv.fac == fac and sv.groups and sv.groups[group] and (not best or sv.at > best.at) then best = { npc = name, zone = sv.zone, at = sv.at } end
	end
	if best then return best end
	if not D then return nil end
	return { npc = npc, zone = zone, builtin = true, version = D.version }
end

function BGS.HasGearData() return Data() and true or false end

-- ---------- what's missing ----------
function BGS.PlayerRank()
	local live = BGS.RankInfo and BGS.RankInfo()
	if live and live.rank then return live.rank end
	return BGS.RankFor(BGS.RankPoints() or 0)
end

-- { owned, buy, rank (needed), marks (missing), honor (missing), copper (missing) }
function BGS.GearStatus(e, have)
	local st = { owned = BGS.Owns(e.id) }
	if e.rank and e.rank > (have.rank or 0) then st.rank = e.rank end
	if e.mark and (e.marks or 0) > 0 then
		local n = have[e.mark] or 0
		if n < e.marks then st.marks, st.markKey = e.marks - n, e.mark end
	end
	if (e.honor or 0) > (have.honor or 0) then st.honor = e.honor - (have.honor or 0) end
	if (e.copper or 0) > (have.money or 0) then st.copper = e.copper - (have.money or 0) end
	st.buy = not (st.rank or st.marks or st.honor or st.copper)
	return st
end

function BGS.GearHave()
	local held = BGS.Currency(BGS.HONOR_ID) or 0
	local have = { honor = held, rank = BGS.PlayerRank(), money = (GetMoney and GetMoney()) or 0 }
	for _, m in ipairs(BGS.MARKS) do have[m.key] = Count(m.id, true) end
	return have
end

-- ---------- vendor scan ----------
local function RankFromLines(lines)
	for _, l in ipairs(lines) do
		local r = type(l) == "string" and tonumber((l:match("%(Rank (%d+)%)")))
		if r then return r end
	end
end
local function ClassesFromLines(lines)
	for _, l in ipairs(lines) do
		local c = type(l) == "string" and l:match("^Classes: (.+)")
		if c then return c end
	end
end
local function LevelFromLines(lines)
	for _, l in ipairs(lines) do
		local lv = type(l) == "string" and tonumber((l:match("Requires Level (%d+)")))
		if lv then return lv end
	end
end

local scanTip
local function Lines(i)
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
	if not scanTip then
		local ok, tip = pcall(CreateFrame, "GameTooltip", "EverBGStatsGearTip", UIParent, "GameTooltipTemplate")
		if not ok or not tip then return out end
		scanTip = tip
	end
	scanTip:SetOwner(UIParent, "ANCHOR_NONE"); scanTip:ClearLines()
	if pcall(scanTip.SetMerchantItem, scanTip, i) then
		for k = 1, scanTip:NumLines() do
			local fs = _G["EverBGStatsGearTipTextLeft" .. k]
			local t = fs and fs:GetText()
			if type(t) == "string" and not IsSecret(t) then out[#out + 1] = t end
		end
	end
	scanTip:Hide()
	return out
end

local WEAPON_LOCS = { INVTYPE_WEAPON = 1, INVTYPE_2HWEAPON = 1, INVTYPE_WEAPONMAINHAND = 1, INVTYPE_WEAPONOFFHAND = 1,
	INVTYPE_SHIELD = 1, INVTYPE_HOLDABLE = 1, INVTYPE_RANGED = 1, INVTYPE_RANGEDRIGHT = 1, INVTYPE_THROWN = 1, INVTYPE_RELIC = 1 }

-- costs of merchant slot i: honor, mark key, marks, copper (nil when it costs neither honor nor marks)
local function Costs(i)
	local honor, mark, marks = 0, nil, 0
	local okC, nc = pcall(GetMerchantItemCostInfo, i)
	if not okC or type(nc) ~= "number" or nc == 0 then return end
	for k = 1, nc do
		local ok, _, value, link, cname = pcall(GetMerchantItemCostItem, i, k)
		if ok and type(value) == "number" and not IsSecret(value) then
			local mid = type(link) == "string" and tonumber((link:match("item:(%d+)")))
			local cur = type(link) == "string" and tonumber((link:match("currency:(%d+)")))
			if mid and BGS.MARK_BY_ID[mid] then mark, marks = BGS.MARK_BY_ID[mid].key, value
			elseif cur == BGS.HONOR_ID or (type(cname) == "string" and cname:find("Honor") and not cname:find("Mark")) then honor = value
			elseif type(cname) == "string" then
				for _, m in ipairs(BGS.MARKS) do if cname:find(m.map, 1, true) then mark, marks = m.key, value end end
			end
		end
	end
	if honor == 0 and not mark then return end
	return honor, mark, marks
end

function BGS.ScanGearVendor(announce)
	local db = BGS.db
	if not db or (InCombatLockdown and InCombatLockdown()) then return 0 end
	local okN, num = pcall(GetMerchantNumItems)
	if not okN or type(num) ~= "number" or num == 0 then return 0 end
	local npc = UnitName("npc")
	if type(npc) ~= "string" or IsSecret(npc) then return 0 end
	local zone = GetZoneText and GetZoneText()
	local fac, now, found, groups = Faction(), time(), 0, {}
	local known = {}
	local D = Data()
	if D then for _, r in ipairs(D.items or {}) do known[r[1]] = r end end
	for i = 1, num do
		local okL, link = pcall(GetMerchantItemLink, i)
		local id = okL and type(link) == "string" and tonumber((link:match("item:(%d+)")))
		local honor, mark, marks = Costs(i)
		if id and honor then
			local price = 0
			if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
				local ok, t = pcall(C_MerchantFrame.GetItemInfo, i)
				if ok and type(t) == "table" and type(t.price) == "number" then price = t.price end
			elseif GetMerchantItemInfo then
				local ok, _, _, pr = pcall(GetMerchantItemInfo, i)
				if ok and type(pr) == "number" then price = pr end
			end
			local lines = Lines(i)
			local name = link:match("%[(.-)%]")
			local k = known[id]
			local group = k and k[3]
			local slot = k and k[4]
			if not group then
				local _, _, _, loc = BGS.GearInfo(id)
				if loc and WEAPON_LOCS[loc] then group = "weapon"
				elseif name and name:find("Seal") then group = "seal"
				else group = "acc" end
			end
			db.gearScan = db.gearScan or {}
			-- the game hides a rank line you already meet: keep the known rank unless the tooltip shows one
			db.gearScan[id] = { honor = honor, mark = mark, marks = marks, copper = price, rank = RankFromLines(lines),
				lvl = LevelFromLines(lines), classes = ClassesFromLines(lines), name = name, group = group, slot = slot, npc = npc, fac = fac, at = now }
			groups[group] = true
			found = found + 1
		end
	end
	if found > 0 then
		db.gearVendors = db.gearVendors or {}
		db.gearVendors[npc] = { zone = zone, at = now, fac = fac, n = found, groups = groups }
		if announce then
			BGS.Print(string.format("saved %d honor and mark prices from %s - see Honor, Rank & Rep > Honor Gear.", found, npc))
			if BGS.Refresh then BGS.Refresh() end
		end
	end
	return found
end

BGS.On("MERCHANT_SHOW", function()
	if not BGS.db then return end
	pcall(BGS.ScanGearVendor, false)
	C_Timer.After(1.5, function() pcall(BGS.ScanGearVendor, true) end)
end)

-- mark counts: remember them, and redraw the Honor Gear tab when bags, honor or item data change
local queued = false
local function Changed()
	if not BGS.db then return end
	if not queued then
		queued = true
		C_Timer.After(0.5, function()
			queued = false
			pcall(BGS.SnapMarks)
			if (BGS.GearTabShown and BGS.GearTabShown()) or (BGS.RepTabShown and BGS.RepTabShown()) then BGS.Refresh() end
		end)
	end
end
for _, ev in ipairs({ "BAG_UPDATE_DELAYED", "BANKFRAME_OPENED", "PLAYER_EQUIPMENT_CHANGED", "GET_ITEM_INFO_RECEIVED", "PLAYER_MONEY" }) do
	BGS.On(ev, Changed)
end
BGS.On("CURRENCY_DISPLAY_UPDATE", Changed)
BGS.On("PLAYER_LOGIN", function() C_Timer.After(3, function() pcall(BGS.SnapMarks) end) end)
