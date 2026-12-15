-- EverBGStats: main window with Weekly, History, Records and Honor, Rank & Rep tabs.
local _, ns = ...
local BGS = ns.BGS
local S = BGS.Stats
local Num, Pct, Dur, Hours, Ratio = BGS.Num, BGS.Pct, BGS.Dur, BGS.Hours, BGS.Ratio

-- WIDEN: extra window width (v1.1.2). Panels are PW wide; half panels HALF; their inner rows HIN.
local WIDEN = 60
local W, H = 900 + WIDEN, 660
local PW = 860 + WIDEN
local HALF = 424 + WIDEN / 2
local HIN = 396 + WIDEN / 2
local GOLD = { 0.91, 0.69, 0.29 }
local GOOD, BAD, DIM = { 0.3, 0.9, 0.35 }, { 1, 0.35, 0.3 }, { 0.55, 0.55, 0.6 }
local WHITE8 = "Interface\\Buttons\\WHITE8x8"

local main, tabs, panels = nil, {}, {}
BGS.panels = panels
local current = "weekly"
BGS.viewWeek = nil      -- week start shown on the Weekly tab
BGS.filterChar = nil    -- character guid filter (nil = all)

-- ---------- small builders ----------
local function Box(parent, r, g, b, a, border)
	local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
	f:SetBackdrop({ bgFile = WHITE8, edgeFile = WHITE8, edgeSize = 1 })
	f:SetBackdropColor(r or 0.08, g or 0.09, b or 0.12, a or 0.95)
	local bc = border or 0.22
	f:SetBackdropBorderColor(bc, bc, bc + 0.03, 1)
	return f
end

-- Bump the stock small/normal fonts a size or two so detail text is easy to read.
local function Bump(fs)
	local ok, path, size, flags = pcall(fs.GetFont, fs)
	if not ok or not path or not size then return end
	if size <= 11 then fs:SetFont(path, 13, flags)
	elseif size <= 12.5 then fs:SetFont(path, 14, flags)
	elseif size <= 16.5 then fs:SetFont(path, 17, flags) end
end

local SMALL_WORDS = { a = 1, an = 1, ["and"] = 1, as = 1, at = 1, by = 1, ["for"] = 1, from = 1, ["in"] = 1, of = 1, on = 1, ["or"] = 1, per = 1, the = 1, to = 1, vs = 1 }
-- "time in battlegrounds" -> "Time in Battlegrounds"; words that already have capitals (KB, PvP) are kept.
local function Title(str)
	if not str then return "" end
	local i = 0
	return (str:gsub("%S+", function(word)
		i = i + 1
		local pre, first, rest = word:match("^(%p*)(%a)(.*)$")
		if not first then return word end
		if i > 1 and SMALL_WORDS[word:lower()] then return word:lower() end
		if rest:find("%u") then return pre .. first:upper() .. rest end
		return pre .. first:upper() .. rest
	end))
end
BGS.Title = Title

local function Text(parent, font, r, g, b)
	local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
	Bump(fs)
	if r then fs:SetTextColor(r, g, b) end
	return fs
end

local function Label(parent, text)
	local fs = Text(parent, "GameFontNormalSmall", DIM[1], DIM[2], DIM[3])
	fs:SetText(Title(text))
	return fs
end

local function Button(parent, text, w, h)
	local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
	b:SetSize(w or 90, h or 22)
	b:SetBackdrop({ bgFile = WHITE8, edgeFile = WHITE8, edgeSize = 1 })
	b:SetBackdropColor(0.13, 0.14, 0.18, 1)
	b:SetBackdropBorderColor(0.3, 0.3, 0.34, 1)
	b.text = Text(b, "GameFontHighlightSmall")
	b.text:SetPoint("CENTER")
	b.text:SetText(text or "")
	b:SetScript("OnEnter", function(self) self:SetBackdropBorderColor(GOLD[1], GOLD[2], GOLD[3], 1) end)
	b:SetScript("OnLeave", function(self) if not self.active then self:SetBackdropBorderColor(0.3, 0.3, 0.34, 1) end end)
	function b:SetActive(on)
		self.active = on
		self:SetBackdropColor(on and 0.22 or 0.13, on and 0.18 or 0.14, on and 0.1 or 0.18, 1)
		self:SetBackdropBorderColor(on and GOLD[1] or 0.3, on and GOLD[2] or 0.3, on and GOLD[3] or 0.34, 1)
		self.text:SetTextColor(on and 1 or 0.85, on and 0.85 or 0.85, on and 0.5 or 0.85)
	end
	return b
end

-- Native skin: Professions-window style card - rounded dark-bronze edge, warm brown fill
-- that glows slightly toward the bottom (like the Cooking / Fishing / First Aid boxes).
local CARD_EDGE = { 0.40, 0.32, 0.22 }

-- ---------- War Table skin helpers (/bgs skin wartable) ----------
local FONT_MORPHEUS = "Fonts\\MORPHEUS.TTF"
local WAR_EDGE = { 0.36, 0.27, 0.16 }
local function War() return main and main.wartable end
local animFrames = {} -- War Table: cards and rows that fade in when a tab opens
-- a card value that can count up: "1,774" / "86%" / "0.17"; returns number, formatter
local function ParseCount(txt)
	if type(txt) ~= "string" then return nil end
	local pct = txt:match("^(%d+)%%$")
	if pct then return tonumber(pct) / 100, function(v) return string.format("%d%%", math.floor(v * 100 + 0.5)) end end
	if txt:match("^%d+%.%d%d$") then return tonumber(txt), function(v) return string.format("%.2f", v) end end
	local plain = txt:gsub(",", "")
	if plain:match("^%d+$") then return tonumber(plain), BGS.Num end
	return nil
end
local function TopIndent() return (main and main.wartable) and (84 - (main.padX or 0)) or 0 end -- first row clears the hanging banner
local function HasAtlas(n) return C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(n) ~= nil end
local function SetAtlasSafe(t, n)
	if not HasAtlas(n) then return false end
	return (pcall(t.SetAtlas, t, n))
end
-- your faction, or the one being previewed with /bgs faction horde|alliance
local function PlayerFaction() return (BGS.db and BGS.db.previewFaction) or UnitFactionGroup("player") end
BGS.PlayerFaction = PlayerFaction
local function FacKey() return PlayerFaction() == "Horde" and "Horde" or "Alliance" end
local FAC_COLOR = { Alliance = { 0.30, 0.50, 0.95 }, Horde = { 0.90, 0.25, 0.16 } }
-- An atlas drawn flipped: uses the atlas' file + texcoords so corners can be mirrored.
local function SetAtlasFlipped(t, n, flipH, flipV)
	local info = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(n)
	if not info or not info.file then return SetAtlasSafe(t, n) end
	local l, r, tp, b = info.leftTexCoord or 0, info.rightTexCoord or 1, info.topTexCoord or 0, info.bottomTexCoord or 1
	if flipH then l, r = r, l end
	if flipV then tp, b = b, tp end
	if not pcall(t.SetTexture, t, info.file) then return false end
	t:SetTexCoord(l, r, tp, b)
	return true
end
-- Card title ribbon: the plain middle of the Campaign banner cloth, cropped to leave out the
-- faction emblem on its right end and the filigree in its bottom corners.
local function SetRibbon(t, parent)
	local info = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("Campaign_" .. FacKey())
	if not info or not info.file or not pcall(t.SetTexture, t, info.file) then return false end
	local l, r, tp, b = info.leftTexCoord or 0, info.rightTexCoord or 1, info.topTexCoord or 0, info.bottomTexCoord or 1
	local u0, u1, v0, v1 = l + (r - l) * 0.04, l + (r - l) * 0.52, tp, tp + (b - tp) * 0.80
	t:SetTexCoord(u0, u1, v0, v1)
	parent = parent or t:GetParent()
	-- chevroned right end (like the mockup): 1 px rows past the body's right edge, full length at
	-- the top and bottom and none in the middle, so the end is notched in
	local H, N = 20, 7
	t.notch = {}
	for i = 0, H - 1 do
		local d = math.abs(i + 0.5 - H / 2) / (H / 2)
		local ext = N * d
		if ext >= 0.5 then
			local row = parent:CreateTexture(nil, "ARTWORK", nil, 2)
			row:SetPoint("TOPLEFT", t, "TOPRIGHT", 0, -i); row:SetSize(ext, 1)
			if pcall(row.SetTexture, row, info.file) then
				local vv = v0 + (v1 - v0) * (i + 0.5) / H
				row:SetTexCoord(u1 - (u1 - u0) * 0.04, u1, vv, vv)
				-- match the bottom darkening on the body
				local fromBottom = H - i - 0.5
				local a = 0.38 * math.max(0, 1 - fromBottom / 15)
				row:SetVertexColor(1 - a, 1 - a, 1 - a)
			end
			t.notch[#t.notch + 1] = row
		end
	end
	function t:SetEmpty(empty) self:SetDesaturated(empty); for _, r2 in ipairs(self.notch) do r2:SetDesaturated(empty) end end
	-- like the mockup: the cloth darkens toward its bottom edge, casts a small shadow on the card,
	-- and its left end folds back around the card edge
	local sh = parent:CreateTexture(nil, "ARTWORK", nil, 3)
	sh:SetPoint("BOTTOMLEFT", t, "BOTTOMLEFT"); sh:SetPoint("BOTTOMRIGHT", t, "BOTTOMRIGHT")
	sh:SetHeight(15)
	sh:SetColorTexture(1, 1, 1, 1)
	if not pcall(function() sh:SetGradient("VERTICAL", CreateColor(0, 0, 0, 0.38), CreateColor(0, 0, 0, 0)) end) then sh:SetColorTexture(0, 0, 0, 0.15) end
	local drop = parent:CreateTexture(nil, "ARTWORK", nil, 1)
	drop:SetPoint("TOPLEFT", t, "BOTTOMLEFT", 5, 0); drop:SetPoint("TOPRIGHT", t, "BOTTOMRIGHT", 7, 0); drop:SetHeight(3)
	drop:SetColorTexture(1, 1, 1, 1)
	if not pcall(function() drop:SetGradient("VERTICAL", CreateColor(0, 0, 0, 0), CreateColor(0, 0, 0, 0.5)) end) then drop:SetColorTexture(0, 0, 0, 0.25) end
	local fc = FAC_COLOR[FacKey()] -- (Metal() is defined further down, so use the faction color here)
	for i = 0, 4 do -- the fold: a small dark triangle under the ribbon's left end
		local row = parent:CreateTexture(nil, "ARTWORK", nil, 1)
		row:SetSize(5 - i, 1)
		row:SetPoint("TOPRIGHT", t, "BOTTOMLEFT", 5, -i)
		row:SetColorTexture(fc[1] * 0.12, fc[2] * 0.12, fc[3] * 0.12, 1)
	end
	t.shade = sh
	return true
end
local function SetFont(fs, file, size, flags)
	if not pcall(fs.SetFont, fs, file, size, flags or "") then return false end
	return true
end
-- metal per faction: gold for the Alliance, iron for the Horde; banner cloth colors
local WAR_METAL = {
	Alliance = { hi = { 0.79, 0.64, 0.31 }, lo = { 0.42, 0.33, 0.15 }, f1 = { 0.11, 0.23, 0.47 }, f2 = { 0.05, 0.11, 0.25 } },
	-- Horde shares the gold trim so it matches the Blizzard window border; only the cloth is red
	Horde = { hi = { 0.79, 0.64, 0.31 }, lo = { 0.42, 0.33, 0.15 }, f1 = { 0.48, 0.10, 0.07 }, f2 = { 0.23, 0.04, 0.03 } },
}
local function Metal() return WAR_METAL[FacKey()] end

-- a round dot (rivets, pins): a color texture under a circular mask
local function Circle(parent, size, c, layer, sub)
	local t = parent:CreateTexture(nil, layer or "OVERLAY", nil, sub or 0)
	t:SetSize(size, size)
	t:SetColorTexture(c[1], c[2], c[3], c[4] or 1)
	pcall(function()
		local m = parent:CreateMaskTexture()
		m:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
		m:SetAllPoints(t)
		t:AddMaskTexture(m)
	end)
	return t
end
-- a metal stud: dark rim, lit center, small shine
local function Stud(parent, size, layer)
	local mt = Metal()
	local o = Circle(parent, size, { 0, 0, 0, 0.8 }, layer, 1)
	local m = Circle(parent, size - 2, mt.hi, layer, 2); m:SetPoint("CENTER", o)
	local sh = Circle(parent, math.max(2, size * 0.35), { 1, 1, 1, 0.55 }, layer, 3); sh:SetPoint("CENTER", o, "CENTER", -size * 0.15, size * 0.15)
	function o:Place(...) self:ClearAllPoints(); self:SetPoint(...) end
	return o
end
-- 4 textures forming a rectangle outline inset from the frame edge
local function Outline(f, inset, thick, c, layer, sub)
	local t = {}
	for i = 1, 4 do t[i] = f:CreateTexture(nil, layer or "BORDER", nil, sub or 0); t[i]:SetColorTexture(c[1], c[2], c[3], c[4] or 1) end
	t[1]:SetPoint("TOPLEFT", inset, -inset); t[1]:SetPoint("TOPRIGHT", -inset, -inset); t[1]:SetHeight(thick)
	t[2]:SetPoint("BOTTOMLEFT", inset, inset); t[2]:SetPoint("BOTTOMRIGHT", -inset, inset); t[2]:SetHeight(thick)
	t[3]:SetPoint("TOPLEFT", inset, -inset); t[3]:SetPoint("BOTTOMLEFT", inset, inset); t[3]:SetWidth(thick)
	t[4]:SetPoint("TOPRIGHT", -inset, -inset); t[4]:SetPoint("BOTTOMRIGHT", -inset, inset); t[4]:SetWidth(thick)
	return t
end
local function VGrad(t, top, bottom)
	t:SetColorTexture(1, 1, 1, 1)
	if not pcall(function() t:SetGradient("VERTICAL", CreateColor(bottom[1], bottom[2], bottom[3], bottom[4] or 1), CreateColor(top[1], top[2], top[3], top[4] or 1)) end) then
		t:SetColorTexture(top[1], top[2], top[3], top[4] or 1)
	end
end

-- a rounded capsule label (Win / Loss, This Week...): pill:Set(text, color)
local function Pill(parent, h)
	local pill = CreateFrame("Frame", nil, parent)
	pill:SetHeight(h)
	local r = h / 2
	local parts = {}
	for _, side in ipairs({ "LEFT", "RIGHT" }) do
		local c = Circle(pill, h, { 1, 1, 1, 1 }, "ARTWORK", 1)
		c:SetPoint("CENTER", pill, side, side == "LEFT" and r or -r, 0)
		parts[#parts + 1] = c
	end
	local mid = pill:CreateTexture(nil, "ARTWORK", nil, 1)
	mid:SetPoint("TOPLEFT", r, 0); mid:SetPoint("BOTTOMRIGHT", -r, 0)
	parts[#parts + 1] = mid
	pill.text = pill:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	pill.text:SetPoint("CENTER", 0, 0); pill.text:SetTextColor(1, 1, 1)
	pill.text:SetShadowColor(0, 0, 0, 0.8); pill.text:SetShadowOffset(1, -1)
	function pill:Set(text, c)
		self.text:SetText(text)
		for _, t in ipairs(parts) do t:SetColorTexture(c[1], c[2], c[3], 1) end
		self:SetWidth(math.max(h * 2, (self.text:GetStringWidth() or 30) + h + 4))
	end
	return pill
end
local PILL_WIN, PILL_LOSS, PILL_DRAW = { 0.14, 0.42, 0.14 }, { 0.52, 0.12, 0.09 }, { 0.35, 0.33, 0.30 }
local function ResultPill(pill, result)
	if result == "W" then pill:Set("Win", PILL_WIN) elseif result == "L" then pill:Set("Loss", PILL_LOSS) else pill:Set("Draw", PILL_DRAW) end
end
-- Crop a painting to fill a w x h area without stretching (like CSS background-size: cover).
-- ta = the texture's width / height (the PvP battleground paintings are about 2:1).
local function CoverCrop(tex, w, h, ta, cx, cy)
	ta = ta or 2
	local ra = w / math.max(1, h)
	local us, vs = 1, 1
	if ra > ta then vs = ta / ra else us = ra / ta end
	cx, cy = cx or 0.5, cy or 0.5
	local u0 = math.max(0, math.min(1 - us, cx - us / 2))
	local v0 = math.max(0, math.min(1 - vs, cy - vs / 2))
	tex:SetTexCoord(u0, u0 + us, v0, v0 + vs)
end
-- Fade a painting in from its left edge by its own transparency (v2.4.8). Shading it with a
-- card-coloured gradient left a visible box edge, because the card fill isn't one flat colour.
local function ArtFade(tex, maxA)
	local ok = pcall(function() tex:SetGradient("HORIZONTAL", CreateColor(1, 1, 1, 0), CreateColor(1, 1, 1, maxA)) end)
	if ok then tex:SetAlpha(1) end
	return ok
end
-- battleground painting for a map name (PvP window toast art)
-- Maps without a toast painting (Darkspear Islands) get nil, so no missing texture shows.
local NO_MAP_ART = { ["Darkspear Islands"] = true }
local function MapArt(map)
	if not map or NO_MAP_ART[map] then return nil end
	return "Interface\\PVPFrame\\PvpBg-" .. map:gsub("[^%a]", "") .. "-ToastBG"
end

-- Battleground reputation saved on a match (v2.1): total, faction names, and a
-- "Stormpike Guard +1,547 · Honored" style line. nil for older matches.
local function RepInfo(m)
	if type(m) ~= "table" or type(m.rep) ~= "table" then return end
	local names, total = {}, 0
	for name, n in pairs(m.rep) do names[#names + 1] = name; total = total + n end
	if #names == 0 then return end
	table.sort(names, function(a, b) return math.abs(m.rep[a]) > math.abs(m.rep[b]) end)
	local parts = {}
	for _, name in ipairs(names) do
		local n = m.rep[name]
		local st = m.repStanding and m.repStanding[name]
		parts[#parts + 1] = name .. " " .. (n >= 0 and "+" or "") .. BGS.Num(n) .. (st and st.label and ("  \194\183  " .. st.label) or "")
	end
	return { total = total, names = names, line = table.concat(parts, "   ") }
end
BGS.RepInfo = RepInfo

local function Inset(f)
	if not (main and main.native) or f.inset or not f.SetBackdrop then return end
	if main.wartable then
		-- placard on the war table: dark vellum, worn bronze edge, lighter toward the top
		f:SetBackdrop({
			bgFile = WHITE8,
			edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14,
			insets = { left = 3, right = 3, top = 3, bottom = 3 },
		})
		f:SetBackdropColor(0.085, 0.066, 0.05, 0.96)
		f:SetBackdropBorderColor(WAR_EDGE[1], WAR_EDGE[2], WAR_EDGE[3], 1)
		local glow = f:CreateTexture(nil, "BACKGROUND", nil, 1)
		glow:SetPoint("TOPLEFT", 3, -3); glow:SetPoint("BOTTOMRIGHT", -3, 3)
		glow:SetColorTexture(1, 1, 1, 1)
		if not pcall(function()
			glow:SetGradient("VERTICAL", CreateColor(0.03, 0.02, 0.015, 0), CreateColor(0.22, 0.17, 0.12, 0.5))
		end) then glow:SetColorTexture(0.16, 0.12, 0.09, 0.25) end
		f.inset, f.warCard = true, true
		return
	end
	f:SetBackdrop({
		bgFile = WHITE8,
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14,
		insets = { left = 3, right = 3, top = 3, bottom = 3 },
	})
	f:SetBackdropColor(0.075, 0.062, 0.048, 0.97)
	f:SetBackdropBorderColor(CARD_EDGE[1], CARD_EDGE[2], CARD_EDGE[3], 1)
	local glow = f:CreateTexture(nil, "BACKGROUND", nil, 1)
	glow:SetPoint("TOPLEFT", 3, -3); glow:SetPoint("BOTTOMRIGHT", -3, 3)
	glow:SetColorTexture(1, 1, 1, 1)
	local ok = pcall(function()
		glow:SetGradient("VERTICAL", CreateColor(0.24, 0.19, 0.13, 0.55), CreateColor(0.05, 0.04, 0.03, 0))
	end)
	if not ok then glow:SetColorTexture(0.18, 0.14, 0.1, 0.25) end
	f.inset = true
end

-- Native skin: the game's red button (Export, Reset, Reset View, week arrows...).
-- War Table skin: a small metal plate button, matching the main tabs (dark; faction color when on).
local function WarPlate(parent, text, w, h, withArrow)
	local mt = Metal()
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(w, h)
	b.edge = Outline(b, 0, 1, mt.lo, "BORDER", 1)
	b.fill = b:CreateTexture(nil, "BACKGROUND"); b.fill:SetPoint("TOPLEFT", 1, -1); b.fill:SetPoint("BOTTOMRIGHT", -1, 1)
	local shine = b:CreateTexture(nil, "BORDER", nil, 2); shine:SetPoint("TOPLEFT", 1, -1); shine:SetPoint("TOPRIGHT", -1, -1); shine:SetHeight(1)
	shine:SetColorTexture(1, 1, 1, 0.14)
	local hover = b:CreateTexture(nil, "HIGHLIGHT"); hover:SetPoint("TOPLEFT", 1, -1); hover:SetPoint("BOTTOMRIGHT", -1, 1)
	hover:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.10); hover:SetBlendMode("ADD")
	local fs = Text(b, "GameFontNormal", GOLD[1], GOLD[2], GOLD[3])
	fs:SetShadowColor(0, 0, 0, 1); fs:SetShadowOffset(1, -1)
	if withArrow then
		fs:SetPoint("LEFT", 10, 0); fs:SetPoint("RIGHT", -24, 0); fs:SetJustifyH("LEFT")
		local caret = b:CreateTexture(nil, "OVERLAY")
		caret:SetSize(14, 14); caret:SetPoint("RIGHT", -6, -3)
		caret:SetTexture("Interface\\Buttons\\Arrow-Down-Up"); caret:SetVertexColor(GOLD[1], GOLD[2], GOLD[3])
	else
		fs:SetPoint("LEFT", 6, 0); fs:SetPoint("RIGHT", -6, 0); fs:SetJustifyH("CENTER")
	end
	fs:SetWordWrap(false); fs:SetText(text)
	b.text = fs
	function b:SetText(t) fs:SetText(t) end
	function b:GetText() return fs:GetText() end
	b:SetScript("OnMouseDown", function(self) if self:IsEnabled() then pcall(fs.AdjustPointsOffset, fs, 1, -1) end end)
	b:SetScript("OnMouseUp", function(self) if self:IsEnabled() then pcall(fs.AdjustPointsOffset, fs, -1, 1) end end)
	b:HookScript("OnDisable", function() fs:SetAlpha(0.4) end)
	b:HookScript("OnEnable", function() fs:SetAlpha(1) end)
	function b:SetActive(on)
		self.active = on
		if on then
			VGrad(self.fill, mt.f1, mt.f2)
			for _, e in ipairs(self.edge) do e:SetColorTexture(mt.hi[1], mt.hi[2], mt.hi[3], 1) end
			fs:SetTextColor(1, 1, 1)
		else
			VGrad(self.fill, { 0.17, 0.13, 0.10 }, { 0.08, 0.055, 0.035 })
			for _, e in ipairs(self.edge) do e:SetColorTexture(mt.lo[1], mt.lo[2], mt.lo[3], 1) end
			fs:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
		end
	end
	b:SetActive(false)
	b.nativeFilter = true
	return b
end

local function ActionButton(parent, text, w, h)
	if main and main.wartable then return WarPlate(parent, text, w, h) end
	if main and main.native then
		local ok, b = pcall(CreateFrame, "Button", nil, parent, "UIPanelButtonTemplate")
		if ok and b then
			b:SetSize(w, h)
			b:SetText(text)
			b.text = b:GetFontString()
			b.SetActive = function() end
			return b
		end
	end
	return Button(parent, text, w, h)
end

-- Native skin: the game's "Filter" button look (Friends window) - dark rounded button, gold text,
-- gold arrow. Used for toggle groups (arrow hidden) and dropdowns (arrow shown).
-- Clicking is handled by us (OnClick); the template's own menu is switched off.
-- Drawn by hand (the game's Filter template has its arrow baked into the artwork, so it can't be
-- removed for plain toggles or turned to point down for dropdowns).
local FB_EDGE, FB_EDGE_ON = { 0.50, 0.42, 0.29 }, { GOLD[1], GOLD[2], GOLD[3] }
local function FilterButton(parent, text, w, h, withArrow)
	if main and main.wartable then return WarPlate(parent, text, w, h, withArrow) end
	if main and main.native then
		local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
		b:SetSize(w, h)
		b:SetBackdrop({
			bgFile = WHITE8,
			edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12,
			insets = { left = 3, right = 3, top = 3, bottom = 3 },
		})
		b:SetBackdropColor(0.10, 0.10, 0.11, 1)
		b:SetBackdropBorderColor(FB_EDGE[1], FB_EDGE[2], FB_EDGE[3], 1)
		-- beveled metal body: lighter at the top, darker at the bottom
		local body = b:CreateTexture(nil, "BACKGROUND", nil, 1)
		body:SetPoint("TOPLEFT", 3, -3); body:SetPoint("BOTTOMRIGHT", -3, 3)
		body:SetColorTexture(1, 1, 1, 1)
		if not pcall(function() body:SetGradient("VERTICAL", CreateColor(0.06, 0.06, 0.065, 1), CreateColor(0.24, 0.235, 0.24, 1)) end) then
			body:SetColorTexture(0.15, 0.15, 0.16, 1)
		end
		local shine = b:CreateTexture(nil, "BORDER")
		shine:SetPoint("TOPLEFT", 4, -4); shine:SetPoint("TOPRIGHT", -4, -4); shine:SetHeight(1)
		shine:SetColorTexture(1, 1, 1, 0.12)
		local hover = b:CreateTexture(nil, "HIGHLIGHT")
		hover:SetPoint("TOPLEFT", 3, -3); hover:SetPoint("BOTTOMRIGHT", -3, 3)
		hover:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.12)
		hover:SetBlendMode("ADD")

		local fs = Text(b, "GameFontNormal", GOLD[1], GOLD[2], GOLD[3])
		if withArrow then
			fs:SetPoint("LEFT", 12, 0); fs:SetPoint("RIGHT", -26, 0); fs:SetJustifyH("LEFT")
			local caret = b:CreateTexture(nil, "OVERLAY")
			caret:SetSize(14, 14); caret:SetPoint("RIGHT", -7, -3) -- the arrow art sits high in its texture
			caret:SetTexture("Interface\\Buttons\\Arrow-Down-Up"); caret:SetVertexColor(GOLD[1], GOLD[2], GOLD[3])
		else
			fs:SetPoint("LEFT", 8, 0); fs:SetPoint("RIGHT", -8, 0); fs:SetJustifyH("CENTER")
		end
		fs:SetWordWrap(false)
		fs:SetText(text)
		b.text = fs
		b:SetScript("OnMouseDown", function() pcall(fs.AdjustPointsOffset, fs, 1, -1) end)
		b:SetScript("OnMouseUp", function() pcall(fs.AdjustPointsOffset, fs, -1, 1) end)
		function b:SetActive(on)
			self.active = on
			local e = on and FB_EDGE_ON or FB_EDGE
			self:SetBackdropBorderColor(e[1], e[2], e[3], 1)
			if on then fs:SetTextColor(1, 1, 1) else fs:SetTextColor(GOLD[1], GOLD[2], GOLD[3]) end
		end
		b:SetActive(false)
		b.nativeFilter = true
		return b
	end
	-- fallback: the custom gold button (+ caret for dropdowns)
	local b = Button(parent, text, w, h)
	if withArrow then
		b.text:ClearAllPoints(); b.text:SetPoint("LEFT", 10, 0); b.text:SetPoint("RIGHT", -22, 0); b.text:SetJustifyH("LEFT")
		local caret = b:CreateTexture(nil, "OVERLAY")
		caret:SetSize(14, 14); caret:SetPoint("RIGHT", -5, -3)
		caret:SetTexture("Interface\\Buttons\\Arrow-Down-Up"); caret:SetVertexColor(GOLD[1], GOLD[2], GOLD[3])
	end
	return b
end

-- War Table: status bars fill from empty when a tab opens (BGS.warIntro is set during that refresh)
local function AnimBar(sb)
	if not War() or sb.animWrapped then return end
	sb.animWrapped = true
	local set = sb.SetValue
	sb.SetValue = function(self, v)
		if not BGS.warIntro then self:SetScript("OnUpdate", nil); return set(self, v) end
		local t0, dur = GetTime() + 0.1, 0.9
		set(self, 0)
		self:SetScript("OnUpdate", function(bar)
			local p = (GetTime() - t0) / dur
			if p >= 1 then set(bar, v); bar:SetScript("OnUpdate", nil) return end
			if p < 0 then p = 0 end
			set(bar, v * (1 - (1 - p) ^ 3))
		end)
	end
end

local function Bar(parent, w, h)
	local bg = Box(parent, 0.04, 0.04, 0.06, 1)
	if War() then bg:SetBackdropColor(0.04, 0.03, 0.02, 1); local hi = Metal().hi; bg:SetBackdropBorderColor(hi[1] * 0.8, hi[2] * 0.8, hi[3] * 0.8, 1) end
	bg:SetSize(w, h)
	local sb = CreateFrame("StatusBar", nil, bg)
	sb:SetPoint("TOPLEFT", 1, -1)
	sb:SetPoint("BOTTOMRIGHT", -1, 1)
	sb:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
	sb:SetStatusBarColor(GOLD[1], GOLD[2], GOLD[3])
	sb:SetMinMaxValues(0, 1)
	sb.text = Text(sb, "GameFontHighlightSmall")
	sb.text:SetPoint("CENTER")
	AnimBar(sb)
	bg.bar = sb
	return bg
end

local function Tip(frame, fn)
	frame:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		fn(GameTooltip)
		GameTooltip:Show()
	end)
	frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function Filtered()
	local list = BGS.Matches()
	if BGS.filterChar then list = S.Filter(list, { char = BGS.filterChar }) end
	return list
end

-- ---------- character filter ----------
local function CharList()
	local g = S.GroupBy(BGS.Matches(), function(m) return m.char end)
	local out = {}
	for _, x in ipairs(g) do
		local m = x.list[#x.list]
		out[#out + 1] = { guid = x.key, name = m.name, class = m.class, n = x.n }
	end
	return out
end

local function FilterLabel()
	if not BGS.filterChar then return "All Characters" end
	for _, c in ipairs(CharList()) do
		if c.guid == BGS.filterChar then return BGS.ClassText(c.class, c.name) end
	end
	return "All Characters"
end

-- Dropdown list of characters (real list, not click-to-cycle).
local menu
local function ShowFilterMenu(anchor)
	if not menu then
		menu = Box(anchor, 0.07, 0.08, 0.11, 0.98, 0.35)
		if War() then menu:SetBackdropColor(0.07, 0.055, 0.04, 0.98); local hi = Metal().hi; menu:SetBackdropBorderColor(hi[1], hi[2], hi[3], 1) end
		menu:SetFrameStrata("DIALOG")
		menu:SetClampedToScreen(true)
		menu:EnableMouse(true)
		menu.items = {}
		menu:Hide()
	end
	if menu:IsShown() then menu:Hide() return end
	local entries = { { guid = nil, label = "All Characters" } }
	for _, c in ipairs(CharList()) do
		entries[#entries + 1] = { guid = c.guid, label = BGS.ClassText(c.class, c.name), count = c.n, class = c.class }
	end
	local itemH, width = 24, 300
	for i, e in ipairs(entries) do
		local it = menu.items[i]
		if not it then
			it = CreateFrame("Button", nil, menu)
			it:SetSize(width - 8, itemH)
			it:SetPoint("TOPLEFT", 4, -4 - (i - 1) * itemH)
			local hlt = it:CreateTexture(nil, "HIGHLIGHT")
			hlt:SetAllPoints(); hlt:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.18)
			it.sel = it:CreateTexture(nil, "BACKGROUND")
			it.sel:SetAllPoints(); it.sel:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.10)
			it.icon = it:CreateTexture(nil, "ARTWORK")
			it.icon:SetSize(16, 16); it.icon:SetPoint("LEFT", 6, 0)
			it.text = Text(it, "GameFontHighlightSmall"); it.text:SetPoint("LEFT", 28, 0)
			it.text:SetWidth(width - 120); it.text:SetJustifyH("LEFT"); it.text:SetWordWrap(false)
			it.count = Text(it, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3]); it.count:SetPoint("RIGHT", -6, 0)
			menu.items[i] = it
		end
		it.text:SetText(e.label)
		it.count:SetText(e.count and (e.count .. " played") or "")
		if e.class then BGS.SetClassIcon(it.icon, e.class); it.icon:Show() else it.icon:Hide() end
		it.sel:SetShown(BGS.filterChar == e.guid)
		it:SetScript("OnClick", function()
			BGS.filterChar = e.guid
			BGS.filterChosen = true -- keep the pick for the rest of the session
			menu:Hide()
			BGS.Refresh()
		end)
		it:Show()
	end
	for i = #entries + 1, #menu.items do menu.items[i]:Hide() end
	menu:SetSize(width, #entries * itemH + 8)
	menu:ClearAllPoints()
	menu:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -2)
	menu:Show()
end
BGS.ShowFilterMenu = ShowFilterMenu

-- =====================================================================
-- Shared card builders
-- =====================================================================
local MAP_ICONS = {
	["Warsong Gulch"] = "Achievement_BG_winWSG",
	["Arathi Basin"] = "Achievement_BG_winAB",
	["Alterac Valley"] = "Achievement_BG_winAV",
	["Eye of the Storm"] = "Achievement_BG_winEOS",
	["Darkspear Islands"] = "Achievement_Character_Troll_Male", -- no battleground achievement icon known on Forever
}
-- Your faction's banner (same as the minimap button and window portrait) - used for empty states.
local function FactionIcon()
	return PlayerFaction() == "Horde" and "INV_BannerPVP_01" or "INV_BannerPVP_02"
end

local function MapIcon(map)
	if MAP_ICONS[map] then return MAP_ICONS[map] end
	return PlayerFaction() == "Horde" and "INV_BannerPVP_01" or "INV_BannerPVP_02"
end

local function SetGradient(tex, a1, a2)
	-- top-lit card: subtle light at the top fading out
	tex:SetColorTexture(1, 1, 1, 1)
	local ok = pcall(function()
		tex:SetGradient("VERTICAL", CreateColor(1, 1, 1, a2), CreateColor(1, 1, 1, a1))
	end)
	if not ok then tex:SetColorTexture(1, 1, 1, (a1 + a2) / 2) end
end

-- ---------- card styles (/bgs cards) ----------
-- loot (default) = icon framed in WoW item-quality colors + a faint matching glow
-- glow           = card's bottom glow tinted with the card's color
-- (the earlier left color stripe, corner filigree and gem options were tried and dropped)
BGS.CARD_STYLES = { "loot", "glow" }
local QUALITY = {
	legendary = { 1, 0.5, 0 }, epic = { 0.64, 0.21, 0.93 }, rare = { 0, 0.44, 0.87 },
	uncommon = { 0.12, 1, 0 }, red = { 1, 0.25, 0.25 }, common = { 0.85, 0.85, 0.85 },
}
local function CardStyle()
	local st = BGS.db and BGS.db.cardStyle
	return (st == "glow") and "glow" or "loot"
end

-- What a card "means": an explicit quality, a good/bad mood, or its accent color.
local function Meaning(d)
	if d.quality and QUALITY[d.quality] then return d.quality, QUALITY[d.quality] end
	if d.mood == "good" then return "uncommon", QUALITY.uncommon end
	if d.mood == "bad" then return "red", QUALITY.red end
	local a = d.accent
	if a == GOOD then return "uncommon", QUALITY.uncommon end
	if a == BAD then return "red", QUALITY.red end
	if not a or a == GOLD then return "rare", QUALITY.rare end
	return "custom", a
end

-- Adds the pieces every style needs to a card-like frame, plus f:ApplyStyle(key, color, empty).
local function Decorate(f, iconBorder, title, iconSize)
	f.iconInner = f:CreateTexture(nil, "ARTWORK", nil, 1)
	f.iconInner:SetSize(iconSize + 2, iconSize + 2)
	f.iconInner:SetPoint("CENTER", iconBorder, "CENTER")
	f.iconInner:SetColorTexture(0, 0, 0, 1)
	f.iconInner:Hide()
	f.tint = f:CreateTexture(nil, "BACKGROUND", nil, 2)
	f.tint:SetPoint("TOPLEFT", 3, -3); f.tint:SetPoint("BOTTOMRIGHT", -3, 3)
	f.tint:Hide()
	if War() then
		-- round icon inside a metal ring tinted with the card's quality color
		f.ring = f:CreateTexture(nil, "OVERLAY", nil, 6)
		f.ring:SetSize(iconSize * 1.3, iconSize * 1.3)
		f.ring:SetPoint("CENTER", iconBorder, "CENTER")
		if not (SetAtlasSafe(f.ring, "Map_Faction_Ring") or SetAtlasSafe(f.ring, "pvpqueue-rewardring")) then f.ring:Hide(); f.ring = nil end
		if f.ring and f.icon then
			pcall(function()
				local m = f:CreateMaskTexture()
				m:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
				m:SetAllPoints(f.icon)
				f.icon:AddMaskTexture(m)
			end)
		end
		f.warIcon = true
	end
	local QFRAME = { legendary = "orange", epic = "purple", rare = "blue", uncommon = "green" }
	function f:ApplyStyle(key, color, empty)
		if self.warIcon then
			local c = color or QUALITY.rare
			if self.accent then self.accent:Hide() end
			self.tint:Hide() -- calm, neutral cards
			if self.ring then
				iconBorder:SetColorTexture(0, 0, 0, 0)
				self.iconInner:Hide()
				-- gray the gold ring, then tint it: legendary orange, epic purple, rare blue...
				self.ring:SetDesaturated(true)
				if empty then self.ring:SetVertexColor(0.5, 0.5, 0.5); self.ring:SetAlpha(0.6)
				else
					self.ring:SetVertexColor(math.min(1, c[1] * 1.25 + 0.1), math.min(1, c[2] * 1.25 + 0.1), math.min(1, c[3] * 1.25 + 0.1))
					self.ring:SetAlpha(1)
				end
			else
				iconBorder:SetColorTexture(c[1], c[2], c[3], empty and 0.35 or 1)
				self.iconInner:Show()
			end
			return
		end
		local style = CardStyle()
		local c = color or QUALITY.rare
		if self.accent then self.accent:Hide() end -- the old left stripe is retired
		-- loot: icon framed in its quality color
		if style == "loot" then
			iconBorder:SetColorTexture(c[1], c[2], c[3], empty and 0.35 or 1)
			self.iconInner:Show()
		else
			iconBorder:SetColorTexture(0, 0, 0, 1)
			self.iconInner:Hide()
		end
		-- glow tint (strong for "glow", a light touch for "loot")
		local glowA = (style == "glow" and 0.30) or 0.12
		if not empty then
			self.tint:SetColorTexture(1, 1, 1, 1)
			if not pcall(function() self.tint:SetGradient("VERTICAL", CreateColor(c[1], c[2], c[3], glowA), CreateColor(c[1], c[2], c[3], 0)) end) then
				self.tint:SetColorTexture(c[1], c[2], c[3], glowA / 3)
			end
			self.tint:Show()
		else
			self.tint:Hide()
		end
	end
end

-- A big stat card: accent stripe, icon, value, label, detail. Clickable when it points at a match.
local function Card(parent, w, h, iconSize)
	local c = CreateFrame("Button", nil, parent, "BackdropTemplate")
	c:SetSize(w, h)
	c:SetBackdrop({ bgFile = WHITE8, edgeFile = WHITE8, edgeSize = 1 })
	c:SetBackdropColor(0.1, 0.11, 0.16, 1)
	c:SetBackdropBorderColor(0.22, 0.22, 0.25, 1)
	Inset(c)
	c.shine = c:CreateTexture(nil, "BORDER")
	c.shine:SetPoint("TOPLEFT", 1, -1); c.shine:SetPoint("TOPRIGHT", -1, -1); c.shine:SetHeight(h * 0.55)
	SetGradient(c.shine, 0, 0.05)
	if c.inset then c.shine:Hide() end
	c.accent = c:CreateTexture(nil, "ARTWORK")
	local ai = c.inset and 4 or 1 -- sit inside the rounded edge in the native skin
	c.accent:SetPoint("TOPLEFT", ai, -ai); c.accent:SetPoint("BOTTOMLEFT", ai, ai); c.accent:SetWidth(3)
	c.iconBorder = c:CreateTexture(nil, "ARTWORK")
	c.iconBorder:SetSize((iconSize or 52) + 4, (iconSize or 52) + 4)
	c.title = Text(c, "GameFontNormal", GOLD[1], GOLD[2], GOLD[3])
	c.title:SetPoint("TOPLEFT", 14, -12)
	c.title:SetPoint("RIGHT", -10, 0); c.title:SetJustifyH("LEFT"); c.title:SetWordWrap(false)
	c.iconBorder:SetPoint("TOPLEFT", 14, -36)
	c.iconBorder:SetColorTexture(0, 0, 0, 1)
	c.icon = c:CreateTexture(nil, "OVERLAY")
	c.icon:SetSize(iconSize or 52, iconSize or 52)
	c.icon:SetPoint("CENTER", c.iconBorder, "CENTER")
	if War() then
		-- faction cloth ribbon behind the title
		c.ribbon = c:CreateTexture(nil, "ARTWORK", nil, 2)
		if SetRibbon(c.ribbon, c) then
			c.ribbon:SetPoint("TOPLEFT", -5, -8); c.ribbon:SetHeight(20); c.ribbon:SetWidth(140)
			c.title:ClearAllPoints(); c.title:SetPoint("LEFT", c.ribbon, "LEFT", 13, 0)
			do local fnt, _, fl = c.title:GetFont(); if fnt then c.title:SetFont(fnt, 12, fl) end end
			c.title:SetTextColor(1, 0.94, 0.80)
			c.title:SetShadowColor(0, 0, 0, 1); c.title:SetShadowOffset(1, -1)
		else
			c.ribbon:Hide(); c.ribbon = nil
		end
		c.iconBorder:SetPoint("TOPLEFT", 16, -42)
	end
	c.value = Text(c, "GameFontNormalHuge", 1, 1, 1)
	if War() then
		-- a painting (battleground art) faded in from the right side of the card
		c.art = c:CreateTexture(nil, "BACKGROUND", nil, 3)
		c.art:SetPoint("TOPRIGHT", -4, -4); c.art:SetPoint("BOTTOMRIGHT", -4, 4); c.art:SetWidth(w * 0.78)
		c.art:SetAlpha(0.55); c.art:Hide()
		c.artShade = c:CreateTexture(nil, "BACKGROUND", nil, 4)
		c.artShade:SetAllPoints(c.art); c.artShade:SetColorTexture(1, 1, 1, 1)
		if ArtFade(c.art, 0.45) then
			c.artShade:SetColorTexture(0, 0, 0, 0) -- not needed: the painting fades by itself
		elseif not pcall(function() c.artShade:SetGradient("HORIZONTAL", CreateColor(0.085, 0.066, 0.05, 1), CreateColor(0.085, 0.066, 0.05, 0.25)) end) then
			c.artShade:SetColorTexture(0.085, 0.066, 0.05, 0.5)
		end
		c.artShade:Hide()
	end
	if War() then c.value:SetShadowColor(0, 0, 0, 1); c.value:SetShadowOffset(1, -2) end
	c.value:SetPoint("TOPLEFT", c.iconBorder, "TOPRIGHT", 14, -4)
	c.value:SetPoint("RIGHT", -10, 0); c.value:SetJustifyH("LEFT"); c.value:SetWordWrap(false)
	c.label = c.title -- the gold title is the card's label
	c.detail = Text(c, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
	c.detail:SetPoint("TOPLEFT", c.value, "BOTTOMLEFT", 0, -6)
	c.detail:SetPoint("RIGHT", -10, 0); c.detail:SetJustifyH("LEFT"); c.detail:SetJustifyV("TOP")
	c.detail:SetWordWrap(true)
	if c.detail.SetMaxLines then c.detail:SetMaxLines(2) end -- long details wrap to a second line instead of "..."

	Decorate(c, c.iconBorder, c.title, iconSize or 52)
	if War() then animFrames[#animFrames + 1] = c end
	-- small date stamp in the bottom-right corner (Personal Bests)
	c.stamp = Text(c, "GameFontNormalSmall", GOLD[1], GOLD[2], GOLD[3])
	do -- smaller than the bumped body text
		local font, _, flags = c.stamp:GetFont()
		if font then c.stamp:SetFont(font, 10, flags) end
	end
	c.stamp:SetPoint("BOTTOMRIGHT", -10, 8)
	c.stamp:SetJustifyH("RIGHT")

	c.trend = c:CreateTexture(nil, "OVERLAY")
	c.trend:SetSize(14, 14); c.trend:SetPoint("TOPRIGHT", -10, -10); c.trend:Hide()
	c.trendText = Text(c, "GameFontHighlightSmall")
	c.trendText:SetPoint("RIGHT", c.trend, "LEFT", -2, 0)

	c:SetScript("OnEnter", function(self)
		self:SetBackdropBorderColor(GOLD[1], GOLD[2], GOLD[3], 1)
		if self.match or self.tip then
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:AddLine(self.label:GetText() or "")
			if self.tip then GameTooltip:AddLine(self.tip, 0.7, 0.7, 0.7, true) end
			if self.match then GameTooltip:AddLine("Click to see the scoreboard", GOLD[1], GOLD[2], GOLD[3]) end
			GameTooltip:Show()
		end
	end)
	c:SetScript("OnLeave", function(self)
		if self.warCard then self:SetBackdropBorderColor(WAR_EDGE[1], WAR_EDGE[2], WAR_EDGE[3], 1)
		elseif self.inset then self:SetBackdropBorderColor(CARD_EDGE[1], CARD_EDGE[2], CARD_EDGE[3], 1) else self:SetBackdropBorderColor(0.22, 0.22, 0.25, 1) end
		GameTooltip:Hide()
	end)
	c:SetScript("OnClick", function(self)
		if self.match then BGS.Show("history"); BGS.ShowMatch(self.match) end
	end)

	-- d = { icon, iconIsClass, value, label, detail, accent = {r,g,b}, match, tip, dim }
	function c:Set(d)
		if d.class then BGS.SetClassIcon(self.icon, d.class)
		else
			self.icon:SetTexture("Interface\\Icons\\" .. (d.icon or FactionIcon()))
			self.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		end
		self.icon:SetDesaturated(d.empty and true or false)
		self.icon:SetAlpha(d.empty and 0.4 or 1)
		self.value:SetText(d.value or "-")
		if d.empty then self.countTarget = nil else self.countTarget, self.countFmt = ParseCount(d.value) end
		self.value:SetTextColor(d.empty and 0.5 or 1, d.empty and 0.5 or 1, d.empty and 0.5 or 1)
		self.title:SetText(Title(d.label))
		self.title:SetAlpha(d.empty and 0.55 or 1)
		if self.ribbon then
			local tw = (self.title:GetStringWidth() or 100) + 22
			self.ribbon:SetWidth(math.min(tw, self:GetWidth() - (self.trend:IsShown() and 78 or 28)))
			if self.ribbon.SetEmpty then self.ribbon:SetEmpty(d.empty and true or false) end
		end
		self.detail:SetText(d.detail or "")
		self.stamp:SetText(d.stamp or "")
		if self.art then
			if d.art and not d.empty and pcall(self.art.SetTexture, self.art, d.art) then
				CoverCrop(self.art, self:GetWidth() * 0.78, self:GetHeight() - 8, 2, 0.62) -- leaning right, where the figures are
				self.art:Show(); self.artShade:Show()
			else self.art:Hide(); self.artShade:Hide() end
		end
		local key, color = Meaning(d)
		self:ApplyStyle(key, color, d.empty)
		self.match, self.tip = d.match, d.tip
		self:SetTrend(nil)
	end

	-- small trend line of recent values (war table skin), newest last
	function c:SetSpark(vals)
		if not self.spark then
			local sp = CreateFrame("Frame", nil, self)
			sp:SetSize(104, 24); sp:SetPoint("BOTTOMRIGHT", -14, 12)
			sp.lines, sp.dot = {}, sp:CreateTexture(nil, "OVERLAY")
			sp.dot:SetSize(5, 5); sp.dot:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 1)
			self.spark = sp
		end
		local sp = self.spark
		local n, lo, hi = 0, nil, nil
		for i = 1, #(vals or {}) do local v = vals[i] if v then n = n + 1; lo = math.min(lo or v, v); hi = math.max(hi or v, v) end end
		if n < 2 then sp:Hide() return end
		sp:Show()
		local w, h = sp:GetWidth(), sp:GetHeight()
		local pts = {}
		for i = 1, #vals do
			local v = vals[i]
			if v then pts[#pts + 1] = { (i - 1) * w / (#vals - 1), 2 + ((hi > lo) and (v - lo) / (hi - lo) or 0.5) * (h - 4) } end
		end
		for i = 1, math.max(#sp.lines, #pts - 1) do
			local a, b = pts[i], pts[i + 1]
			local ln = sp.lines[i]
			if a and b then
				if not ln then
					local ok, l = pcall(sp.CreateLine, sp, nil, "ARTWORK")
					if ok and l then
						ln = l; ln:SetThickness(1.6); ln:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.85)
					else
						ln = sp:CreateTexture(nil, "ARTWORK"); ln:SetSize(3, 3); ln:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.8)
						ln.dotOnly = true
					end
					sp.lines[i] = ln
				end
				if ln.dotOnly then ln:ClearAllPoints(); ln:SetPoint("CENTER", sp, "BOTTOMLEFT", a[1], a[2])
				else ln:SetStartPoint("BOTTOMLEFT", sp, a[1], a[2]); ln:SetEndPoint("BOTTOMLEFT", sp, b[1], b[2]) end
				ln:Show()
			elseif ln then ln:Hide() end
		end
		local last = pts[#pts]
		sp.dot:ClearAllPoints(); sp.dot:SetPoint("CENTER", sp, "BOTTOMLEFT", last[1], last[2])
	end

	-- dir = "up"/"down"/nil, good = bool, text = e.g. "+12"
	function c:SetTrend(dir, good, text)
		-- the title only gives up room on the right when a trend is showing
		if not self.ribbon then self.title:SetPoint("RIGHT", dir and -70 or -10, 0) end
		if not dir then self.trend:Hide(); self.trendText:SetText(""); return end
		self.trend:SetTexture(dir == "up" and "Interface\\Buttons\\Arrow-Up-Up" or "Interface\\Buttons\\Arrow-Down-Up")
		local col = good and GOOD or BAD
		self.trend:SetVertexColor(col[1], col[2], col[3]); self.trend:Show()
		self.trendText:SetText(text or ""); self.trendText:SetTextColor(col[1], col[2], col[3])
	end
	return c
end

-- Tall "hero" card on the left: big icon, name, subtitle, 3 headline stats.
local function Hero(parent, w, h)
	local hl = Box(parent, 0.1, 0.11, 0.16, 1)
	hl:SetSize(w, h)
	Inset(hl)
	hl.shine = hl:CreateTexture(nil, "BORDER")
	hl.shine:SetPoint("TOPLEFT", 1, -1); hl.shine:SetPoint("TOPRIGHT", -1, -1); hl.shine:SetHeight(h * 0.45)
	SetGradient(hl.shine, 0, 0.06)
	if hl.inset then hl.shine:Hide() end
	hl.accent = hl:CreateTexture(nil, "ARTWORK")
	local hi = hl.inset and 4 or 1
	hl.accent:SetPoint("TOPLEFT", hi, -hi); hl.accent:SetPoint("TOPRIGHT", -hi, -hi); hl.accent:SetHeight(3)
	hl.iconBorder = hl:CreateTexture(nil, "ARTWORK")
	hl.iconBorder:SetSize(100, 100); hl.iconBorder:SetPoint("TOP", 0, -44); hl.iconBorder:SetColorTexture(0, 0, 0, 1)
	hl.icon = hl:CreateTexture(nil, "OVERLAY")
	hl.icon:SetSize(96, 96); hl.icon:SetPoint("CENTER", hl.iconBorder, "CENTER")
	if War() then
		-- spec painting (talent tree art) faded behind the top of the card
		hl.art = hl:CreateTexture(nil, "BACKGROUND", nil, 3)
		hl.art:SetPoint("TOPLEFT", 4, -4); hl.art:SetPoint("TOPRIGHT", -4, -4); hl.art:SetHeight(w - 8)
		hl.art:SetAlpha(0.55); hl.art:Hide()
		hl.artShade = hl:CreateTexture(nil, "BACKGROUND", nil, 4)
		hl.artShade:SetPoint("TOPLEFT", hl.art, "TOPLEFT"); hl.artShade:SetPoint("BOTTOMRIGHT", hl.art, "BOTTOMRIGHT")
		hl.artShade:SetColorTexture(1, 1, 1, 1)
		if not pcall(function() hl.artShade:SetGradient("VERTICAL", CreateColor(0.085, 0.066, 0.05, 1), CreateColor(0.085, 0.066, 0.05, 0.15)) end) then
			hl.artShade:SetColorTexture(0.085, 0.066, 0.05, 0.4)
		end
		hl.artShade:Hide()
		function hl:SetArt(path, coords)
			if path and pcall(self.art.SetTexture, self.art, path) then
				if coords then self.art:SetTexCoord(unpack(coords)) else self.art:SetTexCoord(0, 1, 0, 1) end
				self.art:Show(); self.artShade:Show()
			else
				self.art:Hide(); self.artShade:Hide()
			end
		end
	else
		function hl:SetArt() end
	end
	hl.name = Text(hl, "GameFontNormalHuge")
	if War() then hl.name:SetShadowColor(0, 0, 0, 1); hl.name:SetShadowOffset(1, -2) end
	hl.name:SetPoint("TOP", hl.iconBorder, "BOTTOM", 0, War() and -22 or -12) -- room for the ring in the war table skin
	hl.name:SetWidth(w - 20); hl.name:SetWordWrap(false)
	hl.spec = Text(hl, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
	hl.spec:SetPoint("TOP", hl.name, "BOTTOM", 0, -4)
	hl.sub = Text(hl, "GameFontNormal", GOLD[1], GOLD[2], GOLD[3])
	hl.sub:SetPoint("TOPLEFT", 14, -14)
	hl.sub:SetPoint("RIGHT", -14, 0); hl.sub:SetJustifyH("LEFT"); hl.sub:SetWordWrap(false)
	hl.bar = CreateFrame("StatusBar", nil, hl)
	hl.bar:SetSize(w - 48, 10); hl.bar:SetPoint("TOP", hl.name, "BOTTOM", 0, -14)
	hl.bar:SetStatusBarTexture(WHITE8); hl.bar:SetStatusBarColor(GOOD[1], GOOD[2], GOOD[3]); hl.bar:SetMinMaxValues(0, 1)
	local lossBg = hl.bar:CreateTexture(nil, "BACKGROUND")
	lossBg:SetAllPoints(); lossBg:SetColorTexture(BAD[1], BAD[2], BAD[3], 0.85)
	AnimBar(hl.bar)
	hl.bar:Hide()
	hl.lines = {}
	for i = 1, 3 do
		local v = Text(hl, "GameFontNormalHuge", 1, 1, 1)
		v:SetPoint("TOPLEFT", 24, -248 - (i - 1) * 88)
		local l = Label(hl, "")
		l:SetPoint("TOPLEFT", v, "BOTTOMLEFT", 0, -4)
		local d = Text(hl, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
		d:SetPoint("TOPLEFT", l, "BOTTOMLEFT", 0, -3)
		hl.lines[i] = { v = v, l = l, d = d }
	end
	function hl:SetLines(rows)
		for i, line in ipairs(self.lines) do
			local r = rows[i]
			line.v:SetText(r and r[1] or ""); line.l:SetText(r and Title(r[2]) or ""); line.d:SetText(r and r[3] or "")
		end
	end
	Decorate(hl, hl.iconBorder, hl.sub, 96)
	if War() then animFrames[#animFrames + 1] = hl end
	if War() then
		hl.ribbon = hl:CreateTexture(nil, "ARTWORK", nil, 2)
		if SetRibbon(hl.ribbon, hl) then
			hl.ribbon:SetPoint("TOPLEFT", -5, -8); hl.ribbon:SetSize(math.min(172, w - 30), 20)
			hl.sub:ClearAllPoints(); hl.sub:SetPoint("LEFT", hl.ribbon, "LEFT", 13, 0)
			do local fnt, _, fl = hl.sub:GetFont(); if fnt then hl.sub:SetFont(fnt, 12, fl) end end
			hl.sub:SetTextColor(1, 0.94, 0.80)
			hl.sub:SetShadowColor(0, 0, 0, 1); hl.sub:SetShadowOffset(1, -1)
		else
			hl.ribbon:Hide()
		end
		for _, line in ipairs(hl.lines) do line.v:SetShadowColor(0, 0, 0, 1); line.v:SetShadowOffset(1, -2) end
	end
	function hl:SetAccent(r, g, b, a)
		self:ApplyStyle("custom", { r, g, b }, (a or 1) < 1)
	end
	return hl
end

-- Most common talent spec in a list of matches, e.g. "Restoration Shaman".
local function TopSpec(list)
	local g = S.MostPlayed(list, function(m) return m.spec end)
	if not g then return "" end
	local m = g.list[#g.list]
	local cls = (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[m.class]) or ""
	return g.key .. (cls ~= "" and (" " .. cls) or "")
end

-- Talent tree painting for a class + spec (war table hero card background).
local SPEC_ART = {
	SHAMAN = { "ShamanElementalCombat", ["Elemental Combat"] = "ShamanElementalCombat", Elemental = "ShamanElementalCombat", Enhancement = "ShamanEnhancement", Restoration = "ShamanRestoration" },
	WARRIOR = { "WarriorArms", Arms = "WarriorArms", Fury = "WarriorFury", Protection = "WarriorProtection" },
	PALADIN = { "PaladinCombat", Holy = "PaladinHoly", Protection = "PaladinProtection", Retribution = "PaladinCombat" },
	HUNTER = { "HunterBeastMastery", ["Beast Mastery"] = "HunterBeastMastery", Marksmanship = "HunterMarksmanship", Survival = "HunterSurvival" },
	ROGUE = { "RogueCombat", Assassination = "RogueAssassination", Combat = "RogueCombat", Subtlety = "RogueSubtlety" },
	PRIEST = { "PriestHoly", Discipline = "PriestDiscipline", Holy = "PriestHoly", Shadow = "PriestShadow", ["Shadow Magic"] = "PriestShadow" },
	MAGE = { "MageArcane", Arcane = "MageArcane", Fire = "MageFire", Frost = "MageFrost" },
	WARLOCK = { "WarlockCurses", Affliction = "WarlockCurses", Demonology = "WarlockSummoning", Destruction = "WarlockDestruction" },
	DRUID = { "DruidBalance", Balance = "DruidBalance", ["Feral Combat"] = "DruidFeralCombat", Feral = "DruidFeralCombat", Restoration = "DruidRestoration" },
}
local function SpecArt(class, spec)
	local t = SPEC_ART[class or ""]
	if not t then return nil end
	return "Interface\\TalentFrame\\" .. ((spec and t[spec]) or t[1]) .. "-TopLeft"
end

-- Motion (war table skin): numbers count up and cards fade in when a tab opens.
local countDriver, counting = nil, {}
local function CountUp(fs, target, fmt, dur, delay)
	if type(target) ~= "number" then return end
	counting[fs] = { target = target, fmt = fmt, t0 = GetTime() + (delay or 0), dur = dur or 0.8 }
	fs:SetText(fmt(0))
	if not countDriver then
		countDriver = CreateFrame("Frame")
		countDriver:SetScript("OnUpdate", function(self)
			local now, any = GetTime(), false
			for f, c in pairs(counting) do
				local p = (now - c.t0) / c.dur
				if p >= 1 then f:SetText(c.fmt(c.target)); counting[f] = nil
				else
					if p < 0 then p = 0 end
					local e = 1 - (1 - p) ^ 3
					f:SetText(c.fmt(c.target * e)); any = true
				end
			end
			if not any and not next(counting) then self:Hide() end
		end)
	end
	countDriver:Show()
end
local function FadeIn(f, delay)
	if not f.fadeIn then
		local ok, ag = pcall(f.CreateAnimationGroup, f)
		if not ok or not ag then return end
		local a = ag:CreateAnimation("Alpha")
		a:SetFromAlpha(0); a:SetToAlpha(1); a:SetDuration(0.35); a:SetSmoothing("OUT")
		local tr = ag:CreateAnimation("Translation")
		tr:SetOffset(0, 0); tr:SetDuration(0.35)
		ag:SetToFinalAlpha(true)
		f.fadeIn, f.fadeAlpha = ag, a
	end
	f.fadeAlpha:SetStartDelay(delay or 0)
	f:SetAlpha(0)
	f.fadeIn:Stop(); f.fadeIn:Play()
end

-- Tooltip for the rank seal: where you stand, what's next, and this week's cap.
-- its own tooltip (so the darker background doesn't change other tooltips)
local rankTip
local function RankTip()
	if rankTip then return rankTip end
	local ok, t = pcall(CreateFrame, "GameTooltip", "EverBGStatsRankTip", UIParent, "GameTooltipTemplate")
	rankTip = (ok and t) or GameTooltip
	if rankTip ~= GameTooltip then
		local bg = rankTip:CreateTexture(nil, "BACKGROUND", nil, 7)
		bg:SetPoint("TOPLEFT", 3, -3); bg:SetPoint("BOTTOMRIGHT", -3, 3)
		bg:SetColorTexture(0.02, 0.02, 0.025, 0.55)
	end
	return rankTip
end

local function RankTooltip(owner)
	local GameTooltip = RankTip()
	local live = BGS.RankInfo()
	local pts = BGS.RankPoints() or 0
	local faction = PlayerFaction()
	local rank = live and live.rank or BGS.RankFor(pts)
	local sw = BGS.SeasonWeek()
	local seasonNum = BGS.db.season and BGS.db.season.num or 1
	GameTooltip:SetOwner(owner, "ANCHOR_BOTTOMLEFT")
	GameTooltip:AddLine(rank > 0 and string.format("Rank %d  %s", rank, BGS.RankName(rank, faction)) or BGS.RankName(0, faction), GOLD[1], GOLD[2], GOLD[3])
	GameTooltip:AddLine(string.format("%s rank points this season (Season %d, week %d)", Num(pts), seasonNum, sw), 0.8, 0.8, 0.8)
	-- progress to the next rank
	if rank < 14 then
		local lo = rank > 0 and BGS.RANKS[rank][1] or 0
		local hi = BGS.RANKS[rank + 1][1]
		GameTooltip:AddLine(" ")
		GameTooltip:AddDoubleLine(string.format("Next: Rank %d %s", rank + 1, BGS.RankName(rank + 1, faction)),
			string.format("%s / %s", Num(pts - lo), Num(hi - lo)), 1, 1, 1, 1, 1, 1)
		GameTooltip:AddLine(string.format("%s more rank points needed", Num(hi - pts)), 0.8, 0.8, 0.8)
		local rewardText, rewardIcon = BGS.RankReward(rank + 1)
		if rewardText then
			GameTooltip:AddLine(string.format("Reward: |T%s:16:16:0:0|t %s", tostring(rewardIcon or 134400), rewardText), 0.3, 0.9, 0.35, true)
		end
	else
		GameTooltip:AddLine(" ")
		GameTooltip:AddLine("Top rank reached this season.", 0.3, 0.9, 0.35)
	end
	-- this week: points earned and the weekly cap (your current character)
	local thisWeek = BGS.WeekStart()
	local mine = S.Filter(BGS.Matches(), { char = UnitGUID("player") })
	local cur = S.Summary(S.Filter(mine, { week = thisWeek }))
	local prev = S.Summary(S.Filter(mine, { week = thisWeek - BGS.WEEK }))
	local ex, exPrev = BGS.WeekExtra(thisWeek), BGS.WeekExtra(thisWeek - BGS.WEEK)
	local weekPts = cur.rankPts + (ex.otherRank or 0)
	local prevPts = prev.rankPts + (exPrev.otherRank or 0)
	local capPts, capRank = BGS.WeekCapPoints(sw), BGS.WeekRankCap(sw)
	GameTooltip:AddLine(" ")
	GameTooltip:AddDoubleLine("Earned this week", Num(weekPts), 1, 1, 1, 1, 1, 1)
	GameTooltip:AddDoubleLine("Last week", Num(prevPts), 0.8, 0.8, 0.8, 0.8, 0.8, 0.8)
	if capRank < 14 then
		GameTooltip:AddDoubleLine(string.format("Weekly cap (Rank %d)", capRank), Num(capPts), 1, 1, 1, 1, 1, 1)
		if pts >= capPts then
			GameTooltip:AddLine("Capped for the week - more rank points wait for the weekly reset.", 1, 0.7, 0.25, true)
		else
			GameTooltip:AddLine(string.format("%s more can count this week", Num(capPts - pts)), 0.8, 0.8, 0.8)
		end
	end
	-- pace
	local pace = (weekPts + prevPts) / ((prevPts > 0) and 2 or 1)
	if rank < 13 and pace > 0 then
		local w13 = S.Projection(pts, pace, 13, sw)
		if w13 then GameTooltip:AddLine(string.format("At your pace: Rank 13 in season week %d", w13), 0.8, 0.8, 0.8) end
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine("Click for Honor, Rank & Rep", GOLD[1], GOLD[2], GOLD[3])
	GameTooltip:Show()
	if type(GameTooltip.NineSlice) == "table" and GameTooltip.NineSlice.SetCenterColor then pcall(GameTooltip.NineSlice.SetCenterColor, GameTooltip.NineSlice, 0.03, 0.03, 0.04, 0.97) end
end
BGS.RankTooltip = RankTooltip

-- =====================================================================
-- Weekly tab
-- =====================================================================
local TILES = {
	{ key = "rank",    label = "Rank points",        icon = "Ability_Warrior_Challange",    good = true,
		val = function(s, extra) return s.rankPts + (extra.otherRank or 0) end, fmt = function(v) return Num(v) end },
	{ key = "hph",     label = "Honor per hour",     icon = "INV_Misc_PocketWatch_01",      good = true,
		val = function(s) return s.hph end, fmt = function(v) return Num(v) end,
		tip = "Battleground honor per hour of match time (from the gates opening)." },
	{ key = "n",       label = "Matches played",     icon = "Ability_DualWield",            good = true,
		val = function(s) return s.n end, fmt = function(v) return Num(v) end },
	{ key = "winRate", label = "Match win rate",     icon = "Spell_Holy_SealOfMight",       good = true,
		val = function(s) return s.winRate end, fmt = Pct },
	{ key = "streak",  label = "Longest win streak", icon = "Spell_Holy_BlessingOfStrength", good = true,
		val = function(s) return s.n > 0 and s.bestWin or nil end, fmt = function(v) return Num(v) end },
	{ key = "kdr",     label = "Killing blow : death", icon = "Ability_Rogue_Eviscerate",   good = true,
		val = function(s) return s.kdr end, fmt = function(v) return string.format("%.2f", v) end },
	{ key = "mvp",     label = "Led your team",      icon = "Ability_Warrior_BattleShout",  good = true,
		val = function(s) return s.n > 0 and s.mvp or nil end, fmt = function(v) return Num(v) end,
		tip = "Matches where you had your team's most killing blows, damage or healing." },
	{ key = "honor",   label = "Honor earned",       icon = "INV_Misc_Coin_01",             good = true,
		val = function(s, extra) return s.honor + (extra.otherHonor or 0) end, fmt = function(v) return Num(v) end,
		tip = "Battleground honor plus honor earned outside battlegrounds." },
}

local function BuildWeekly(p)
	local nav = CreateFrame("Frame", nil, p)
	nav:SetPoint("TOPLEFT", TopIndent(), 0)
	nav:SetPoint("TOPRIGHT", 0, 0)
	nav:SetHeight(War() and 40 or 28)
	local function NavButton(txt, dir)
		if not War() then return ActionButton(nav, txt, 30, 22) end
		local b = CreateFrame("Button", nil, nav)
		b:SetSize(26, 26)
		b:SetNormalTexture(dir < 0 and "Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Up" or "Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up")
		b:SetPushedTexture(dir < 0 and "Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Down" or "Interface\\Buttons\\UI-SpellbookIcon-NextPage-Down")
		b:SetDisabledTexture(dir < 0 and "Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Disabled" or "Interface\\Buttons\\UI-SpellbookIcon-NextPage-Disabled")
		b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
		return b
	end
	p.prev = NavButton("<", -1)
	p.prev:SetPoint("LEFT", 0, 0)
	p.next = NavButton(">", 1)
	if War() then p.next:SetPoint("LEFT", p.prev, "RIGHT", 2, 0) end
	p.title = Text(nav, "GameFontNormalLarge")
	p.title:SetPoint("LEFT", War() and p.next or p.prev, "RIGHT", 10, 0)
	if not War() then p.next:SetPoint("LEFT", p.title, "RIGHT", 10, 0) end
	p.tag = Text(nav, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
	p.tag:SetPoint("LEFT", War() and p.title or p.next, "RIGHT", War() and 14 or 10, 0)
	p.vs = Text(nav, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
	p.vs:SetPoint("RIGHT", 0, 0)
	p.vs:SetText("arrows compare with the week before")
	if War() then
		-- two-line week header: big week, small season / week / rank point cap line underneath
		p.title:ClearAllPoints(); p.title:SetPoint("TOPLEFT", p.next, "TOPRIGHT", 12, 6)
		p.title:SetTextColor(0.96, 0.90, 0.78)
		p.tag:ClearAllPoints(); p.tag:SetPoint("TOPLEFT", p.title, "BOTTOMLEFT", 0, -3)
		p.vs:Hide()
		-- rank: "Rank" + a faction coin with the number + the rank's name
		local mt = Metal()
		p.sealName = Text(nav, "GameFontNormal", 0.96, 0.90, 0.78)
		p.sealName:SetPoint("RIGHT", 0, 0)
		p.ring = nav:CreateTexture(nil, "OVERLAY", nil, 2)
		p.ring:SetSize(42, 42); p.ring:SetPoint("RIGHT", p.sealName, "LEFT", -12, 0)
		if not SetAtlasSafe(p.ring, "Map_Faction_Ring") then p.ring:Hide() end
		p.sealBg = nav:CreateTexture(nil, "ARTWORK")
		p.sealBg:SetSize(34, 34); p.sealBg:SetPoint("CENTER", p.ring)
		VGrad(p.sealBg, { mt.f1[1] * 1.8, mt.f1[2] * 1.8, mt.f1[3] * 1.8 }, mt.f2)
		pcall(function()
			local mask = nav:CreateMaskTexture()
			mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
			mask:SetAllPoints(p.sealBg)
			p.sealBg:AddMaskTexture(mask)
		end)
		-- the rank insignia is the main picture...
		p.badge = nav:CreateTexture(nil, "OVERLAY", nil, 1)
		p.badge:SetSize(26, 26); p.badge:SetPoint("CENTER", p.ring)
		-- ...with the rank number in a small coin on the ring's edge (like a minimap button badge)
		local mini = CreateFrame("Frame", nil, nav)
		mini:SetSize(17, 17); mini:SetPoint("CENTER", p.ring, "TOPRIGHT", -5, -5)
		mini:SetFrameLevel(nav:GetFrameLevel() + 3)
		local md = mini:CreateTexture(nil, "ARTWORK", nil, 2); md:SetAllPoints()
		VGrad(md, { mt.f1[1] * 1.8, mt.f1[2] * 1.8, mt.f1[3] * 1.8 }, mt.f2)
		pcall(function()
			local m2 = mini:CreateMaskTexture()
			m2:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
			m2:SetAllPoints(md); md:AddMaskTexture(m2)
		end)
		p.sealNum = mini:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		p.sealNum:SetPoint("CENTER", md, "CENTER", -0.5, 0); p.sealNum:SetJustifyH("CENTER"); p.sealNum:SetTextColor(1, 1, 1)
		p.sealNum:SetShadowColor(0, 0, 0, 0.8); p.sealNum:SetShadowOffset(0, 0)

		-- "This Week" / "Last Week" pill after the date
		local pill = CreateFrame("Frame", nil, nav)
		-- 14 px tall, bottom lined up with the bottom of the date text
		pill:SetHeight(14); pill:SetPoint("BOTTOMLEFT", p.title, "BOTTOMRIGHT", 10, 1)
		local function Cap(side, size, c, sub)
			local t = Circle(pill, size, c, "ARTWORK", sub)
			t:SetPoint("CENTER", pill, side, side == "LEFT" and 7 or -7, 0)
			return t
		end
		-- simple soft pill: faction color, no edge
		local fillC = { mt.f1[1] * 1.2, mt.f1[2] * 1.2, mt.f1[3] * 1.2, 1 } -- opaque so the round ends blend into the middle
		Cap("LEFT", 14, fillC, 1); Cap("RIGHT", 14, fillC, 1)
		local fillMid = pill:CreateTexture(nil, "ARTWORK", nil, 1)
		fillMid:SetPoint("TOPLEFT", 7, 0); fillMid:SetPoint("BOTTOMRIGHT", -7, 0); fillMid:SetColorTexture(fillC[1], fillC[2], fillC[3], fillC[4])
		pill.text = pill:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		pill.text:SetPoint("CENTER", 0, 0); pill.text:SetTextColor(1, 0.95, 0.82)
		do local f, _, fl = pill.text:GetFont(); if f then pill.text:SetFont(f, 9, fl) end end
		p.pill = pill
		p.sealLabel = Text(nav, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
		p.sealLabel:SetPoint("RIGHT", p.ring, "LEFT", -6, 0)
		p.sealLabel:SetText("Rank")
		-- hover the seal for details, click for the Honor & Rank tab
		local hot = CreateFrame("Button", nil, nav)
		hot:SetPoint("TOPLEFT", p.sealLabel, "LEFT", -4, 22); hot:SetPoint("BOTTOMRIGHT", nav, "RIGHT", 0, -22)
		hot:SetFrameLevel(nav:GetFrameLevel() + 5)
		hot:SetScript("OnEnter", function(self) RankTooltip(self) end)
		hot:SetScript("OnLeave", function() RankTip():Hide() end)
		hot:SetScript("OnClick", function() RankTip():Hide(); BGS.Show("honor") end)
	end
	p.prev:SetScript("OnClick", function() BGS.viewWeek = BGS.viewWeek - BGS.WEEK; BGS.Refresh() end)
	p.next:SetScript("OnClick", function() BGS.viewWeek = BGS.viewWeek + BGS.WEEK; BGS.Refresh() end)

	local top, areaH = War() and -50 or -34, War() and 514 or 530
	p.hero = Hero(p, 260, areaH)
	p.hero:SetPoint("TOPLEFT", 0, top)
	p.tiles = {}
	local cw, ch = 288 + WIDEN / 2, math.floor((areaH - 36) / 4)
	for i, def in ipairs(TILES) do
		local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
		local c = Card(p, cw, ch, 48)
		c:SetPoint("TOPLEFT", 272 + col * (cw + 12), top - row * (ch + 12))
		c.def = def
		p.tiles[i] = c
	end
end

local function RefreshWeekly(p)
	local thisWeek = BGS.WeekStart()
	BGS.viewWeek = BGS.viewWeek or thisWeek
	local ws = BGS.viewWeek
	p.title:SetText("Week of " .. BGS.WeekLabel(ws))
	p.tag:SetText(ws == thisWeek and "this week" or (ws == thisWeek - BGS.WEEK and "last week" or ""))
	p.next:SetEnabled(ws < thisWeek)
	p.next:SetAlpha(ws < thisWeek and 1 or 0.35)
	-- nothing exists before Forever's launch week
	local launchWeek = BGS.WeekStart(BGS.SEASON_ANCHOR)
	if ws < launchWeek then ws = launchWeek; BGS.viewWeek = ws; p.title:SetText("Week of " .. BGS.WeekLabel(ws)) end
	p.prev:SetEnabled(ws > launchWeek)
	p.prev:SetAlpha(ws > launchWeek and 1 or 0.35)

	local r = S.Weekly(Filtered(), ws)
	local extra, extraPrev = BGS.WeekExtra(ws), BGS.WeekExtra(ws - BGS.WEEK)
	if BGS.filterChar then extra, extraPrev = {}, {} end

	local hero = p.hero
	local intro = War() and BGS.warIntro
	BGS.warIntro = nil
	if War() then
		local live = BGS.RankInfo()
		local pts = BGS.RankPoints() or 0
			local rank = live and live.rank or BGS.RankFor(pts)
		local faction = PlayerFaction()
		p.sealName:SetText(BGS.RankName(rank, faction))
		p.sealNum:SetText(rank)
		p.badge:ClearAllPoints(); p.badge:SetPoint("CENTER", p.ring, "CENTER", 0, 0)
		if rank > 0 and pcall(p.badge.SetTexture, p.badge, string.format("Interface\\PvPRankBadges\\PvPRank%02d", rank)) then
			p.badge:SetTexCoord(0, 1, 0, 1); p.badge:SetSize(26, 26)
		elseif SetAtlasSafe(p.badge, FacKey() .. "Symbol") then
			-- the faction symbol art sits a little up and right in its texture
			p.badge:SetSize(30, 30); p.badge:SetPoint("CENTER", p.ring, "CENTER", -1.2, 0.5)
		else
			p.badge:SetTexture("Interface\\Icons\\" .. FactionIcon()); p.badge:SetSize(26, 26)
		end
		local pillText = (ws == thisWeek and "This Week") or (ws == thisWeek - BGS.WEEK and "Last Week") or nil
		if pillText then
			p.pill.text:SetText(pillText)
			p.pill:SetWidth((p.pill.text:GetStringWidth() or 60) + 16)
			p.pill:Show()
		else
			p.pill:Hide()
		end
		-- "This Week · Season 1 · Week 4 · Rank Point Cap 9,600" for the week being viewed
		local seasonNum = BGS.db.season and BGS.db.season.num or 1
		local swNow = BGS.SeasonWeek and BGS.SeasonWeek() or 1
		local sw = swNow - math.floor((thisWeek - ws) / BGS.WEEK + 0.5)
		if sw < 1 then
			-- a week from an earlier season: use the season and week saved on that week's matches
			for _, m in ipairs(S.Filter(BGS.Matches(), { week = ws })) do
				if m.season then seasonNum = m.season; sw = m.seasonWeek or 0 break end
			end
		end
		local bits = {}
		bits[#bits + 1] = "Season " .. seasonNum
		if sw >= 1 then
			bits[#bits + 1] = "Week " .. sw
			local cap = BGS.WeekCapPoints and BGS.WeekCapPoints(sw)
			if cap and cap > 0 then bits[#bits + 1] = "Rank Point Cap " .. Num(cap) end
		end
		p.tag:SetText(table.concat(bits, "  \194\183  "))
		-- the week you're in: season line and the "Rank" label in gold; older weeks stay dim
		local cur = ws == thisWeek
		local c = cur and GOLD or DIM
		p.tag:SetTextColor(c[1], c[2], c[3])
		if p.sealLabel then p.sealLabel:SetTextColor(c[1], c[2], c[3]) end
	end
	if r.topChar then
		local ts = r.topSummary
		BGS.SetClassIcon(hero.icon, r.topClass)
		hero.icon:SetDesaturated(false)
		hero.name:SetText(BGS.ClassText(r.topClass, BGS.Short(r.topName)))
		hero.sub:SetText("Most Played Character")
		hero.spec:SetText(TopSpec(r.topChar.list))
		local cr, cg, cb = BGS.ClassColor(r.topClass)
		hero:SetAccent(cr, cg, cb, 1)
		local sg = S.MostPlayed(r.topChar.list, function(m) return m.spec end)
		hero:SetArt(SpecArt(r.topClass, sg and sg.key))
		hero:SetLines({
			{ Hours(ts.inBG > 0 and ts.inBG or ts.duration), "Time in battlegrounds", ts.n .. " matches" },
			{ Pct(ts.winRate), "Match win rate", string.format("%d wins, %d losses", ts.wins, ts.losses) },
			ts.isHealer and { Num(ts.heal), "Healing done", ts.n > 0 and (Num(ts.heal / ts.n) .. " per match") or nil }
				or { Num(ts.dmg), "Damage done", ts.n > 0 and (Num(ts.dmg / ts.n) .. " per match") or nil },
		})
	else
		hero.icon:SetTexture("Interface\\Icons\\" .. FactionIcon())
		hero.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		hero.icon:SetDesaturated(true)
		hero.name:SetText("No matches")
		hero.sub:SetText("Most Played Character")
		hero.spec:SetText("")
		hero:SetAccent(GOLD[1], GOLD[2], GOLD[3], 0.4)
		hero:SetArt(nil)
		hero:SetLines({})
	end
	if intro and r.topChar then
		local ts = r.topSummary
		FadeIn(hero, 0)
		local l = hero.lines
		CountUp(l[1].v, ts.inBG > 0 and ts.inBG or ts.duration, Hours, 0.9, 0.1)
		if ts.winRate then CountUp(l[2].v, ts.winRate, Pct, 0.9, 0.1) end
		CountUp(l[3].v, ts.isHealer and ts.heal or ts.dmg, Num, 0.9, 0.1)
		if hero.bar:IsShown() and ts.winRate then
			-- fill the win/loss bar
			hero.bar:SetValue(0)
			CountUp({ SetText = function(_, v) hero.bar:SetValue(tonumber(v) or 0) end }, ts.winRate, function(v) return v end, 1.1, 0.15)
		end
	end
	-- weekly values for the last 7 weeks (trend lines)
	local history
	if War() then
		history = {}
		local list = Filtered()
		for k = 6, 0, -1 do
			local w = ws - k * BGS.WEEK
			local sum = S.Summary(S.Filter(list, { week = w }))
			history[#history + 1] = { sum = sum, extra = BGS.filterChar and {} or BGS.WeekExtra(w) }
		end
	end

	for ti, t in ipairs(p.tiles) do
		local def = t.def
		local cur, prev = def.val(r.cur, extra), def.val(r.prev, extraPrev)
		if r.cur.n == 0 and def.key ~= "honor" and def.key ~= "rank" then cur = nil end
		if r.prev.n == 0 and def.key ~= "honor" and def.key ~= "rank" then prev = nil end
		local dir, good = S.Trend(cur, prev, def.good)
		t:Set({ icon = def.icon, value = cur and def.fmt(cur) or "-", label = def.label,
			detail = "Week Before: " .. (prev and def.fmt(prev) or "-"), tip = def.tip, empty = cur == nil,
			mood = dir and (good and "good" or "bad") or nil })
		local delta
		if dir then
			if def.key == "winRate" then delta = string.format("%+d%%", math.floor((cur - prev) * 100 + 0.5))
			elseif def.key == "kdr" then delta = string.format("%+.2f", cur - prev)
			else delta = (cur > prev and "+" or "") .. Num(cur - prev) end
		end
		t:SetTrend(dir, good, delta)
		if history then
			local vals = {}
			for i, h in ipairs(history) do
				local v = def.val(h.sum, h.extra)
				if h.sum.n == 0 and def.key ~= "honor" and def.key ~= "rank" then v = nil end
				vals[i] = v
			end
			t:SetSpark(vals)
			if t.ribbon then
				local tw = (t.title:GetStringWidth() or 100) + 22
				t.ribbon:SetWidth(math.min(tw, t:GetWidth() - (dir and 86 or 28)))
			end
		end
		if intro then
			FadeIn(t, 0.06 + ti * 0.05)
			if cur then CountUp(t.value, cur, def.fmt, 0.8, 0.1 + ti * 0.05) end
		end
	end
end

-- =====================================================================
-- History tab
-- =====================================================================
-- History list only: 1,000,000 and up as "1.23M" so it fits the column (scoreboard + Export keep full numbers)
local function ShortNum(n)
	if n and n >= 1000000 then return string.format("%.2fM", n / 1000000) end
	return Num(n)
end

local ROWS, ROW_H = 22, 21
local TOP = 32 -- filter bar height
local ARROW_GAP = 14 -- room for the sort arrow
-- { header, width, justify, sort key }
local COLS = {
	{ "Date", 100, "LEFT", function(m) return m.t end },
	{ "Battleground", 124, "LEFT", function(m) return m.map or "" end },
	{ "Character", 116, "LEFT", function(m) return m.name or "" end },
	{ "Result", 62, "CENTER", function(m) return m.result == "W" and 2 or (m.result == "D" and 1 or 0) end },
	{ "KB", 44, "RIGHT", function(m) return m.kb or 0 end },
	{ "HK", 48, "RIGHT", function(m) return m.hk or 0 end },
	{ "Deaths", 62, "RIGHT", function(m) return m.deaths or 0 end },
	{ "Damage", 78, "RIGHT", function(m) return m.dmg or 0 end },
	{ "Healing", 76, "RIGHT", function(m) return m.heal or 0 end },
	{ "Honor", 64, "RIGHT", function(m) return m.honor or 0 end },
	{ "Rep", 76, "RIGHT", function(m) local r = RepInfo(m) return r and r.total or -1e9 end },
	{ "Length", 70, "RIGHT", function(m) return m.duration or 0 end },
}

local function MakeRow(parent, y, font)
	local row = CreateFrame("Button", nil, parent)
	row:SetPoint("TOPLEFT", 0, y)
	row:SetSize(W - 40, ROW_H)
	row.cells = {}
	local x = 6
	for i, c in ipairs(COLS) do
		local fs = Text(row, font or "GameFontHighlightSmall")
		fs:SetPoint("LEFT", x, 0)
		fs:SetWidth(c[2] - (c[3] == "LEFT" and 6 or ARROW_GAP + 4))
		fs:SetJustifyH(c[3])
		fs:SetWordWrap(false)
		row.cells[i] = fs
		if War() and c[1] == "Result" then
			row.pill = Pill(row, 15)
			row.pill:SetPoint("CENTER", row, "LEFT", x + (c[2] - ARROW_GAP) / 2, 0)
			fs:Hide()
		end
		x = x + c[2]
	end
	return row
end

-- Small reusable pick list (used for the battleground filter).
local pick
local function ShowPick(anchor, entries, selected, onPick, width)
	if not pick then
		pick = Box(UIParent, 0.07, 0.08, 0.11, 0.98, 0.35)
		if War() then pick:SetBackdropColor(0.07, 0.055, 0.04, 0.98); local hi = Metal().hi; pick:SetBackdropBorderColor(hi[1], hi[2], hi[3], 1) end
		pick:SetFrameStrata("DIALOG"); pick:SetClampedToScreen(true); pick:EnableMouse(true)
		pick.items = {}
		pick:Hide()
	end
	if pick:IsShown() and pick.anchor == anchor then pick:Hide() return end
	pick.anchor = anchor
	width = width or 240
	local itemH = 24
	for i, e in ipairs(entries) do
		local it = pick.items[i]
		if not it then
			it = CreateFrame("Button", nil, pick)
			it:SetPoint("TOPLEFT", 4, -4 - (i - 1) * itemH)
			local hlt = it:CreateTexture(nil, "HIGHLIGHT"); hlt:SetAllPoints(); hlt:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.18)
			it.sel = it:CreateTexture(nil, "BACKGROUND"); it.sel:SetAllPoints(); it.sel:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.10)
			it.icon = it:CreateTexture(nil, "ARTWORK"); it.icon:SetSize(16, 16); it.icon:SetPoint("LEFT", 6, 0)
			it.text = Text(it, "GameFontHighlightSmall"); it.text:SetPoint("LEFT", 28, 0); it.text:SetJustifyH("LEFT"); it.text:SetWordWrap(false)
			it.count = Text(it, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3]); it.count:SetPoint("RIGHT", -6, 0)
			pick.items[i] = it
		end
		it:SetSize(width - 8, itemH)
		it.text:SetWidth(width - 110)
		it.text:SetText(e.label)
		it.count:SetText(e.count and (e.count .. " played") or "")
		if e.icon then
			it.icon:SetTexture("Interface\\Icons\\" .. e.icon); it.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93); it.icon:Show()
		else it.icon:Hide() end
		it.sel:SetShown(selected == e.key)
		it:SetScript("OnClick", function() pick:Hide(); onPick(e.key) end)
		it:Show()
	end
	for i = #entries + 1, #pick.items do pick.items[i]:Hide() end
	pick:SetSize(width, #entries * itemH + 8)
	pick:ClearAllPoints()
	pick:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -2)
	pick:Show()
end

local function HistoryIsDefault(p)
	return not p.mapFilter and not p.resultFilter and p.sortCol == 1 and not p.sortAsc
end

-- Matches as shown on the History tab: character filter + battleground/result filters, sorted.
local function HistoryList(p)
	local list = {}
	for _, m in ipairs(Filtered()) do
		if (not p.mapFilter or m.map == p.mapFilter) and (not p.resultFilter or m.result == p.resultFilter) then
			list[#list + 1] = m
		end
	end
	local key = COLS[p.sortCol][4]
	table.sort(list, function(a, b)
		local va, vb = key(a), key(b)
		if va == vb then return a.t > b.t end
		if p.sortAsc then return va < vb end
		return va > vb
	end)
	return list
end

local function BuildHistory(p)
	p.sortCol, p.sortAsc = 1, false

	-- filter bar
	p.mapBtn = FilterButton(p, "All Battlegrounds", 200, 24, true)
	p.mapBtn:SetPoint("TOPLEFT", TopIndent(), 0)
	p.mapBtn:SetScript("OnClick", function(self)
		local entries = { { key = nil, label = "All Battlegrounds" } }
		for _, g in ipairs(S.GroupBy(Filtered(), function(m) return m.map end)) do
			entries[#entries + 1] = { key = g.key, label = g.key, count = g.n, icon = MapIcon(g.key) }
		end
		ShowPick(self, entries, p.mapFilter, function(key) p.mapFilter = key; p.offset = 0; BGS.Refresh() end, 260)
	end)
	p.resBtns = {}
	local prev = p.mapBtn
	for _, def in ipairs({ { nil, "All Results" }, { "W", "Wins" }, { "L", "Losses" } }) do
		local b = FilterButton(p, def[2], def[1] and 80 or 104, 24)
		b:SetPoint("LEFT", prev, "RIGHT", def[1] == nil and 12 or 4, 0)
		b:SetScript("OnClick", function() p.resultFilter = def[1]; p.offset = 0; BGS.Refresh() end)
		b.key = def[1]
		p.resBtns[#p.resBtns + 1] = b
		prev = b
	end
	p.summary = Text(p, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
	p.summary:SetPoint("LEFT", prev, "RIGHT", 14, 0)
	p.resetView = ActionButton(p, "Reset View", 110, 24)
	p.resetView:SetPoint("TOPRIGHT", 0, 0)
	p.resetView:SetScript("OnClick", function()
		p.mapFilter, p.resultFilter, p.sortCol, p.sortAsc, p.offset = nil, nil, 1, false, 0
		BGS.Refresh()
	end)

	-- sortable header
	p.heads = {}
	local x = 0
	for i, c in ipairs(COLS) do
		local h = CreateFrame("Button", nil, p)
		h:SetPoint("TOPLEFT", x, -TOP)
		h:SetSize(c[2], ROW_H)
		h.text = Text(h, "GameFontNormalSmall")
		h.text:SetJustifyH(c[3])
		h.text:SetText(c[1])
		h.arrow = h:CreateTexture(nil, "OVERLAY")
		h.arrow:SetSize(12, 12)
		-- The arrow always sits just right of the header text. Right/center columns keep a gap for it,
		-- and their cells use the same gap, so numbers stay lined up under the header text.
		if c[3] == "RIGHT" then
			-- right edge lines up with the numbers below; no fixed width, so the label never truncates
			h.text:SetPoint("RIGHT", h, "LEFT", c[2] - ARROW_GAP + 2, 0)
		else
			h.text:SetPoint("LEFT", 6, 0)
			-- centered headers (Result) keep their natural width so the label never truncates
		end
		h.arrow:SetPoint("LEFT", h.text, "RIGHT", 1, -2)
		local hlt = h:CreateTexture(nil, "HIGHLIGHT"); hlt:SetAllPoints(); hlt:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.10)
		h:SetScript("OnClick", function()
			if p.sortCol == i then p.sortAsc = not p.sortAsc
			else
				p.sortCol = i
				p.sortAsc = (c[3] == "LEFT" and i ~= 1) -- text columns start A-Z, numbers and dates start highest/newest
			end
			p.offset = 0
			BGS.Refresh()
		end)
		p.heads[i] = h
		x = x + c[2]
	end
	if War() then
		local band = p:CreateTexture(nil, "BACKGROUND", nil, 1)
		band:SetPoint("TOPLEFT", 0, -TOP); band:SetSize(W - 40, ROW_H)
		VGrad(band, { 0.16, 0.12, 0.08, 0.95 }, { 0.07, 0.05, 0.035, 0.95 })
	end
	local line = p:CreateTexture(nil, "ARTWORK")
	line:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.5)
	line:SetPoint("TOPLEFT", 0, -TOP - ROW_H)
	line:SetSize(W - 40, 1)
	p.rows = {}
	for i = 1, ROWS do
		local row = MakeRow(p, -TOP - ROW_H - 2 - (i - 1) * ROW_H)
		local bg = row:CreateTexture(nil, "BACKGROUND")
		bg:SetAllPoints()
		if War() then bg:SetColorTexture(0.95, 0.80, 0.55, i % 2 == 0 and 0.045 or 0)
		else bg:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.03 or 0) end
		local hlt = row:CreateTexture(nil, "HIGHLIGHT")
		hlt:SetAllPoints()
		hlt:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.12)
		row:SetScript("OnClick", function(self) if self.match then BGS.ShowMatch(self.match) end end)
		p.rows[i] = row
	end
	p.offset = 0
	p:EnableMouseWheel(true)
	p:SetScript("OnMouseWheel", function(self, delta)
		self.offset = math.max(0, math.min((self.total or 0) - ROWS, self.offset - delta * 3))
		BGS.Refresh()
	end)
	p:HookScript("OnHide", function() if pick then pick:Hide() end end)
	p.footer = Text(p, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
	p.resetBtn = ActionButton(p, "Reset Data", 110, 22)
	p.resetBtn:SetPoint("BOTTOMRIGHT", 0, -4)
	p.resetBtn:SetScript("OnClick", function() BGS.ConfirmReset() end)
	p.exportBtn = ActionButton(p, "Export", 110, 22)
	p.exportBtn:SetPoint("RIGHT", p.resetBtn, "LEFT", -8, 0)
	p.exportBtn:SetScript("OnClick", function()
		local view = HistoryList(p)
		table.sort(view, function(a, b) return a.t < b.t end)
		BGS.ShowExport(view, not HistoryIsDefault(p) and "current History filters" or nil)
	end)
	-- Horde: lift the footer above the gnome skull in the bottom-left corner
	local horde = War() and FacKey() == "Horde"
	p.footer:SetPoint("BOTTOMLEFT", 4, horde and 16 or 0)
	p.footer:SetWidth(620); p.footer:SetJustifyH("LEFT"); p.footer:SetWordWrap(false)
	p.empty = Text(p, "GameFontDisable")
	p.empty:SetPoint("CENTER")

	-- match detail overlay
	local d = Box(p, 0.07, 0.08, 0.11, 1)
	d:SetAllPoints()
	d:SetFrameLevel(p:GetFrameLevel() + 10)
	d:EnableMouse(true)
	d:Hide()
	p.detail = d
	if War() then
		d:SetBackdropColor(0.065, 0.05, 0.035, 1); local hi = Metal().hi; d:SetBackdropBorderColor(hi[1] * 0.6, hi[2] * 0.6, hi[3] * 0.6, 1)
		d.art = d:CreateTexture(nil, "BACKGROUND", nil, 1)
		d.art:SetPoint("TOPLEFT", 1, -1); d.art:SetPoint("TOPRIGHT", -1, -1); d.art:SetHeight(120)
		d.art:SetAlpha(0.8)
		d.artShade = d:CreateTexture(nil, "BACKGROUND", nil, 2)
		d.artShade:SetAllPoints(d.art)
		VGrad(d.artShade, { 0.065, 0.05, 0.035, 0 }, { 0.065, 0.05, 0.035, 1 })
	end
	d.back = ActionButton(d, "< Back", 80, 22)
	d.back:SetPoint("TOPLEFT", 8 + TopIndent(), -8)
	d:SetScript("OnShow", function() p.resetBtn:Hide(); p.exportBtn:Hide() end)
	d:SetScript("OnHide", function() p.resetBtn:Show(); p.exportBtn:Show() end)
	d.back:SetScript("OnClick", function() d:Hide() end)
	d.title = Text(d, "GameFontNormalLarge")
	d.title:SetPoint("LEFT", d.back, "RIGHT", 12, 0)
	d.sub = Text(d, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
	d.sub:SetPoint("TOPLEFT", d.back, "BOTTOMLEFT", 0, -8)
	-- battleground reputation for this match, top right (v2.1)
	d.rep = Text(d, "GameFontNormal")
	d.rep:SetPoint("TOPRIGHT", -14, -12)
	d.rep:SetJustifyH("RIGHT"); d.rep:SetWordWrap(false)
	d.scrollHint = Text(d, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
	d.scrollHint:SetPoint("BOTTOMRIGHT", -12, 6)
	d:EnableMouseWheel(true)
	d:SetScript("OnMouseWheel", function(self, delta)
		if not self.match then return end
		local n = #(self.match.players or {})
		local off = math.max(0, math.min(n - 21, (self.offset or 0) - delta * 3))
		if off ~= (self.offset or 0) then self.offset = off; BGS.ShowMatch(self.match, true) end
	end)
	if War() then
		d.pill = Pill(d, 16); d.pill:SetPoint("LEFT", d.title, "RIGHT", 10, 0)
		local band = d:CreateTexture(nil, "BACKGROUND", nil, 3)
		band:SetPoint("TOPLEFT", 8, -62); band:SetSize(W - 56, 21)
		VGrad(band, { 0.16, 0.12, 0.08, 0.95 }, { 0.07, 0.05, 0.035, 0.95 })
	end
	d.rows = {}
	for i = 0, 21 do
		local row = CreateFrame("Frame", nil, d)
		row:SetPoint("TOPLEFT", 8, -62 - i * 21)
		row:SetSize(W - 56, 21)
		row.bg = row:CreateTexture(nil, "BACKGROUND")
		row.bg:SetAllPoints()
		row.cells = {}
		-- three objective columns: Darkspear Islands has flags and bases
		local widths = { 220, 44, 44, 56, 84, 84, 64, 99, 99, 99 }
		local x = 6
		if War() and i > 0 then
			row.fac = row:CreateTexture(nil, "ARTWORK")
			row.fac:SetSize(14, 14); row.fac:SetPoint("LEFT", 4, 0)
			x = 22
			widths = { 204, 44, 44, 56, 84, 84, 64, 99, 99, 99 }
		elseif War() then
			x = 22; widths = { 204, 44, 44, 56, 84, 84, 64, 99, 99, 99 }
		end
		for c, w in ipairs(widths) do
			local fs = Text(row, i == 0 and "GameFontNormalSmall" or "GameFontHighlightSmall")
			fs:SetPoint("LEFT", x, 0)
			fs:SetWidth(w - 6)
			fs:SetJustifyH(c == 1 and "LEFT" or "RIGHT")
			fs:SetWordWrap(false)
			row.cells[c] = fs
			x = x + w
		end
		d.rows[i] = row
	end
end

local function RowValues(m)
	local res = m.result == "W" and "|cff40ff40Win|r" or (m.result == "D" and "Draw" or "|cffff5050Loss|r")
	local r = RepInfo(m)
	local repText = ""
	if r then
		local fc = FAC_COLOR[m.faction] or FAC_COLOR.Alliance
		-- lift the faction color so it reads on the dark rows
		repText = string.format("|cff%02x%02x%02x%s%s|r", math.min(255, (fc[1] * 0.6 + 0.4) * 255),
			math.min(255, (fc[2] * 0.6 + 0.4) * 255), math.min(255, (fc[3] * 0.6 + 0.4) * 255),
			r.total >= 0 and "+" or "", Num(r.total))
	end
	return {
		date("%m/%d %H:%M", m.t), m.map or "?", BGS.ClassText(m.class, BGS.Short(m.name)), res,
		Num(m.kb), Num(m.hk), Num(m.deaths), ShortNum(m.dmg), ShortNum(m.heal), Num(m.honor), repText, Dur(m.duration),
	}
end

local function RefreshHistory(p)
	local list = HistoryList(p)
	local n = #list
	p.total = n
	p.offset = math.max(0, math.min(p.offset or 0, n - ROWS))
	local anyAtAll = #Filtered() > 0
	p.empty:SetText(anyAtAll and "No matches fit these filters.  (Reset View)" or "No battlegrounds recorded yet. Play one and it will show up here.")
	p.empty:SetShown(n == 0)
	for i, row in ipairs(p.rows) do
		local m = list[p.offset + i]
		row.match = m
		if m then
			local v = RowValues(m)
			for c, fs in ipairs(row.cells) do fs:SetText(v[c]) end
			if row.pill then ResultPill(row.pill, m.result) end
			row:Show()
		else
			row:Hide()
		end
	end
	-- filter bar + header state
	p.mapBtn.text:SetText(p.mapFilter or "All Battlegrounds")
	p.mapBtn:SetActive(p.mapFilter ~= nil)
	for _, b in ipairs(p.resBtns) do b:SetActive(b.key == p.resultFilter) end
	local s = S.Summary(list)
	p.summary:SetText(n > 0 and string.format("%d matches  -  %d-%d  (%s)", n, s.wins, s.losses, Pct(s.winRate)) or "")
	local default = HistoryIsDefault(p)
	p.resetView:SetEnabled(not default)
	p.resetView:SetAlpha(default and 0.4 or 1)
	for i, h in ipairs(p.heads) do
		if i == p.sortCol then
			h.arrow:SetTexture(p.sortAsc and "Interface\\Buttons\\Arrow-Up-Up" or "Interface\\Buttons\\Arrow-Down-Up")
			h.arrow:SetVertexColor(GOLD[1], GOLD[2], GOLD[3])
			h.arrow:Show()
			h.text:SetTextColor(1, 0.9, 0.6)
		else
			h.arrow:Hide()
			h.text:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
		end
	end
	p.footer:SetText(n > 0 and string.format("%d-%d of %d  -  click a match for its scoreboard, a column header to sort",
		p.offset + 1, math.min(n, p.offset + ROWS), n) or "")
end

function BGS.ShowMatch(m, keepScroll)
	local p = panels.history
	if not p then return end
	if not m.players then
		BGS.Print("the full scoreboard isn't kept for older matches (only the last " .. (BGS.KEEP_SCOREBOARDS or 200) .. ").")
		return
	end
	local d = p.detail
	if not keepScroll or d.match ~= m then d.offset = 0 end
	d.match = m
	local ri = RepInfo(m)
	if ri then
		local fc = FAC_COLOR[m.faction] or FAC_COLOR.Alliance
		d.rep:SetText(ri.line)
		d.rep:SetTextColor(fc[1] * 0.55 + 0.45, fc[2] * 0.55 + 0.45, fc[3] * 0.55 + 0.45)
		d.rep:Show()
	else
		d.rep:Hide()
	end
	local res = m.result == "W" and "|cff40ff40Win|r" or (m.result == "D" and "Draw" or "|cffff5050Loss|r")
	if d.pill then
		d.title:SetText(m.map or "?")
		ResultPill(d.pill, m.result)
		local art = MapArt(m.map)
		if not (art and pcall(d.art.SetTexture, d.art, art)) then d.art:SetTexture(nil) end
		CoverCrop(d.art, W - 58, 120, 2, 0.5, 0.4)
	else
		d.title:SetText(string.format("%s  -  %s", m.map or "?", res))
	end
	d.sub:SetText(string.format("%s  -  match %s  -  queue %s  -  %s, level %s%s",
		date("%b %d %H:%M", m.t), Dur(m.duration), Dur(m.queue), BGS.Short(m.name), tostring(m.level or "?"),
		m.spec and ("  -  " .. m.spec .. (m.talents and (" (" .. m.talents .. ")") or "")) or ""))
	-- objective columns
	local objIDs = {}
	for id in pairs(m.objNames or {}) do objIDs[#objIDs + 1] = id end
	table.sort(objIDs)
	local function ObjHead(k) return objIDs[k] and (m.objNames[objIDs[k]] or "") or "" end
	local head = { "Player", "KB", "HK", "Deaths", "Damage", "Healing", "Honor", ObjHead(1), ObjHead(2), ObjHead(3) }
	for c, fs in ipairs(d.rows[0].cells) do fs:SetText(head[c]) end
	local players = {}
	for i, r in ipairs(m.players or {}) do players[i] = r end
	local myFaction = (m.faction == "Horde") and 0 or 1
	table.sort(players, function(a, b)
		if a.faction ~= b.faction then return a.faction == myFaction end
		return (a.honor or 0) + (a.kb or 0) * 10 > (b.honor or 0) + (b.kb or 0) * 10
	end)
	local off = d.offset or 0
	d.scrollHint:SetText(#players > 21 and string.format("%d-%d of %d players  -  scroll for more", off + 1, math.min(#players, off + 21), #players) or "")
	for i = 1, 21 do
		local row, r = d.rows[i], players[off + i]
		if r then
			local mine = r.name == m.name
			if row.fac then
				local fk = r.faction == 0 and "Horde" or "Alliance"
				local fc = FAC_COLOR[fk]
				row.bg:SetColorTexture(fc[1], fc[2], fc[3], mine and 0.30 or 0.10)
				if not SetAtlasSafe(row.fac, fk .. "Symbol") then row.fac:SetTexture("Interface\\Icons\\" .. (fk == "Horde" and "INV_BannerPVP_01" or "INV_BannerPVP_02")) end
			else
				row.bg:SetColorTexture(r.faction == 0 and 0.6 or 0.2, 0.2, r.faction == 1 and 0.6 or 0.2, mine and 0.35 or 0.12)
			end
			local v = { BGS.ClassText(r.class, r.name) .. (r.healer and " |cff66ff99+|r" or ""),
				Num(r.kb), Num(r.hk), Num(r.deaths), Num(r.dmg), Num(r.heal), Num(r.honor),
				objIDs[1] and Num(r.obj and r.obj[objIDs[1]]) or "", objIDs[2] and Num(r.obj and r.obj[objIDs[2]]) or "",
				objIDs[3] and Num(r.obj and r.obj[objIDs[3]]) or "" }
			for c, fs in ipairs(row.cells) do fs:SetText(v[c]) end
			row:Show()
		else
			row:Hide()
		end
	end
	d:Show()
end

-- =====================================================================
-- Records tab
-- =====================================================================
local SUBTABS = { { "favorites", "Favorites" }, { "bests", "Personal Bests" }, { "lifetime", "Lifetime" }, { "objectives", "Objectives" } }

local function BuildRecords(p)
	-- sub-tabs
	p.subBtns = {}
	local x = TopIndent()
	for _, def in ipairs(SUBTABS) do
		local b = FilterButton(p, def[2], 140, 24)
		b:SetPoint("TOPLEFT", x, 0)
		b:SetScript("OnClick", function() if p.sub ~= def[1] then BGS.warIntro = true end; p.sub = def[1]; BGS.Refresh() end)
		p.subBtns[def[1]] = b
		x = x + 148
	end
	p.sub = "favorites"
	local top = -34
	local areaH = 564 + top

	-- Favorites: hero (most played character) + 2x3 cards
	local fav = CreateFrame("Frame", nil, p)
	fav:SetPoint("TOPLEFT", 0, top); fav:SetSize(PW, areaH)
	fav.hero = Hero(fav, 260, areaH)
	fav.hero:SetPoint("TOPLEFT")
	fav.cards = {}
	local cw, ch = 288 + WIDEN / 2, math.floor((areaH - 24) / 3)
	for i = 1, 6 do
		local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
		local c = Card(fav, cw, ch, 60)
		c:SetPoint("TOPLEFT", 272 + col * (cw + 12), -row * (ch + 12))
		fav.cards[i] = c
	end
	p.fav = fav

	-- Personal bests: 3x4 grid of clickable cards
	local bests = CreateFrame("Frame", nil, p)
	bests:SetPoint("TOPLEFT", 0, top); bests:SetSize(PW, areaH)
	bests.cards = {}
	local bw, bh = math.floor((PW - 24) / 3), math.floor((areaH - 36) / 4)
	for i = 1, 12 do
		local col, row = (i - 1) % 3, math.floor((i - 1) / 3)
		local c = Card(bests, bw, bh, 48)
		c:SetPoint("TOPLEFT", col * (bw + 12), -row * (bh + 12))
		bests.cards[i] = c
	end
	p.bests = bests

	-- Objectives: one card per battleground objective seen (flags, bases, towers, graveyards...)
	local objs = CreateFrame("Frame", nil, p)
	objs:SetPoint("TOPLEFT", 0, top); objs:SetSize(PW, areaH)
	objs.cards = {}
	for i = 1, 12 do
		local col, row = (i - 1) % 3, math.floor((i - 1) / 3)
		local c = Card(objs, bw, bh, 48)
		c:SetPoint("TOPLEFT", col * (bw + 12), -row * (bh + 12))
		objs.cards[i] = c
	end
	objs.empty = Text(objs, "GameFontHighlight", DIM[1], DIM[2], DIM[3])
	objs.empty:SetJustifyH("CENTER")
	objs.empty:SetPoint("CENTER", 0, 40); objs.empty:SetWidth(560)
	objs.empty:SetText("No objective stats yet.\nFlag captures, bases, towers and graveyards show up here after your first match on each battleground.")
	p.objs = objs

	-- Lifetime: hero (record + win/loss bar) + 2x4 cards
	local life = CreateFrame("Frame", nil, p)
	life:SetPoint("TOPLEFT", 0, top); life:SetSize(PW, areaH)
	life.hero = Hero(life, 260, areaH)
	life.hero:SetPoint("TOPLEFT")
	life.cards = {}
	local lh = math.floor((areaH - 36) / 4)
	for i = 1, 8 do
		local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
		local c = Card(life, cw, lh, 48)
		c:SetPoint("TOPLEFT", 272 + col * (cw + 12), -row * (lh + 12))
		life.cards[i] = c
	end
	p.life = life
end

local function MatchRef(m) return m and string.format("%s, %s", m.map or "?", date("%b %d", m.t)) or "" end
local function Played(g) return string.format("%d played, %s won", g.n, Pct(g.winRate)) end
local function ClassName(token) return (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[token]) or token end
local function ClassRGB(token) local r, g, b = BGS.ClassColor(token) return { r, g, b } end

local TIME_SLOTS = {
	{ 5, 12, "Mornings", "5am - noon" }, { 12, 17, "Afternoons", "noon - 5pm" },
	{ 17, 22, "Evenings", "5pm - 10pm" }, { 22, 29, "Late nights", "10pm - 5am" },
}
local function TimeSlot(t)
	local h = tonumber(date("%H", t))
	if h < 5 then h = h + 24 end
	for i, s in ipairs(TIME_SLOTS) do if h >= s[1] and h < s[2] then return i end end
	return 4
end

local function RefreshFavorites(f, list)
	local mapKey = function(m) return m.map end
	local mostChar = S.MostPlayed(list, function(m) return m.char end)
	local hero = f.hero
	if mostChar then
		local last = mostChar.list[#mostChar.list]
		local s = S.Summary(mostChar.list)
		BGS.SetClassIcon(hero.icon, last.class)
		hero.icon:SetDesaturated(false)
		hero.name:SetText(BGS.ClassText(last.class, BGS.Short(last.name)))
		hero.sub:SetText("Most Played Character")
		hero.spec:SetText(TopSpec(mostChar.list))
		local a = ClassRGB(last.class)
		hero:SetAccent(a[1], a[2], a[3], 1)
		local sg = S.MostPlayed(mostChar.list, function(m) return m.spec end)
		hero:SetArt(SpecArt(last.class, sg and sg.key))
		hero:SetLines({
			{ Num(s.n), "Matches", string.format("%d wins, %d losses", s.wins, s.losses) },
			{ Pct(s.winRate), "Win rate", s.bestWin > 0 and ("best streak " .. s.bestWin) or nil },
			{ Hours(s.inBG > 0 and s.inBG or s.duration), "Time in battlegrounds", s.isHealer and (Num(s.heal) .. " healing done") or (Num(s.dmg) .. " damage done") },
		})
	else
		hero.icon:SetTexture("Interface\\Icons\\" .. FactionIcon()); hero.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93); hero.icon:SetDesaturated(true)
		hero.name:SetText("No matches yet"); hero.sub:SetText("Most Played Character")
		hero.spec:SetText("")
		hero:SetAccent(GOLD[1], GOLD[2], GOLD[3], 0.4)
		hero:SetArt(nil)
		hero:SetLines({})
	end

	local mostBG = S.MostPlayed(list, mapKey)
	local winBG = S.ByWinRate(list, mapKey, 3)
	local nemBG = S.ByWinRate(list, mapKey, 3, true)
	if nemBG and winBG and nemBG.key == winBG.key then nemBG = nil end
	local mostClass = S.MostPlayed(list, function(m) return m.class end)
	local bestClass = S.ByWinRate(list, function(m) return m.class end, 5)
	local slot = S.MostPlayed(list, function(m) return TimeSlot(m.t) end)

	local function mapCard(label, g, accent, emptyNote)
		if not g then return { icon = "INV_Misc_Map_01", value = "-", label = label, detail = emptyNote, empty = true } end
		return { icon = MapIcon(g.key), value = g.key, label = label, detail = Played(g), accent = accent,
			quality = accent == GOLD and "epic" or nil, art = MapArt(g.key) }
	end
	local function classCard(label, g, emptyNote)
		if not g then return { icon = FactionIcon(), value = "-", label = label, detail = emptyNote, empty = true } end
		return { class = g.key, value = BGS.ClassText(g.key, ClassName(g.key)), label = label, detail = Played(g), accent = ClassRGB(g.key) }
	end
	local cards = {
		mapCard("Most played battleground", mostBG, GOLD),
		mapCard("Winningest battleground", winBG, GOOD, "needs 3+ matches on a map"),
		classCard("Most played class", mostClass),
		mapCard("Nemesis battleground", nemBG, BAD, "needs 3+ matches on two maps"),
		classCard("Best class", bestClass, "needs 5+ matches on a class"),
		slot and { icon = "INV_Misc_PocketWatch_02", value = TIME_SLOTS[slot.key][3], label = "Favorite time to play",
			detail = TIME_SLOTS[slot.key][4] .. "\n" .. Played(slot), accent = { 0.55, 0.65, 1 } }
			or { icon = "INV_Misc_PocketWatch_02", value = "-", label = "Favorite time to play", empty = true },
	}
	for i, c in ipairs(f.cards) do c:Set(cards[i]) end
end

local BEST_DEFS = {
	{ "Most killing blows", "kb", "Ability_Rogue_Eviscerate" },
	{ "Most honorable kills", "hk", "Ability_Warrior_DecisiveStrike" },
	{ "Most honor", "honor", "INV_Misc_Coin_01" },
	{ "Most damage", "dmg", "Spell_Fire_Fireball02" },
	{ "Most healing", "heal", "Spell_Holy_FlashHeal" },
	{ "Most rank points", "rankPts", "Ability_Warrior_Challange" },
	{ "Most flag captures", function(m) return m.obj and m.obj[42] end, "FLAG" },
	{ "Most flag returns", function(m) return m.obj and m.obj[44] end, "Ability_Rogue_Sprint" },
	{ "Fastest win", "duration", "INV_Misc_PocketWatch_01", true, function(m) return m.result == "W" end, Dur },
	{ "Longest match", "duration", "Spell_Holy_BorrowedTime", false, nil, Dur },
	{ "Longest win streak", "STREAK_W", "Spell_Holy_BlessingOfStrength" },
	{ "Tilt meter", "STREAK_L", "Spell_Shadow_DeathScream" },
}

local function RefreshBests(f, list)
	local st = S.Streaks(list)
	local flag = PlayerFaction() == "Horde" and "INV_BannerPVP_01" or "INV_BannerPVP_02"
	for i, def in ipairs(BEST_DEFS) do
		local label, field, icon, low, pred, fmt = def[1], def[2], def[3], def[4], def[5], def[6]
		if icon == "FLAG" then icon = flag end
		local d
		if field == "STREAK_W" or field == "STREAK_L" then
			local n = field == "STREAK_W" and st.bestWin or st.bestLoss
			d = { icon = icon, label = label, value = n > 0 and (n .. (field == "STREAK_W" and " wins" or " losses")) or "-",
				detail = field == "STREAK_L" and "longest losing streak" or "in a row", empty = n == 0,
				accent = field == "STREAK_L" and BAD or GOOD }
		else
			local v, m = S.Record(list, field, low, pred)
			if v and v == 0 and not low then v = nil end
			d = { icon = icon, label = label, value = v and (fmt or Num)(v) or "-", detail = v and ((not BGS.filterChar and m.name) and (BGS.ClassText(m.class, BGS.Short(m.name)) .. "\n" .. (m.map or "?")) or (m.map or "?")) or "no record yet",
				stamp = v and m and date("%b %d, %Y", m.t) or nil, art = v and m and MapArt(m.map) or nil,
				match = (v and m and m.players) and m or nil, empty = not v, accent = GOLD, quality = "legendary" }
		end
		f.cards[i]:Set(d)
	end
end

local function RefreshLifetime(f, list)
	local s = S.Summary(list)
	local hero = f.hero
	local faction = PlayerFaction()
	hero.icon:SetTexture("Interface\\Icons\\" .. (faction == "Horde" and "INV_BannerPVP_01" or "INV_BannerPVP_02"))
	hero.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	hero.icon:SetDesaturated(s.n == 0)
	hero.name:SetText(s.n > 0 and string.format("|cff4de659%d|r - |cffff5a4d%d|r", s.wins, s.losses) or "No matches yet")
	hero.sub:SetText("Lifetime Record")
	hero.spec:SetText("")
	hero:SetAccent(GOLD[1], GOLD[2], GOLD[3], 1)
	-- your faction's crest faded behind the top of the card (War Table skin)
	hero:SetArt("Interface\\Timer\\" .. FacKey() .. "-Logo", { 0.12, 0.88, 0.08, 0.84 })
	if hero.art then hero.art:SetAlpha(0.3) end
	if s.n > 0 then hero.bar:SetValue(s.wins / s.n); hero.bar:Show() else hero.bar:Hide() end
	local cur = s.current and string.format("%d %s", s.current.n, s.current.type == "W" and "wins" or "losses")
	hero:SetLines({
		{ Pct(s.winRate), "Win rate", s.n > 0 and (Num(s.n) .. " matches") or nil },
		{ cur or "-", "Current streak", s.bestWin > 0 and ("best: " .. s.bestWin .. " wins") or nil },
		{ Hours(s.inBG > 0 and s.inBG or s.duration), "Time in battlegrounds", s.queue > 0 and (Hours(s.queue) .. " in queue") or nil },
	})
	local function per(v) return s.n > 0 and string.format("%.1f per match", v / s.n) or nil end
	local cards = {
		{ icon = "Ability_Rogue_Eviscerate", value = Num(s.kb), label = "Killing blows", detail = per(s.kb) },
		{ icon = "Ability_Warrior_DecisiveStrike", value = Num(s.hk), label = "Honorable kills", detail = per(s.hk) },
		{ icon = "INV_Misc_Bone_HumanSkull_01", value = Num(s.deaths), label = "Deaths", detail = per(s.deaths), accent = BAD },
		{ icon = "Ability_Warrior_BattleShout", value = Num(s.mvp), label = "Led your team", detail = "most KBs, damage or healing on your side", accent = GOOD },
		{ icon = "Spell_Fire_Fireball02", value = Num(s.dmg), label = "Damage done", detail = per(s.dmg) },
		{ icon = "Spell_Holy_FlashHeal", value = Num(s.heal), label = "Healing done", detail = per(s.heal) },
		{ icon = "INV_Misc_Coin_01", value = Num(s.honor), label = "Honor from battlegrounds", detail = per(s.honor) },
		{ icon = "Ability_Warrior_Challange", value = Num(s.rankPts), label = "Rank points from battlegrounds", detail = per(s.rankPts) },
	}
	for i, c in ipairs(f.cards) do
		local d = cards[i]
		d.empty = s.n == 0
		c:Set(d)
	end
end

local function ObjectiveIcon(o)
	local n = (o.name or ""):lower()
	if n:find("return") then return "Ability_Rogue_Sprint" end
	if n:find("flag") or n:find("capture") then return FactionIcon() end
	if n:find("graveyard") then return "Spell_Shadow_AnimateDead" end
	if n:find("mine") then return "INV_Pick_02" end
	if n:find("assault") then return "Ability_Warrior_Charge" end
	if n:find("defend") then return "Ability_Defend" end
	return MapIcon(o.map)
end

local function RefreshObjectives(f, list)
	local objs = S.Objectives(list)
	f.empty:SetShown(#objs == 0)
	for i, c in ipairs(f.cards) do
		local o = objs[i]
		if o then
			local m = o.bestM
			local has = o.best and o.best > 0
			local who = (has and not BGS.filterChar and m.name) and (BGS.ClassText(m.class, BGS.Short(m.name)) .. " - ") or ""
			c:Set({ icon = ObjectiveIcon(o), label = "Most " .. o.name, value = has and Num(o.best) or "-",
				detail = who .. (o.map or "?") .. "\nLifetime " .. Num(o.total) .. string.format(" (%.1f per match)", o.avg),
				stamp = has and m and m.t and date("%b %d, %Y", m.t) or nil,
				match = (has and m and m.players) and m or nil, empty = not has, accent = GOLD, quality = "legendary", art = MapArt(o.map) })
			c:Show()
		else
			c:Hide()
		end
	end
end

local function RefreshRecords(p)
	local list = Filtered()
	for key, b in pairs(p.subBtns) do b:SetActive(key == p.sub) end
	p.fav:SetShown(p.sub == "favorites")
	p.bests:SetShown(p.sub == "bests")
	p.life:SetShown(p.sub == "lifetime")
	p.objs:SetShown(p.sub == "objectives")
	if p.sub == "favorites" then RefreshFavorites(p.fav, list)
	elseif p.sub == "bests" then RefreshBests(p.bests, list)
	elseif p.sub == "objectives" then RefreshObjectives(p.objs, list)
	else RefreshLifetime(p.life, list) end
end

-- =====================================================================
-- Honor & Rank tab
-- =====================================================================
local BuildLab -- defined below

-- ---------- War Table helpers for panels and list rows ----------
-- a panel's gold title moved onto a cloth ribbon (like the cards)
local function TitleRibbon(panel, fs)
	if not War() then return end
	local rb = panel:CreateTexture(nil, "ARTWORK", nil, 2)
	if not SetRibbon(rb, panel) then rb:Hide() return end
	rb:SetPoint("TOPLEFT", -5, -8); rb:SetHeight(20)
	fs:ClearAllPoints(); fs:SetPoint("LEFT", rb, "LEFT", 13, 0)
	do local fnt, _, fl = fs:GetFont(); if fnt then fs:SetFont(fnt, 12, fl) end end
	fs:SetTextColor(1, 0.94, 0.80); fs:SetShadowColor(0, 0, 0, 1); fs:SetShadowOffset(1, -1)
	rb:SetWidth((fs:GetStringWidth() or 120) + 22)
end
-- a round icon inside a tinted metal ring; returns ring texture
local function RoundIcon(parent, icon, size)
	pcall(function()
		local m = parent:CreateMaskTexture()
		m:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
		m:SetAllPoints(icon); icon:AddMaskTexture(m)
	end)
	local ring = parent:CreateTexture(nil, "OVERLAY", nil, 6)
	ring:SetSize(size * 1.3, size * 1.3); ring:SetPoint("CENTER", icon, "CENTER")
	if not (SetAtlasSafe(ring, "Map_Faction_Ring") or SetAtlasSafe(ring, "pvpqueue-rewardring")) then ring:Hide() return nil end
	ring:SetDesaturated(true)
	function ring:Tint(c, dim)
		self:SetVertexColor(math.min(1, c[1] * 1.25 + 0.1), math.min(1, c[2] * 1.25 + 0.1), math.min(1, c[3] * 1.25 + 0.1))
		self:SetAlpha(dim and 0.6 or 1)
	end
	return ring
end
-- battleground list rows (farm list, Lab): warm placard, round icon in a quality ring, map painting
local function WarRow(r)
	if not War() then return end
	animFrames[#animFrames + 1] = r
	r:SetBackdropColor(0.10, 0.078, 0.058, 1); r:SetBackdropBorderColor(WAR_EDGE[1], WAR_EDGE[2], WAR_EDGE[3], 1)
	local ring = RoundIcon(r, r.icon, r.icon:GetWidth())
	if ring then
		-- the refresh code colors iconBorder by quality: send that color to the ring instead
		local orig = r.iconBorder.SetColorTexture
		r.iconBorder.SetColorTexture = function(self, cr, cg, cb, ca)
			ring:Tint({ cr, cg, cb }, (ca or 1) < 1)
			orig(self, 0, 0, 0, 0)
		end
		r.iconBorder:SetColorTexture(0, 0, 0, 0)
	end
	r.art = r:CreateTexture(nil, "BACKGROUND", nil, 2)
	r.art:SetPoint("TOPRIGHT", -1, -1); r.art:SetPoint("BOTTOMRIGHT", -1, 1); r.art:SetWidth(r:GetWidth() * 0.72)
	r.art:SetAlpha(0.5)
	if not ArtFade(r.art, 0.40) then
		local shade = r:CreateTexture(nil, "BACKGROUND", nil, 3)
		shade:SetAllPoints(r.art); shade:SetColorTexture(1, 1, 1, 1)
		if not pcall(function() shade:SetGradient("HORIZONTAL", CreateColor(0.10, 0.078, 0.058, 1), CreateColor(0.10, 0.078, 0.058, 0.3)) end) then shade:SetColorTexture(0.1, 0.078, 0.058, 0.5) end
	end
	function r:SetMap(map)
		local art = MapArt(map)
		if art and pcall(self.art.SetTexture, self.art, art) then CoverCrop(self.art, self:GetWidth() * 0.72, self:GetHeight() - 2, 2, 0.62); self.art:Show() else self.art:Hide() end
	end
end

local function BuildHonor(p)
	-- sub-tabs: Overview | Rank Points Lab | Reputation | Honor Gear
	p.sub = "overview"
	p.subBtns = {}
	local x = TopIndent()
	for _, def in ipairs({ { "overview", "Overview" }, { "lab", "Rank Points Lab" }, { "rep", "Reputation" }, { "gear", "Honor Gear" } }) do
		local b = FilterButton(p, def[2], 132, 24)
		b:SetPoint("TOPLEFT", x, 0)
		b:SetScript("OnClick", function() if p.sub ~= def[1] then BGS.warIntro = true end; p.sub = def[1]; BGS.Refresh() end)
		p.subBtns[def[1]] = b
		x = x + 138
	end
	local ov = CreateFrame("Frame", nil, p)
	ov:SetPoint("TOPLEFT", 0, -34); ov:SetSize(PW, 530)
	p.ov = ov
	local left = Box(ov, 0.1, 0.11, 0.16, 1)
	Inset(left)
	left:SetPoint("TOPLEFT", 0, 0)
	left:SetSize(HALF, 250)
	local right = Box(ov, 0.1, 0.11, 0.16, 1)
	Inset(right)
	right:SetPoint("TOPLEFT", left, "TOPRIGHT", 12, 0)
	right:SetSize(HALF, 530)
	p.left, p.right = left, right

	local t1 = Text(left, "GameFontNormal", GOLD[1], GOLD[2], GOLD[3])
	t1:SetPoint("TOPLEFT", 14, -12); t1:SetText("Honor")
	TitleRibbon(left, t1)
	p.who = Text(p, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
	p.who:SetPoint("TOPRIGHT", p, "TOPRIGHT", 0, -6)
	p.who:SetWidth(PW - TopIndent() - 4 * 138 - 8); p.who:SetJustifyH("RIGHT"); p.who:SetWordWrap(false)
	left.held = Label(left, "Honor held"); left.held:SetPoint("TOPLEFT", 14, -40)
	left.bar = Bar(left, HIN, 20); left.bar:SetPoint("TOPLEFT", 14, -56)
	left.capNote = Text(left, "GameFontHighlightSmall"); left.capNote:SetPoint("TOPLEFT", left.bar, "BOTTOMLEFT", 0, -4)
	left.stats = {}
	for i = 1, 4 do
		local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
		local v = Text(left, "GameFontNormalLarge", 1, 1, 1)
		v:SetPoint("TOPLEFT", 14 + col * 206, -106 - row * 50)
		local l = Label(left, "")
		l:SetWidth(196); l:SetJustifyH("LEFT"); l:SetWordWrap(false)
		v:SetWidth(196); v:SetJustifyH("LEFT"); v:SetWordWrap(false)
		l:SetPoint("TOPLEFT", v, "BOTTOMLEFT", 0, -3)
		left.stats[i] = { v = v, l = l }
	end
	-- Best battleground to farm: its own card under Honor, with a horizontal mini-card per map.
	local farm = Box(ov, 0.1, 0.11, 0.16, 1)
	Inset(farm)
	farm:SetPoint("TOPLEFT", left, "BOTTOMLEFT", 0, -12)
	farm:SetSize(HALF, 530 - 250 - 12)
	p.farm = farm
	local ft = Text(farm, "GameFontNormal", GOLD[1], GOLD[2], GOLD[3])
	ft:SetPoint("TOPLEFT", 14, -12); ft:SetText("Best Battleground to Farm")
	TitleRibbon(farm, ft)
	local fs = Text(farm, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
	fs:SetPoint("TOPRIGHT", -14, -14); fs:SetText("All Time, by Honor per Hour")
	farm.empty = Text(farm, "GameFontDisable")
	farm.empty:SetPoint("CENTER", 0, -10)
	farm.empty:SetText("Play a few battlegrounds to compare them.")
	farm.rows = {}
	for i = 1, 3 do
		local r = CreateFrame("Frame", nil, farm, "BackdropTemplate")
		r:SetBackdrop({ bgFile = WHITE8, edgeFile = WHITE8, edgeSize = 1 })
		r:SetBackdropColor(unpack(main.native and { 0.12, 0.095, 0.07, 1 } or { 0.13, 0.14, 0.19, 1 }))
		r:SetBackdropBorderColor(unpack(main.native and { 0.30, 0.24, 0.17, 1 } or { 0.24, 0.24, 0.28, 1 }))
		r:SetSize(HIN, 68)
		r:SetPoint("TOPLEFT", 14, -40 - (i - 1) * 76)
		r.accent = r:CreateTexture(nil, "ARTWORK")
		r.accent:SetPoint("TOPLEFT", 1, -1); r.accent:SetPoint("BOTTOMLEFT", 1, 1); r.accent:SetWidth(3)
		r.iconBorder = r:CreateTexture(nil, "ARTWORK")
		r.iconBorder:SetSize(48, 48); r.iconBorder:SetPoint("LEFT", 12, 0); r.iconBorder:SetColorTexture(0, 0, 0, 1)
		r.icon = r:CreateTexture(nil, "OVERLAY")
		r.icon:SetSize(44, 44); r.icon:SetPoint("CENTER", r.iconBorder, "CENTER")
		r.name = Text(r, "GameFontNormalLarge", 1, 1, 1)
		r.name:SetPoint("TOPLEFT", r.iconBorder, "TOPRIGHT", 12, -4)
		r.name:SetWidth(160); r.name:SetJustifyH("LEFT"); r.name:SetWordWrap(false)
		r.sub = Text(r, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
		r.sub:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -5)
		r.hph = Text(r, "GameFontNormalLarge", GOLD[1], GOLD[2], GOLD[3])
		r.hph:SetPoint("TOPRIGHT", -14, -14); r.hph:SetJustifyH("RIGHT")
		r.hphL = Text(r, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
		r.hphL:SetPoint("TOPRIGHT", r.hph, "BOTTOMRIGHT", 0, -4); r.hphL:SetText("Per Hour")
		r.pm = Text(r, "GameFontNormalLarge", 1, 1, 1)
		r.pm:SetPoint("TOPRIGHT", -100, -14); r.pm:SetJustifyH("RIGHT")
		r.pmL = Text(r, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
		r.pmL:SetPoint("TOPRIGHT", r.pm, "BOTTOMRIGHT", 0, -4); r.pmL:SetText("Per Match")
		WarRow(r)
		farm.rows[i] = r
	end

	local t3 = Text(right, "GameFontNormal", GOLD[1], GOLD[2], GOLD[3])
	t3:SetPoint("TOPLEFT", 14, -12); t3:SetText("PvP Rank")
	TitleRibbon(right, t3)
	right.rank = Text(right, "GameFontNormalHuge", 1, 1, 1); right.rank:SetPoint("TOPLEFT", 14, -40)
	if War() then
		-- rank insignia in a faction coin with the number badge, like the Weekly seal
		local mt = Metal()
		right.ring = right:CreateTexture(nil, "OVERLAY", nil, 2)
		right.ring:SetSize(60, 60); right.ring:SetPoint("TOPLEFT", 14, -34)
		if not SetAtlasSafe(right.ring, "Map_Faction_Ring") then right.ring:Hide() end
		local disc = right:CreateTexture(nil, "ARTWORK", nil, 1)
		disc:SetSize(48, 48); disc:SetPoint("CENTER", right.ring)
		VGrad(disc, { mt.f1[1] * 1.8, mt.f1[2] * 1.8, mt.f1[3] * 1.8 }, mt.f2)
		pcall(function()
			local m = right:CreateMaskTexture()
			m:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
			m:SetAllPoints(disc); disc:AddMaskTexture(m)
		end)
		right.badge = right:CreateTexture(nil, "OVERLAY", nil, 1)
		right.badge:SetSize(38, 38); right.badge:SetPoint("CENTER", right.ring)
		local mini = CreateFrame("Frame", nil, right)
		mini:SetSize(20, 20); mini:SetPoint("CENTER", right.ring, "TOPRIGHT", -7, -7)
		mini:SetFrameLevel(right:GetFrameLevel() + 3)
		local md = mini:CreateTexture(nil, "ARTWORK"); md:SetAllPoints()
		VGrad(md, { mt.f1[1] * 1.8, mt.f1[2] * 1.8, mt.f1[3] * 1.8 }, mt.f2)
		pcall(function()
			local m2 = mini:CreateMaskTexture()
			m2:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
			m2:SetAllPoints(md); md:AddMaskTexture(m2)
		end)
		right.num = mini:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		right.num:SetPoint("CENTER", md, "CENTER", 0.5, 1); right.num:SetTextColor(1, 1, 1)
		right.num:SetShadowColor(0, 0, 0, 0.8); right.num:SetShadowOffset(0, 0)
		right.rank:ClearAllPoints(); right.rank:SetPoint("TOPLEFT", 88, -40)
	end
	right.rankSub = Label(right, ""); right.rankSub:SetPoint("TOPLEFT", right.rank, "BOTTOMLEFT", 0, -4)
	right.bar = Bar(right, HIN, 20); right.bar:SetPoint("TOPLEFT", 14, -98)
	if War() then local fc = FAC_COLOR[FacKey()]; right.bar.bar:SetStatusBarColor(fc[1], fc[2], fc[3]) end
	right.next = Text(right, "GameFontHighlightSmall"); right.next:SetPoint("TOPLEFT", right.bar, "BOTTOMLEFT", 0, -4)
	right.stats = {}
	for i = 1, 4 do
		local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
		local v = Text(right, "GameFontNormalLarge", 1, 1, 1)
		v:SetPoint("TOPLEFT", 14 + col * 206, -150 - row * 50)
		local l = Label(right, "")
		l:SetWidth(196); l:SetJustifyH("LEFT"); l:SetWordWrap(false)
		v:SetWidth(196); v:SetJustifyH("LEFT"); v:SetWordWrap(false)
		l:SetPoint("TOPLEFT", v, "BOTTOMLEFT", 0, -3)
		right.stats[i] = { v = v, l = l }
	end
	right.cap = Text(right, "GameFontHighlight"); right.cap:SetPoint("TOPLEFT", 14, -262); right.cap:SetWidth(HIN); right.cap:SetJustifyH("LEFT")
	right.proj = Text(right, "GameFontHighlight"); right.proj:SetPoint("TOPLEFT", right.cap, "BOTTOMLEFT", 0, -10); right.proj:SetWidth(HIN); right.proj:SetJustifyH("LEFT")
	right.reward = CreateFrame("Frame", nil, right)
	right.reward:SetSize(HIN, 44); right.reward:SetPoint("BOTTOMLEFT", 14, 40)
	right.reward.icon = right.reward:CreateTexture(nil, "ARTWORK")
	right.reward.icon:SetSize(40, 40); right.reward.icon:SetPoint("LEFT", War() and 6 or 0, 0)
	if War() then local rr = RoundIcon(right.reward, right.reward.icon, 40); if rr then rr:Tint(QUALITY.epic) end end
	right.reward.label = Label(right.reward, "")
	right.reward.label:SetPoint("TOPLEFT", right.reward.icon, "TOPRIGHT", War() and 16 or 10, -4)
	right.reward.text = Text(right.reward, "GameFontHighlight")
	right.reward.text:SetPoint("TOPLEFT", right.reward.label, "BOTTOMLEFT", 0, -4)
	right.note = Text(right, "GameFontDisableSmall"); right.note:SetPoint("BOTTOMLEFT", 14, 12); right.note:SetWidth(HIN); right.note:SetJustifyH("LEFT")
end

local RefreshLab -- defined below
local BuildRep, RefreshRep -- Reputation sub-tab, defined below
local BuildGear, RefreshGear -- Honor Gear sub-tab, defined below

local function RefreshHonor(p)
	for key, b in pairs(p.subBtns) do b:SetActive(key == p.sub) end
	p.ov:SetShown(p.sub == "overview")
	if not p.lab then p.lab = BuildLab(p) end
	p.lab:SetShown(p.sub == "lab")
	if not p.rep then p.rep = BuildRep(p) end
	p.rep:SetShown(p.sub == "rep")
	if not p.gear then p.gear = BuildGear(p) end
	p.gear:SetShown(p.sub == "gear")
	if p.sub == "gear" then
		p.who:SetText("Showing " .. BGS.ClassText(select(2, UnitClass("player")), UnitName("player") or "?") .. "  (marks are per character)")
		RefreshGear(p.gear)
		return
	end
	if p.sub == "rep" then
		p.who:SetText("Showing " .. BGS.ClassText(select(2, UnitClass("player")), UnitName("player") or "?") .. "  (standing is per character)")
		RefreshRep(p.rep)
		return
	end
	if p.sub == "lab" then
		p.who:SetText("All characters  -  capped matches left out")
		RefreshLab(p.lab)
		return
	end
	-- Honor held and rank points belong to the character you're on, so this tab always shows that character.
	local all = BGS.Matches()
	all = S.Filter(all, { char = UnitGUID("player") })
	p.who:SetText("Showing " .. BGS.ClassText(select(2, UnitClass("player")), UnitName("player") or "?") .. "  (the character you're on)")
	local ws = BGS.WeekStart()
	local cur = S.Summary(S.Filter(all, { week = ws }))
	local prev = S.Summary(S.Filter(all, { week = ws - BGS.WEEK }))
	local extra, extraPrev = BGS.WeekExtra(ws), BGS.WeekExtra(ws - BGS.WEEK)
	local left, right = p.left, p.right

	local held, cap = BGS.Currency(BGS.HONOR_ID)
	held, cap = held or 0, (cap and cap > 0) and cap or 25000
	left.bar.bar:SetValue(held / cap)
	left.bar.bar.text:SetText(Num(held) .. " / " .. Num(cap))
	local near = held >= cap * 0.9
	left.bar.bar:SetStatusBarColor(near and 1 or GOLD[1], near and 0.35 or GOLD[2], near and 0.3 or GOLD[3])
	local lost = extra.lostToCap or 0
	if held >= cap then
		left.capNote:SetText("|cffff5050Capped - spend honor! New honor is wasted.|r" .. (lost > 0 and ("  Lost this week: " .. Num(lost)) or ""))
	elseif near then
		left.capNote:SetText("|cffffb040Close to the cap - " .. Num(cap - held) .. " honor left.|r")
	else
		left.capNote:SetText(lost > 0 and ("Honor lost to the cap this week: " .. Num(lost)) or "")
	end

	local weekHonor = cur.honor + (extra.otherHonor or 0)
	local prevHonor = prev.honor + (extraPrev.otherHonor or 0)
	local dir, good = S.Trend(weekHonor, prevHonor, true)
	local arrow = dir and (good and "|cff4de659" or "|cffff5a4d") .. (dir == "up" and "  +" or "  ") .. Num(weekHonor - prevHonor) .. "|r" or ""
	local allS = S.Summary(all)
	local items = {
		{ Num(weekHonor) .. arrow, "Honor this week" },
		{ Num(prevHonor), "Last week" },
		{ cur.hph and Num(cur.hph) or (allS.hph and Num(allS.hph)) or "-", cur.hph and "Per Hour in Match" or "Per Hour in Match (All)" },
		{ cur.realHph and Num(cur.realHph) or (allS.realHph and Num(allS.realHph)) or "-", "Per Hour with Queue" },
	}
	for i, it in ipairs(items) do left.stats[i].v:SetText(it[1]); left.stats[i].l:SetText(Title(it[2])) end

	local maps = {}
	for _, g in ipairs(S.GroupBy(all, function(m) return m.map end)) do
		local s = S.Summary(g.list)
		maps[#maps + 1] = { g.key, g.n, g.winRate, s.honor / g.n, s.hph or 0 }
	end
	table.sort(maps, function(a, b) return a[5] > b[5] end)
	local farm = p.farm
	farm.empty:SetShown(#maps == 0)
	for i, row in ipairs(farm.rows) do
		local r = maps[i]
		if r then
			row.icon:SetTexture("Interface\\Icons\\" .. MapIcon(r[1]))
			row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
			row.name:SetText(r[1])
			if row.SetMap then row:SetMap(r[1]) end
			row.sub:SetText(string.format("%d played  -  %s won", r[2], Pct(r[3])))
			row.hph:SetText(Num(r[5]))
			row.pm:SetText(Num(r[4]))
			local best = i == 1
			-- no stripe: the best battleground gets a legendary-orange icon frame instead
			row.accent:Hide()
			local q = best and QUALITY.legendary or QUALITY.rare
			row.iconBorder:SetColorTexture(q[1], q[2], q[3], best and 1 or 0.6)
			row:SetBackdropBorderColor(best and GOLD[1] * 0.7 or (main.native and 0.30 or 0.24), best and GOLD[2] * 0.7 or (main.native and 0.24 or 0.24), best and GOLD[3] * 0.7 or (main.native and 0.17 or 0.28), 1)
			row:Show()
		else
			row:Hide()
		end
	end

	-- rank
	local live = BGS.RankInfo()
	local pts = BGS.RankPoints() or 0
	local faction = PlayerFaction()
	local rank = live and live.rank or BGS.RankFor(pts)
	local sw = BGS.SeasonWeek()
	local capRank = BGS.WeekRankCap(sw)
	right.rank:SetText(rank > 0 and ("Rank " .. rank .. "  " .. BGS.RankName(rank, faction)) or BGS.RankName(0, faction))
	if right.badge then
		right.num:SetText(rank)
		right.badge:ClearAllPoints(); right.badge:SetPoint("CENTER", right.ring, "CENTER", 0, 0)
		if rank > 0 and pcall(right.badge.SetTexture, right.badge, string.format("Interface\\PvPRankBadges\\PvPRank%02d", rank)) then
			right.badge:SetTexCoord(0, 1, 0, 1); right.badge:SetSize(38, 38)
		elseif SetAtlasSafe(right.badge, FacKey() .. "Symbol") then
			right.badge:SetSize(44, 44); right.badge:SetPoint("CENTER", right.ring, "CENTER", -1.8, 0.5)
		else right.badge:SetTexture("Interface\\Icons\\" .. FactionIcon()) end
		right.rank:SetText(rank > 0 and BGS.RankName(rank, faction) or BGS.RankName(0, faction))
	end
	local seasonNum = BGS.db.season and BGS.db.season.num or 1
	right.rankSub:SetText(string.format("%s Rank Points  -  Season %d", Num(pts), seasonNum))
	if rank < 14 then
		local lo = rank > 0 and BGS.RANKS[rank][1] or 0
		local hi = BGS.RANKS[rank + 1][1]
		right.bar.bar:SetValue((pts - lo) / (hi - lo))
		right.bar.bar.text:SetText(Num(pts - lo) .. " / " .. Num(hi - lo))
		right.next:SetText(string.format("%s to Rank %d (%s)", Num(hi - pts), rank + 1, BGS.RankName(rank + 1, faction)))
	else
		right.bar.bar:SetValue(1); right.bar.bar.text:SetText("Max rank"); right.next:SetText("")
	end
	local weekRank = cur.rankPts + (extra.otherRank or 0)
	local prevRank = prev.rankPts + (extraPrev.otherRank or 0)
	local rItems = {
		{ Num(weekRank), "Rank points this week" },
		{ Num(prevRank), "Last week" },
		{ cur.rph and Num(cur.rph) or "-", "Points per Hour" },
		{ "Week " .. sw, "Season week" },
	}
	for i, it in ipairs(rItems) do right.stats[i].v:SetText(it[1]); right.stats[i].l:SetText(Title(it[2])) end
	local capPts = BGS.WeekCapPoints(sw)
	if pts >= capPts and capRank < 14 then
		right.cap:SetText(string.format("|cffffb040Capped for the week:|r you've hit this week's %s rank point cap (Rank %d). More battlegrounds still earn honor, but not rank, until the cap rises at the weekly reset.", Num(capPts), capRank))
	else
		right.cap:SetText(string.format("This week's rank point cap: |cffe8b04b%s|r (Rank %d) - %s more can count this week.", Num(capPts), capRank, Num(math.max(0, capPts - pts))))
	end
	local pace = (weekRank + prevRank) / ((prevRank > 0) and 2 or 1)
	local w13, w14 = S.Projection(pts, pace, 13, sw), S.Projection(pts, pace, 14, sw)
	if rank >= 13 then
		right.proj:SetText(rank >= 14 and "You've reached the top rank this season." or
			(w14 and string.format("At your pace you reach Rank 14 in season week %d.", w14) or ""))
	elseif w13 and w13 > 25 then
		right.proj:SetText(string.format("At your pace (%s/week) Rank 13 would take until season week %d - likely past the end of the season (20-25 weeks).", Num(pace), w13))
	elseif w13 then
		right.proj:SetText(string.format("At your pace (%s/week) you reach |cffe8b04bRank 13|r, the full transmog set, in season week %d%s.",
			Num(pace), w13, w14 and string.format(" and Rank 14 in week %d", w14) or ""))
	else
		right.proj:SetText("Earn rank points this week to see a projection.")
	end

	local rewardText, rewardIcon
	if rank < 14 then rewardText, rewardIcon = BGS.RankReward(rank + 1) end
	if rewardText then
		right.reward.icon:SetTexture(rewardIcon or "Interface\\Icons\\INV_Misc_QuestionMark")
		right.reward.label:SetText(string.format("Next Reward at Rank %d", rank + 1))
		right.reward.text:SetText(rewardText)
		right.reward:Show()
	else
		right.reward:Hide()
	end
	right.note:SetText(live and "Rank, weekly cap and season week come live from the game's PvP rank track."
		or "Rank thresholds and weekly caps from the PvP window table. Fix the season week with /bgs season N.")
end

-- =====================================================================
-- Rank Points Lab (Honor & Rank sub-tab)
-- =====================================================================
local function Panel(parent, w, h, title, sub)
	local b = Box(parent, 0.1, 0.11, 0.16, 1)
	b:SetSize(w, h)
	Inset(b)
	local t = Text(b, "GameFontNormal", GOLD[1], GOLD[2], GOLD[3])
	t:SetPoint("TOPLEFT", 14, -12); t:SetText(title)
	TitleRibbon(b, t)
	if sub then
		local s2 = Text(b, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
		s2:SetPoint("TOPRIGHT", -14, -14); s2:SetText(sub)
	end
	return b
end

function BuildLab(p)
	local lab = CreateFrame("Frame", nil, p)
	lab:SetPoint("TOPLEFT", 0, -34); lab:SetSize(PW, 530)
	lab.cards = {}
	for i = 1, 4 do
		local c = Card(lab, (PW - 48) / 4, 110, 44)
		c:SetPoint("TOPLEFT", (i - 1) * ((PW - 48) / 4 + 16), 0)
		lab.cards[i] = c
	end
	-- by battleground
	local maps = Panel(lab, HALF, 408, "Rank Points by Battleground", "Per Hour")
	maps:SetPoint("TOPLEFT", 0, -122)
	maps.rows = {}
	for i = 1, 3 do
		local r = CreateFrame("Frame", nil, maps, "BackdropTemplate")
		r:SetBackdrop({ bgFile = WHITE8, edgeFile = WHITE8, edgeSize = 1 })
		r:SetBackdropColor(unpack(main.native and { 0.12, 0.095, 0.07, 1 } or { 0.13, 0.14, 0.19, 1 })); r:SetBackdropBorderColor(unpack(main.native and { 0.30, 0.24, 0.17, 1 } or { 0.24, 0.24, 0.28, 1 }))
		r:SetSize(HIN, 76); r:SetPoint("TOPLEFT", 14, -40 - (i - 1) * 86)
		r.accent = r:CreateTexture(nil, "ARTWORK"); r.accent:SetPoint("TOPLEFT", 1, -1); r.accent:SetPoint("BOTTOMLEFT", 1, 1); r.accent:SetWidth(3)
		r.iconBorder = r:CreateTexture(nil, "ARTWORK"); r.iconBorder:SetSize(48, 48); r.iconBorder:SetPoint("LEFT", 12, 0); r.iconBorder:SetColorTexture(0, 0, 0, 1)
		r.icon = r:CreateTexture(nil, "OVERLAY"); r.icon:SetSize(44, 44); r.icon:SetPoint("CENTER", r.iconBorder, "CENTER")
		r.name = Text(r, "GameFontNormalLarge", 1, 1, 1); r.name:SetPoint("TOPLEFT", r.iconBorder, "TOPRIGHT", 12, -2)
		r.name:SetWidth(200); r.name:SetJustifyH("LEFT"); r.name:SetWordWrap(false)
		r.wl = Text(r, "GameFontHighlightSmall"); r.wl:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -5)
		r.n = Text(r, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3]); r.n:SetPoint("TOPLEFT", r.wl, "BOTTOMLEFT", 0, -3)
		r.ph = Text(r, "GameFontNormalLarge", GOLD[1], GOLD[2], GOLD[3]); r.ph:SetPoint("RIGHT", -14, 0)
		WarRow(r)
		maps.rows[i] = r
	end
	maps.note = Text(maps, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
	maps.note:SetPoint("BOTTOMLEFT", 14, 12); maps.note:SetWidth(HIN); maps.note:SetJustifyH("LEFT")
	lab.maps = maps
	-- how rank points work: the known rules, filled in with your own numbers
	local fac = Panel(lab, HALF, 240, "How Rank Points Work")
	fac:SetPoint("TOPLEFT", maps, "TOPRIGHT", 12, 0)
	fac.lines = {}
	for i = 1, 5 do
		-- basic frame: bronze edge (like the card borders), a black inner line, then the icon
		local ring = fac:CreateTexture(nil, "ARTWORK", nil, 1); ring:SetSize(28, 28); ring:SetPoint("TOPLEFT", 14, -40 - (i - 1) * 38)
		ring:SetColorTexture(0.62, 0.50, 0.30, 1)
		local inner = fac:CreateTexture(nil, "ARTWORK", nil, 2); inner:SetSize(26, 26); inner:SetPoint("CENTER", ring, "CENTER")
		inner:SetColorTexture(0, 0, 0, 1)
		local icon = fac:CreateTexture(nil, "OVERLAY"); icon:SetSize(24, 24); icon:SetPoint("CENTER", ring, "CENTER")
		icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		local name = Text(fac, "GameFontHighlight"); name:SetPoint("TOPLEFT", ring, "TOPRIGHT", 10, 1)
		name:SetWidth(350 + WIDEN / 2); name:SetJustifyH("LEFT"); name:SetWordWrap(false)
		local sub = Text(fac, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3]); sub:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -2)
		sub:SetWidth(350 + WIDEN / 2); sub:SetJustifyH("LEFT"); sub:SetWordWrap(false)
		fac.lines[i] = { ring = ring, inner = inner, icon = icon, name = name, sub = sub }
	end
	lab.fac = fac
	-- placeholder for a future Lab panel
	local soon = Box(lab, 0.1, 0.11, 0.16, 1)
	soon:SetSize(HALF, 156)
	Inset(soon)
	soon:SetPoint("TOPLEFT", fac, "BOTTOMLEFT", 0, -12)
	soon.text = Text(soon, "GameFontNormalLarge", GOLD[1], GOLD[2], GOLD[3])
	soon.text:SetPoint("CENTER", 0, 0); soon.text:SetText("Coming Soon!")
	lab.soon = soon
	return lab
end

function RefreshLab(lab)
	local a = S.RankAnalysis(BGS.Matches())
	local function avg(v) return v and Num(v) or "-" end
	lab.cards[1]:Set({ icon = "Spell_Holy_SealOfMight", value = avg(a.winAvg), label = "Average per Win",
		detail = a.nWin > 0 and ("from " .. a.nWin .. " wins") or "no wins yet", accent = GOOD, empty = not a.winAvg })
	lab.cards[2]:Set({ icon = "Spell_Shadow_DeathScream", value = avg(a.lossAvg), label = "Average per Loss",
		detail = a.nLoss > 0 and ("from " .. a.nLoss .. " losses") or "no losses yet", accent = BAD, empty = not a.lossAvg })
	lab.cards[3]:Set({ icon = "Ability_Warrior_Challange", value = a.winBonus and ((a.winBonus >= 0 and "+" or "") .. Num(a.winBonus)) or "-",
		label = "Extra for a Win", detail = "how much more a win pays", empty = not a.winBonus })
	lab.cards[4]:Set({ icon = "INV_Misc_PocketWatch_01", value = avg(a.perHour), label = "Per Hour",
		detail = "of match time", accent = { 0.55, 0.65, 1 }, empty = not a.perHour })

	-- maps
	local maps = lab.maps
	for i, row in ipairs(maps.rows) do
		local r = a.maps[i]
		if r then
			row.icon:SetTexture("Interface\\Icons\\" .. MapIcon(r.map)); row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
			row.name:SetText(r.map)
			if row.SetMap then row:SetMap(r.map) end
			local hol = r.holidayAvg and string.format("   |cffe8b04b+%s holiday|r", Num(r.holidayAvg)) or ""
			row.wl:SetText(string.format("|cff4de659Win %s|r   |cffff5a4dLoss %s|r%s", avg(r.winAvg), avg(r.lossAvg), hol))
			row.n:SetText(string.format("%d matches  -  %s per match", r.n, avg(r.avg)))
			row.ph:SetText(avg(r.perHour))
			row.accent:Hide()
			local q = i == 1 and QUALITY.legendary or QUALITY.rare
			row.iconBorder:SetColorTexture(q[1], q[2], q[3], i == 1 and 1 or 0.6)
			row:Show()
		else
			row:Hide()
		end
	end
	maps.note:SetText(a.n > 0 and string.format("Based on %d matches%s. More matches make this clearer.", a.n,
		a.capped > 0 and string.format(" (%d skipped: weekly cap reached)", a.capped) or "")
		or "Play some battlegrounds to start learning how rank points work.")

	-- how rank points work
	local facts = {}
	local function Fact(icon, name, sub) facts[#facts + 1] = { icon = icon, name = name, sub = sub } end
	Fact("Spell_Holy_SealOfMight", "Paid once, when the match ends",
		(a.winAvg and a.lossAvg) and string.format("Your matches: about %s for a win, %s for a loss", Num(a.winAvg), Num(a.lossAvg))
		or (a.winAvg and string.format("Your matches: about %s for a win", Num(a.winAvg)))
		or (a.lossAvg and string.format("Your matches: about %s for a loss", Num(a.lossAvg)))
		or "A win pays more than a loss")
	Fact("Ability_DualWield", "Kills and objectives don't change it", "Only the result and the battleground count")
	Fact("INV_Misc_Gift_01", "Holiday battlegrounds pay a bonus",
		a.holidayAvg and string.format("+%s seen in %d %s: %s", Num(a.holidayAvg), a.holidayN, a.holidayN == 1 and "match" or "matches",
			table.concat(a.holidayMaps, ", "))
		or "The featured battleground of the week pays extra")
	if a.av and (a.av.avg or 0) > 0 then
		Fact(MapIcon("Alterac Valley"), "Alterac Valley pays about " .. Num(a.av.avg), "Seen in your matches there")
	else
		Fact(MapIcon("Alterac Valley"), "Alterac Valley pays no Rank Points",
			a.av and string.format("Honor and marks only (0 from your %d %s there)", a.av.n, a.av.n == 1 and "match" or "matches")
			or "Honor and marks only")
	end
	-- quests: the Field of Honor season journey's weekly PvP tasks pay Rank Points outside battlegrounds
	local outside = BGS.db and BGS.db.weeks and BGS.db.weeks[BGS.WeekStart()]
	outside = outside and outside.otherRank or 0
	Fact("INV_Misc_Note_01", "Field of Honor quests pay Rank Points too",
		outside > 0 and string.format("This week: %s earned outside battlegrounds", Num(outside))
		or "Weekly PvP tasks in the season journey")
	for i, line in ipairs(lab.fac.lines) do
		local f = facts[i]
		if f then
			line.icon:SetTexture("Interface\\Icons\\" .. f.icon)
			line.name:SetText(f.name); line.sub:SetText(f.sub)
			line.ring:Show(); line.inner:Show(); line.icon:Show()
		else
			line.name:SetText(""); line.sub:SetText(""); line.ring:Hide(); line.inner:Hide(); line.icon:Hide()
		end
	end
end

-- =====================================================================
-- Honor & Rank > Reputation (v2.2): your battleground factions, pace and quartermaster rewards
-- =====================================================================
do
	local REACTION_FALLBACK = {
		{ 0.8, 0.13, 0.13 }, { 0.8, 0.13, 0.13 }, { 0.75, 0.27, 0 }, { 0.9, 0.7, 0 },
		{ 0, 0.6, 0.1 }, { 0, 0.6, 0.1 }, { 0, 0.6, 0.1 }, { 0, 0.6, 0.1 },
	}
	local function ReactionColor(r)
		local c = FACTION_BAR_COLORS and FACTION_BAR_COLORS[r]
		if type(c) == "table" and c.r then return { c.r, c.g, c.b } end
		return REACTION_FALLBACK[r] or { 0.6, 0.6, 0.6 }
	end
	local function Standing(r)
		return (BGS.StandingLabel and BGS.StandingLabel(r)) or ({ "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" })[r] or "?"
	end
	local function Signed(n) return (n >= 0 and "+" or "") .. Num(n) end
	local REWARD_STANDINGS = { 5, 6, 7, 8 }
	local ITEM_ROWS, ITEM_H = 9, 31

	-- your faction's battleground factions; the Horde Darkspear one is learned from your matches
	local function FactionDefs(mine)
		local fk = PlayerFaction() == "Horde" and "Horde" or "Alliance"
		local defs, used = {}, {}
		for _, d in ipairs(BGS.REP_FACTIONS and BGS.REP_FACTIONS[fk] or {}) do
			local c = {}
			for k, v in pairs(d) do c[k] = v end
			defs[#defs + 1] = c
			if c.name then used[c.name] = true end
		end
		for _, d in ipairs(defs) do
			if not d.name then
				for i = #mine, 1, -1 do
					local m = mine[i]
					if m.map == d.map and type(m.rep) == "table" then
						for name in pairs(m.rep) do if not used[name] then d.name = name; used[name] = true break end end
					end
					if d.name then break end
				end
			end
		end
		return defs
	end

	-- the built-in list (sister's probe scans) in the same shape as a live scan
	local builtinCache = {}
	local function Builtin(name)
		if builtinCache[name] ~= nil then return builtinCache[name] or nil end
		local b = BGS.REP_REWARDS_BUILTIN and BGS.REP_REWARDS_BUILTIN[name]
		if not b then
			-- the Horde factions: from the EverBGStats_Data folder (Lootwise); names and icons load from the game
			local D = _G.EverBGStats_GearData
			local rows = D and D.rep and D.rep[name]
			if not rows then builtinCache[name] = false return nil end
			local qm
			for _, list in pairs(BGS.REP_FACTIONS or {}) do for _, d in ipairs(list) do if d.name == name then qm = d end end end
			local fr = { npc = qm and qm.qm, zone = qm and qm.zone, builtin = true, items = {} }
			for _, r in ipairs(rows) do
				fr.items[#fr.items + 1] = { id = r[1], reaction = r[2], lvl = r[3], price = r[4], costs = {}, lazy = true }
			end
			builtinCache[name] = fr
			return fr
		end
		local fr = { npc = b.npc, zone = b.zone, at = b.at, builtin = true, items = {} }
		for _, row in ipairs(b.items) do
			fr.items[#fr.items + 1] = { id = row[1], name = row[2], icon = row[3], q = row[4],
				price = (row[5] or 0) > 0 and row[5] or nil, reaction = row[6], lvl = (row[7] or 0) > 0 and row[7] or nil, costs = {} }
		end
		builtinCache[name] = fr
		return fr
	end

	local function RewardItems(name, standing)
		local out = {}
		-- your own quartermaster scan wins; otherwise the built-in list
		local fr = BGS.db and BGS.db.repRewards and BGS.db.repRewards[name]
		if not (fr and fr.items) then fr = Builtin(name) end
		if fr and fr.items then
			for _, it in pairs(fr.items) do
				if it.reaction == standing then
					if it.lazy then
						local n, q, icon = BGS.GearInfo(it.id)
						it.name, it.q, it.icon = n or "Loading...", q, icon
					end
					out[#out + 1] = it
				end
			end
		end
		-- same item in several level brackets: keep them together, lowest level first
		table.sort(out, function(a, b)
			if (a.name or "") ~= (b.name or "") then return (a.name or "") < (b.name or "") end
			return (a.lvl or 0) < (b.lvl or 0)
		end)
		return out, fr
	end
	local function CountAt(name, standing) return #(RewardItems(name, standing)) end

	local function CostText(it)
		local parts = {}
		for _, c in ipairs(it.costs or {}) do
			parts[#parts + 1] = (c.icon and ("|T" .. tostring(c.icon) .. ":14:14:0:0|t ") or "") .. Num(c.n)
		end
		if it.price then
			local g, sv, c = math.floor(it.price / 10000), math.floor(it.price % 10000 / 100), it.price % 100
			local icon = "|TInterface\\MoneyFrame\\UI-%sIcon:10:10:1:0|t"
			local m = {}
			if g > 0 then m[#m + 1] = g .. icon:format("Gold") end
			if sv > 0 then m[#m + 1] = sv .. icon:format("Silver") end
			if c > 0 and g == 0 then m[#m + 1] = c .. icon:format("Copper") end
			if #m > 0 then parts[#parts + 1] = table.concat(m, " ") end
		end
		return table.concat(parts, "   ")
	end

	function BuildRep(p)
		local rp = CreateFrame("Frame", nil, p)
		rp:SetPoint("TOPLEFT", 0, -34); rp:SetSize(PW, 530)
		rp.cards = {}
		for i = 1, 4 do
			local c = Card(rp, (PW - 48) / 4, 110, 44)
			c:SetPoint("TOPLEFT", (i - 1) * ((PW - 48) / 4 + 16), 0)
			rp.cards[i] = c
		end

		-- left: your factions
		local facs = Panel(rp, HALF, 408, "Your Battleground Factions", "Click One for Its Rewards")
		facs:SetPoint("TOPLEFT", 0, -122)
		facs.rows = {}
		for i = 1, 4 do
			local r = CreateFrame("Button", nil, facs, "BackdropTemplate")
			r:SetBackdrop({ bgFile = WHITE8, edgeFile = WHITE8, edgeSize = 1 })
			r:SetBackdropColor(0.12, 0.095, 0.07, 1); r:SetBackdropBorderColor(0.30, 0.24, 0.17, 1)
			r:SetSize(HIN, 82); r:SetPoint("TOPLEFT", 14, -40 - (i - 1) * 88)
			r.iconBorder = r:CreateTexture(nil, "ARTWORK"); r.iconBorder:SetSize(48, 48); r.iconBorder:SetPoint("LEFT", 12, 0); r.iconBorder:SetColorTexture(0, 0, 0, 1)
			r.icon = r:CreateTexture(nil, "OVERLAY"); r.icon:SetSize(44, 44); r.icon:SetPoint("CENTER", r.iconBorder, "CENTER")
			r.name = Text(r, "GameFontNormal", 1, 1, 1); r.name:SetPoint("TOPLEFT", r.iconBorder, "TOPRIGHT", 12, -1)
			r.name:SetWidth(210); r.name:SetJustifyH("LEFT"); r.name:SetWordWrap(false)
			r.standing = Text(r, "GameFontNormal"); r.standing:SetPoint("TOPRIGHT", -12, -10); r.standing:SetJustifyH("RIGHT")
			r.bar = Bar(r, 312 + WIDEN / 2, 14); r.bar:SetPoint("TOPLEFT", r.iconBorder, "TOPRIGHT", 12, -21)
			r.sub = Text(r, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3]); r.sub:SetPoint("TOPLEFT", r.bar, "BOTTOMLEFT", 0, -5)
			r.sub:SetWidth(312 + WIDEN / 2); r.sub:SetJustifyH("LEFT"); r.sub:SetWordWrap(false)
			local hlt = r:CreateTexture(nil, "HIGHLIGHT"); hlt:SetAllPoints(); hlt:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.08)
			r:SetScript("OnClick", function(self)
				if self.facName and rp.sel ~= self.facName then rp.sel, rp.stand = self.facName, nil; BGS.Refresh() end
			end)
			WarRow(r)
			facs.rows[i] = r
		end
		rp.facs = facs

		-- right: rewards
		local rw = Panel(rp, HALF, 408, "Rewards")
		rw:SetPoint("TOPLEFT", facs, "TOPRIGHT", 12, 0)
		rw.who = Text(rw, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
		rw.who:SetPoint("TOPRIGHT", -14, -14); rw.who:SetJustifyH("RIGHT"); rw.who:SetWidth(250); rw.who:SetWordWrap(false)
		rw.stands = {}
		for k, st in ipairs(REWARD_STANDINGS) do
			local b = FilterButton(rw, Standing(st), 92, 22)
			b:SetPoint("TOPLEFT", 14 + (k - 1) * 100, -40)
			b:SetScript("OnClick", function() rp.stand = st; rw.offset = 0; BGS.Refresh() end)
			b.standing = st
			rw.stands[k] = b
		end
		rw.items = {}
		for i = 1, ITEM_ROWS do
			local it = CreateFrame("Button", nil, rw)
			it:SetSize(HIN - 12, ITEM_H - 3); it:SetPoint("TOPLEFT", 14, -72 - (i - 1) * ITEM_H)
			local bg = it:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(); bg:SetColorTexture(0.95, 0.80, 0.55, i % 2 == 0 and 0.045 or 0)
			local hlt = it:CreateTexture(nil, "HIGHLIGHT"); hlt:SetAllPoints(); hlt:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.12)
			it.icon = it:CreateTexture(nil, "ARTWORK"); it.icon:SetSize(22, 22); it.icon:SetPoint("LEFT", 6, 0)
			it.ring = War() and RoundIcon(it, it.icon, 22) or nil
			-- columns (+ WIDEN/2): name (38-246) | level (250-296) | price (right, 84 wide)
			it.name = Text(it, "GameFontHighlightSmall"); it.name:SetPoint("LEFT", it.icon, "RIGHT", 10, 0)
			it.name:SetWidth(208 + WIDEN / 2); it.name:SetJustifyH("LEFT"); it.name:SetWordWrap(false)
			it.lvl = Text(it, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3]); it.lvl:SetPoint("LEFT", 250 + WIDEN / 2, 0)
			it.lvl:SetWidth(46); it.lvl:SetJustifyH("LEFT"); it.lvl:SetWordWrap(false)
			it.cost = Text(it, "GameFontHighlightSmall"); it.cost:SetPoint("RIGHT", -4, 0); it.cost:SetJustifyH("RIGHT")
			it.cost:SetWidth(84); it.cost:SetWordWrap(false)
			it:SetScript("OnEnter", function(self)
				if not self.itemID then return end
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				if not pcall(GameTooltip.SetItemByID, GameTooltip, self.itemID) then GameTooltip:SetText(self.fullName or "") end
				GameTooltip:Show()
			end)
			it:SetScript("OnLeave", function() GameTooltip:Hide() end)
			rw.items[i] = it
		end
		rw.empty = Text(rw, "GameFontDisable"); rw.empty:SetPoint("CENTER", 0, -20); rw.empty:SetWidth(360)
		rw.note = Text(rw, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
		rw.note:SetPoint("BOTTOMLEFT", 14, 27); rw.note:SetWidth(HIN); rw.note:SetJustifyH("LEFT"); rw.note:SetWordWrap(false)
		-- second line: you keep the list current yourself by visiting the quartermaster
		rw.hint = Text(rw, "GameFontHighlightSmall", GOLD[1], GOLD[2], GOLD[3])
		rw.hint:SetPoint("BOTTOMLEFT", 14, 11); rw.hint:SetWidth(HIN); rw.hint:SetJustifyH("LEFT"); rw.hint:SetWordWrap(false)
		rw.offset = 0
		local function Wheel(_, delta)
			rw.offset = math.max(0, math.min((rw.total or 0) - ITEM_ROWS, (rw.offset or 0) - delta * 3))
			BGS.Refresh()
		end
		rw:EnableMouseWheel(true)
		rw:SetScript("OnMouseWheel", Wheel)
		-- slim scroll bar to the right of the list: a dark track and a gold thumb you can drag
		local listH = ITEM_ROWS * ITEM_H - 3
		local sb = CreateFrame("Slider", nil, rw)
		sb:SetOrientation("VERTICAL")
		sb:SetSize(8, listH); sb:SetPoint("TOPLEFT", 14 + HIN - 12 + 6, -72)
		local track = sb:CreateTexture(nil, "BACKGROUND"); track:SetAllPoints(); track:SetColorTexture(0, 0, 0, 0.45)
		local edge = sb:CreateTexture(nil, "BORDER"); edge:SetPoint("TOPLEFT", -1, 1); edge:SetPoint("BOTTOMRIGHT", 1, -1)
		edge:SetColorTexture(WAR_EDGE[1], WAR_EDGE[2], WAR_EDGE[3], 0.8)
		local thumb = sb:CreateTexture(nil, "OVERLAY"); thumb:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.85); thumb:SetSize(8, 40)
		sb:SetThumbTexture(thumb)
		sb.thumb = thumb
		sb:SetMinMaxValues(0, 1); sb:SetValueStep(1)
		if sb.SetObeyStepOnDrag then sb:SetObeyStepOnDrag(true) end
		sb:SetScript("OnValueChanged", function(_, v)
			if rw.syncing then return end
			v = math.floor(v + 0.5)
			if v ~= rw.offset then rw.offset = v; BGS.Refresh() end
		end)
		sb:EnableMouseWheel(true)
		sb:SetScript("OnMouseWheel", Wheel)
		sb:Hide()
		rw.scroll = sb
		rp.rw = rw
		return rp
	end

	function RefreshRep(rp)
		local all = BGS.Matches()
		local mine = S.Filter(all, { char = UnitGUID("player") })
		local ws = BGS.WeekStart()
		local tot = S.RepTotals(mine)
		local cur = S.RepTotals(S.Filter(mine, { week = ws }))
		local prev = S.RepTotals(S.Filter(mine, { week = ws - BGS.WEEK }))
		local byMap = S.RepByMap(mine)
		local _, byName = S.Rep(mine)
		local _, byNameAll = S.Rep(all)

		-- cards
		rp.cards[1]:Set({ icon = "Achievement_Reputation_01", value = cur.n > 0 and Signed(cur.total) or "-", label = "Rep This Week",
			detail = "Week Before: " .. (prev.n > 0 and Signed(prev.total) or "-"), accent = GOOD, empty = cur.n == 0 })
		if cur.n > 0 or prev.n > 0 then
			local d = cur.total - prev.total
			rp.cards[1]:SetTrend(d >= 0 and "up" or "down", d >= 0, Signed(d))
		end
		rp.cards[2]:Set({ icon = "Spell_Holy_ChampionsBond", value = tot.perMatch and Num(tot.perMatch) or "-", label = "Average per Match",
			detail = tot.n > 0 and ("from " .. tot.n .. (tot.n == 1 and " match" or " matches")) or "no rep recorded yet", empty = not tot.perMatch })
		rp.cards[3]:Set({ icon = "INV_Misc_PocketWatch_01", value = tot.perHour and Num(tot.perHour) or "-", label = "Per Hour",
			detail = "of time inside", accent = { 0.55, 0.65, 1 }, empty = not tot.perHour })
		local best = byMap[1]
		rp.cards[4]:Set({ icon = best and MapIcon(best.map) or nil, value = best and best.perHour and Num(best.perHour) or "-",
			label = "Best Battleground for Rep", detail = best and (best.map .. " - per hour") or "play a few to compare",
			quality = best and "epic" or nil, art = best and MapArt(best.map) or nil, empty = not best })

		-- factions
		local defs = FactionDefs(mine)
		local selOk = false
		for _, d in ipairs(defs) do if d.name and d.name == rp.sel then selOk = true end end
		if not selOk then
			rp.sel, rp.stand = nil, nil
			for _, d in ipairs(defs) do if d.name then rp.sel = d.name break end end
		end
		local selDef
		for i, r in ipairs(rp.facs.rows) do
			local d = defs[i]
			if d then
				r.facName = d.name
				r.icon:SetTexture("Interface\\Icons\\" .. MapIcon(d.map)); r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
				if r.SetMap then r:SetMap(d.map) end
				r.name:SetText(d.name or (d.map .. " Faction"))
				local live = d.name and BGS.FindFaction(d.name) or nil
				local st = d.name and (byName[d.name] or byNameAll[d.name]) or nil
				local sb = r.bar.bar
				d.live = live
				if live and type(live.reaction) == "number" then
					local reac = live.reaction
					local c = ReactionColor(reac)
					r.standing:SetText(Standing(reac)); r.standing:SetTextColor(c[1], c[2], c[3])
					sb:SetStatusBarColor(c[1], c[2], c[3])
					local lo, hi, v = live.currentReactionThreshold or 0, live.nextReactionThreshold or 0, live.currentStanding or 0
					if reac >= 8 or hi <= lo then
						sb:SetValue(1); sb.text:SetText(Standing(8))
						r.sub:SetText(st and string.format("%s per match  -  %d matches recorded", Num(st.perMatch), st.n) or "Exalted - nothing more to earn")
					else
						sb:SetValue(math.max(0, math.min(1, (v - lo) / (hi - lo))))
						sb.text:SetText(Num(v - lo) .. " / " .. Num(hi - lo))
						local rem = hi - v
						local pace = ""
						if st and st.perMatch and st.perMatch > 0 then
							pace = string.format("  -  ~%d matches", math.ceil(rem / st.perMatch))
							if st.perHour and st.perHour > 0 then pace = pace .. string.format(" (%s)", Hours and Hours(rem / st.perHour * 3600) or (string.format("%.1f h", rem / st.perHour))) end
						end
						r.sub:SetText(Num(rem) .. " to " .. Standing(reac + 1) .. pace)
					end
					local q = reac >= 8 and QUALITY.legendary or (reac >= 7 and QUALITY.epic or (reac >= 6 and QUALITY.rare or QUALITY.uncommon))
					r.iconBorder:SetColorTexture(q[1], q[2], q[3], 1)
				else
					r.standing:SetText(d.name and "Not Met" or "Unknown"); r.standing:SetTextColor(DIM[1], DIM[2], DIM[3])
					sb:SetStatusBarColor(0.3, 0.3, 0.3); sb:SetValue(0); sb.text:SetText("")
					r.sub:SetText(d.name and ("Play " .. d.map .. " to start earning it") or ("Learned from your first " .. d.map .. " match"))
					r.iconBorder:SetColorTexture(QUALITY.common[1], QUALITY.common[2], QUALITY.common[3], 0.6)
				end
				-- the name gets whatever the standing text leaves free
				r.name:SetWidth(HIN - 72 - 12 - (r.standing:GetStringWidth() or 80) - 6)
				local on = d.name and d.name == rp.sel
				if on then selDef = d end
				r:SetBackdropBorderColor(on and GOLD[1] or WAR_EDGE[1], on and GOLD[2] or WAR_EDGE[2], on and GOLD[3] or WAR_EDGE[3], 1)
				r:SetEnabled(d.name ~= nil)
				r:Show()
			else
				r:Hide()
			end
		end

		-- rewards for the selected faction (the standing is picked fresh each time the tab opens)
		local rw = rp.rw
		local name = selDef and selDef.name
		if BGS.warIntro then rp.stand = nil end
		if not rp.stand then
			local reac = selDef and selDef.live and selDef.live.reaction or 4
			rp.stand = math.max(5, math.min(8, reac + 1))
			-- next standing has nothing listed? show the first one that does
			if name and CountAt(name, rp.stand) == 0 then
				for _, st in ipairs(REWARD_STANDINGS) do if CountAt(name, st) > 0 then rp.stand = st break end end
			end
		end
		rw.who:SetText(name or "")
		local reacNow = selDef and selDef.live and selDef.live.reaction or 0
		for _, b in ipairs(rw.stands) do
			b:SetActive(b.standing == rp.stand)
			local n = name and CountAt(name, b.standing) or 0
			b:SetAlpha(n > 0 and 1 or 0.5)
		end
		local items, fr = {}, nil
		if name then items, fr = RewardItems(name, rp.stand) end
		rw.total = #items
		rw.offset = math.max(0, math.min(rw.offset or 0, #items - ITEM_ROWS))
		for i, row in ipairs(rw.items) do
			local it = items[(rw.offset or 0) + i]
			if it then
				row.itemID = it.id
				row.icon:SetTexture(it.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
				local qc = it.q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[it.q]
				if qc then row.name:SetTextColor(qc.r, qc.g, qc.b) else row.name:SetTextColor(1, 1, 1) end
				-- icons stay in full color; the standing buttons already show which tier you're looking at
				if row.ring then row.ring:Tint(qc and { qc.r, qc.g, qc.b } or QUALITY.common) end
				row.icon:SetDesaturated(false)
				row.name:SetText(it.name or "?")
				row.fullName = it.name
				row.lvl:SetText(it.lvl and ("Lvl " .. it.lvl) or "")
				row.cost:SetText(CostText(it))
				row:Show()
			else
				row.itemID = nil
				row:Hide()
			end
		end
		local qmText = selDef and selDef.qm and (selDef.qm .. (selDef.zone and (" (" .. selDef.zone .. ")") or "")) or "this faction's quartermaster"
		if not name then
			rw.empty:SetText("Play a battleground to discover its faction.")
		elseif not fr then
			rw.empty:SetText("Visit " .. qmText .. " once and EverBGStats will remember what each standing unlocks.")
		elseif #items == 0 then
			rw.empty:SetText("Nothing listed at " .. Standing(rp.stand) .. ".")
		else
			rw.empty:SetText("")
		end
		rw.empty:SetShown(#items == 0)
		local sb = rw.scroll
		if #items > ITEM_ROWS then
			local maxOff = #items - ITEM_ROWS
			rw.syncing = true
			sb:SetMinMaxValues(0, maxOff)
			sb:SetValue(rw.offset or 0)
			rw.syncing = nil
			sb.thumb:SetHeight(math.max(18, sb:GetHeight() * ITEM_ROWS / #items))
			sb:Show()
		else
			sb:Hide()
		end
		rw.hint:SetText(name and "Visit the quartermaster anytime to update this list." or "")
		if fr then
			-- longest version that fits: with the zone, then without it (long NPC + zone names truncated)
			local npc, when = fr.npc or "Quartermaster", fr.at and date("%b %d", fr.at) or ""
			local how = fr.builtin and (fr.at and "built-in list," or "built-in list") or "scanned"
			local full = (string.format("%s, %s  -  %s %s", npc, fr.zone or "?", how, when):gsub("%s+$", ""))
			rw.note:SetText(full)
			local ok, w = pcall(rw.note.GetUnboundedStringWidth, rw.note)
			if not ok or type(w) ~= "number" then ok, w = pcall(rw.note.GetStringWidth, rw.note) end
			if ok and type(w) == "number" and w > (rw.note:GetWidth() or HIN) then
				rw.note:SetText((string.format("%s  -  %s %s", npc, how, when):gsub("%s+$", "")))
			end
		else
			rw.note:SetText("")
		end
	end

	-- live updates: redraw when your reputation changes while the Reputation sub-tab is on screen.
	-- Does nothing (one check) when the window or tab is closed; at most one redraw per half second.
	local repRedrawQueued = false
	BGS.On("UPDATE_FACTION", function()
		local hp = panels.honor
		if repRedrawQueued or not (main and main:IsShown() and hp and hp:IsShown() and hp.sub == "rep") then return end
		repRedrawQueued = true
		C_Timer.After(0.5, function()
			repRedrawQueued = false
			local h = panels.honor
			if main and main:IsShown() and h and h:IsShown() and h.sub == "rep" then BGS.Refresh() end
		end)
	end)
end

-- =====================================================================
-- Honor, Rank & Rep > Honor Gear (v1.2): honor and mark gear, your marks, and a goal with your pace
-- =====================================================================
do
	local LIST_W, GOAL_W = PW - 12 - 300, 300
	local ROWS, ROW_H = 8, 31
	local GROUPS = { { "armor", "Armor" }, { "acc", "Back & Neck" }, { "weapon", "Weapons" }, { "seal", "Seals" } }
	local CAN_BUY, NEED, OWNED = { 0.14, 0.42, 0.14 }, { 0.50, 0.13, 0.09 }, { 0.32, 0.28, 0.22 }
	local MARK_TINT = { WSG = { 0.35, 0.75, 0.40 }, AB = { 0.95, 0.70, 0.25 }, AV = { 0.55, 0.70, 1 }, DI = { 0.35, 0.85, 0.80 } }

	local function HonorIcon()
		if C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo then
			local ok, info = pcall(C_CurrencyInfo.GetCurrencyInfo, BGS.HONOR_ID)
			if ok and type(info) == "table" and info.iconFileID then return info.iconFileID end
		end
		return "Interface\\Icons\\PVPCurrency-Honor-" .. FacKey()
	end
	local markIcons = {}
	local function MarkIcon(key)
		if markIcons[key] then return markIcons[key] end
		local m = BGS.MARK_BY_KEY[key]
		local _, _, icon = BGS.GearInfo(m.id)
		markIcons[key] = icon
		return icon or "Interface\\Icons\\INV_Misc_QuestionMark"
	end
	local function Money(c, small)
		local g, sv = math.floor(c / 10000), math.floor(c % 10000 / 100)
		local icon = small and "|TInterface\\MoneyFrame\\UI-%sIcon:9:9:1:0|t" or "|TInterface\\MoneyFrame\\UI-%sIcon:12:12:2:0|t"
		local t = {}
		if g > 0 then t[#t + 1] = g .. icon:format("Gold") end
		if sv > 0 or g == 0 then t[#t + 1] = sv .. icon:format("Silver") end
		return table.concat(t, " ")
	end
	local function CostText(e)
		local t = {}
		if e.mark and (e.marks or 0) > 0 then t[#t + 1] = "|T" .. tostring(MarkIcon(e.mark)) .. ":14:14:0:0|t " .. e.marks end
		if (e.honor or 0) > 0 then t[#t + 1] = "|T" .. tostring(HonorIcon()) .. ":14:14:0:0|t " .. Num(e.honor) end
		if (e.copper or 0) > 0 then t[#t + 1] = Money(e.copper, true) end
		return table.concat(t, "  ")
	end
	local function StatusText(st)
		if st.owned then return "Owned", OWNED end
		if st.buy then return "Can Buy", CAN_BUY end
		if st.rank then return "Needs Rank " .. st.rank, NEED end
		local t = {}
		if st.marks then t[#t + 1] = "-" .. st.marks .. " " .. (st.markKey or "marks") end
		if st.honor then t[#t + 1] = "-" .. Num(st.honor) .. " honor" end
		if st.copper and #t == 0 then t[#t + 1] = "Need gold" end
		return table.concat(t, "  "), NEED
	end
	local function SubText(e, loc, short)
		local parts = {}
		if e.group == "armor" then parts[#parts + 1] = BGS.GEAR_SLOT_NAMES[e.slot] or ""
		elseif e.group == "seal" then parts[#parts + 1] = BGS.GEAR_SLOT_NAMES[e.slot] or "Seal"
		elseif loc and _G[loc] and _G[loc] ~= "" then parts[#parts + 1] = _G[loc] end
		if e.lvl then parts[#parts + 1] = "Lvl " .. e.lvl end
		if e.rank and not short then parts[#parts + 1] = "Rank " .. e.rank end
		return table.concat(parts, "  -  ")
	end
	local function QColor(q)
		local qc = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
		if qc then return { qc.r, qc.g, qc.b } end
		return { 0.0, 0.44, 0.87 }
	end
	-- your best honor battleground (per hour) for the pace line: { map, perMatch, hph }
	local function BestFarm()
		local mine = S.Filter(BGS.Matches(), { char = UnitGUID("player") })
		local best
		for _, g in ipairs(S.GroupBy(mine, function(m) return m.map end)) do
			local s = S.Summary(g.list)
			if s.hph and s.hph > 0 and g.n > 0 and (not best or s.hph > best.hph) then
				best = { map = g.key, perMatch = s.honor / g.n, hph = s.hph, n = g.n }
			end
		end
		return best
	end

	function BGS.RepTabShown()
		local hp = panels.honor
		return main and main:IsShown() and hp and hp:IsShown() and hp.sub == "rep" or false
	end
	function BGS.GearTabShown()
		local hp = panels.honor
		return main and main:IsShown() and hp and hp:IsShown() and hp.sub == "gear" or false
	end

	function BuildGear(p)
		local gp = CreateFrame("Frame", nil, p)
		gp:SetPoint("TOPLEFT", 0, -34); gp:SetSize(PW, 530)
		gp.group = "armor"

		-- top strip: honor held + the four marks
		local strip = Panel(gp, PW, 100, "Your Honor & Marks")
		strip:SetPoint("TOPLEFT", 0, 0)
		strip.honor = Text(strip, "GameFontNormalHuge", GOLD[1], GOLD[2], GOLD[3]); strip.honor:SetPoint("TOPLEFT", 14, -38)
		strip.honorL = Text(strip, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3]); strip.honorL:SetPoint("BOTTOMLEFT", strip.honor, "BOTTOMRIGHT", 8, 2)
		strip.bar = Bar(strip, 232, 10); strip.bar:SetPoint("TOPLEFT", 14, -64)
		strip.farm = Text(strip, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3]); strip.farm:SetPoint("TOPLEFT", 14, -80)
		strip.farm:SetWidth(240); strip.farm:SetJustifyH("LEFT"); strip.farm:SetWordWrap(false)
		local hz = CreateFrame("Frame", nil, strip); hz:SetPoint("TOPLEFT", 10, -30); hz:SetSize(244, 64)
		Tip(hz, function(tt)
			tt:SetText("Honor")
			tt:AddLine(string.format("You have %s of %s. Honor past the cap is lost.", Num(BGS.Currency(BGS.HONOR_ID) or 0), "25,000"), 1, 1, 1)
			local f = strip.farmData
			if f then tt:AddLine(string.format("Best farm: %s, %s honor a match, %s an hour.", f.map, Num(f.perMatch), Num(f.hph)), DIM[1], DIM[2], DIM[3], true) end
		end)
		local div = strip:CreateTexture(nil, "ARTWORK"); div:SetColorTexture(WAR_EDGE[1], WAR_EDGE[2], WAR_EDGE[3], 0.7)
		div:SetSize(1, 60); div:SetPoint("TOPLEFT", 260, -32)
		strip.marks = {}
		local cw = (PW - 272 - 14) / 4
		for i, m in ipairs(BGS.MARKS) do
			local c = CreateFrame("Frame", nil, strip)
			c:SetSize(cw - 6, 56); c:SetPoint("TOPLEFT", 272 + (i - 1) * cw, -34)
			c.icon = c:CreateTexture(nil, "ARTWORK"); c.icon:SetSize(30, 30); c.icon:SetPoint("LEFT", 4, 0)
			c.ring = War() and RoundIcon(c, c.icon, 30) or nil
			if c.ring then c.ring:Tint(MARK_TINT[m.key]) end
			c.count = Text(c, "GameFontNormalLarge", 1, 1, 1); c.count:SetPoint("TOPLEFT", c.icon, "TOPRIGHT", 10, 4)
			c.label = Text(c, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3]); c.label:SetPoint("TOPLEFT", c.count, "BOTTOMLEFT", 0, -3)
			c.label:SetWidth(cw - 50); c.label:SetJustifyH("LEFT"); c.label:SetWordWrap(true); if c.label.SetMaxLines then c.label:SetMaxLines(2) end
			c.key = m.key
			Tip(c, function(tt)
				tt:SetText(m.map .. " Mark of Honor")
				tt:AddLine(string.format("You have %d of %d.", BGS.MarkCount(m.key), BGS.MARK_CAP), 1, 1, 1)
				tt:AddLine(string.format("A win gives %d, a loss %d. Marks past %d are lost, so spend them before you reach it.", BGS.MARK_WIN, BGS.MARK_LOSS, BGS.MARK_CAP), DIM[1], DIM[2], DIM[3], true)
			end)
			strip.marks[i] = c
		end
		gp.strip = strip

		-- left: the list
		local list = Panel(gp, LIST_W, 418, "Premier Gear")
		list:SetPoint("TOPLEFT", 0, -112)
		list.canBuy = Text(list, "GameFontHighlightSmall", GOOD[1], GOOD[2], GOOD[3]); list.canBuy:SetPoint("TOPRIGHT", -14, -14)
		list.groups = {}
		for k, def in ipairs(GROUPS) do
			local b = FilterButton(list, def[2], 108, 22)
			b:SetPoint("TOPLEFT", 14 + (k - 1) * 114, -40)
			b:SetScript("OnClick", function() gp.group = def[1]; list.offset = 0; BGS.Refresh() end)
			b.key = def[1]
			list.groups[k] = b
		end
		list.sets = {}
		-- set picker: a recessed tray with a segmented switch, so it reads as a level below Armor
		local tray = CreateFrame("Frame", nil, list)
		tray:SetSize(LIST_W - 28, 24); tray:SetPoint("TOPLEFT", 14, -65)
		local tb = tray:CreateTexture(nil, "BACKGROUND"); tb:SetAllPoints(); tb:SetColorTexture(0, 0, 0, 0.38)
		local te = tray:CreateTexture(nil, "BORDER"); te:SetPoint("TOPLEFT", -1, 1); te:SetPoint("BOTTOMRIGHT", 1, -1)
		te:SetColorTexture(WAR_EDGE[1], WAR_EDGE[2], WAR_EDGE[3], 0.55)
		local tb2 = tray:CreateTexture(nil, "BORDER", nil, 1); tb2:SetAllPoints(); tb2:SetColorTexture(0.05, 0.04, 0.03, 1)
		local shade = tray:CreateTexture(nil, "BORDER", nil, 2); shade:SetPoint("TOPLEFT"); shade:SetPoint("TOPRIGHT"); shade:SetHeight(4)
		shade:SetColorTexture(0, 0, 0, 0.5)
		tray.label = Text(tray, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3]); tray.label:SetPoint("LEFT", 10, 0); tray.label:SetText("Your sets:")
		list.tray = tray
		local fc = FAC_COLOR[FacKey()]
		for k = 1, 3 do
			local b = CreateFrame("Button", nil, tray)
			b:SetSize(100, 18); b:SetPoint("LEFT", 78 + (k - 1) * 102, 0)
			b.fill = b:CreateTexture(nil, "ARTWORK"); b.fill:SetAllPoints()
			b.fill:SetColorTexture(1, 1, 1, 1)
			pcall(b.fill.SetGradient, b.fill, "VERTICAL", CreateColor(fc[1] * 0.45, fc[2] * 0.45, fc[3] * 0.45, 1), CreateColor(fc[1] * 0.75, fc[2] * 0.75, fc[3] * 0.75, 1))
			b.edge = b:CreateTexture(nil, "ARTWORK", nil, -1); b.edge:SetPoint("TOPLEFT", -1, 1); b.edge:SetPoint("BOTTOMRIGHT", 1, -1)
			b.edge:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.55)
			if k > 1 then
				local sep = tray:CreateTexture(nil, "ARTWORK"); sep:SetSize(1, 12); sep:SetPoint("RIGHT", b, "LEFT", -1, 0)
				sep:SetColorTexture(WAR_EDGE[1], WAR_EDGE[2], WAR_EDGE[3], 0.8); b.sep = sep
			end
			b.label = Text(b, "GameFontHighlightSmall"); b.label:SetPoint("CENTER", 0, 0)
			local hl = b:CreateTexture(nil, "HIGHLIGHT"); hl:SetAllPoints(); hl:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.08)
			function b:SetText(t) self.label:SetText(t) end
			function b:SetActive(on)
				self.on = on
				self.fill:SetShown(on); self.edge:SetShown(on)
				if on then self.label:SetTextColor(1, 1, 1) else self.label:SetTextColor(GOLD[1] * 0.85, GOLD[2] * 0.85, GOLD[3] * 0.85) end
			end
			b:SetScript("OnClick", function(self)
				pcall(PlaySound, SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or 856)
				gp.set = self.setIndex; list.offset = 0; BGS.Refresh()
			end)
			list.sets[k] = b
		end
		list.groupNote = Text(list, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3]); list.groupNote:SetPoint("TOPLEFT", 16, -72)
		list.groupNote:SetWidth(LIST_W - 32); list.groupNote:SetJustifyH("LEFT"); list.groupNote:SetWordWrap(false)
		local hdr = Text(list, "GameFontDisableSmall"); hdr:SetPoint("TOPLEFT", 20, -96); hdr:SetText("Item")
		local hdr2 = Text(list, "GameFontDisableSmall"); hdr2:SetPoint("TOPLEFT", 14 + 314, -96); hdr2:SetText("Cost")
		local hdr3 = Text(list, "GameFontDisableSmall"); hdr3:SetPoint("TOPRIGHT", -26, -96); hdr3:SetText("Status")
		local rowW = LIST_W - 28 - 14
		list.rows = {}
		for i = 1, ROWS do
			local r = CreateFrame("Button", nil, list)
			r:SetSize(rowW, ROW_H - 3); r:SetPoint("TOPLEFT", 14, -110 - (i - 1) * ROW_H)
			r:RegisterForClicks("LeftButtonUp")
			r.bg = r:CreateTexture(nil, "BACKGROUND"); r.bg:SetAllPoints(); r.bg:SetColorTexture(0.95, 0.80, 0.55, i % 2 == 0 and 0.045 or 0)
			r.sel = r:CreateTexture(nil, "BACKGROUND", nil, 1); r.sel:SetAllPoints(); r.sel:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.16); r.sel:Hide()
			local hlt = r:CreateTexture(nil, "HIGHLIGHT"); hlt:SetAllPoints(); hlt:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.10)
			r.icon = r:CreateTexture(nil, "ARTWORK"); r.icon:SetSize(22, 22); r.icon:SetPoint("LEFT", 6, 0)
			r.ring = War() and RoundIcon(r, r.icon, 22) or nil
			r.name = Text(r, "GameFontHighlightSmall"); r.name:SetPoint("TOPLEFT", 38, -2)
			r.name:SetWidth(272); r.name:SetJustifyH("LEFT"); r.name:SetWordWrap(false)
			r.sub = Text(r, "GameFontDisableSmall"); r.sub:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -1)
			r.sub:SetWidth(272); r.sub:SetJustifyH("LEFT"); r.sub:SetWordWrap(false)
			r.cost = Text(r, "GameFontHighlightSmall"); r.cost:SetPoint("LEFT", 314, 0)
			r.cost:SetWidth(124); r.cost:SetJustifyH("LEFT"); r.cost:SetWordWrap(false)
			r.pill = Pill(r, 16); r.pill:SetPoint("RIGHT", -4, 0)
			r:SetScript("OnClick", function(self)
				if not self.itemID then return end
				if IsModifiedClick and IsModifiedClick() and self.link and HandleModifiedItemClick then HandleModifiedItemClick(self.link) return end
				local db, guid = BGS.db, UnitGUID("player")
				db.gearGoal = db.gearGoal or {}
				db.gearGoal[guid] = (db.gearGoal[guid] ~= self.itemID) and self.itemID or nil
				BGS.Refresh()
			end)
			r:SetScript("OnEnter", function(self)
				if not self.itemID then return end
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				if not pcall(GameTooltip.SetItemByID, GameTooltip, self.itemID) then GameTooltip:SetText(self.fullName or "") end
				GameTooltip:AddLine("Click to make this your goal.", GOLD[1], GOLD[2], GOLD[3])
				GameTooltip:Show()
			end)
			r:SetScript("OnLeave", function() GameTooltip:Hide() end)
			list.rows[i] = r
		end
		list.empty = Text(list, "GameFontDisable"); list.empty:SetPoint("CENTER", 0, -20); list.empty:SetWidth(LIST_W - 60)
		list.note = Text(list, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
		list.note:SetPoint("BOTTOMLEFT", 14, 27); list.note:SetWidth(LIST_W - 28); list.note:SetJustifyH("LEFT"); list.note:SetWordWrap(false)
		list.hint = Text(list, "GameFontHighlightSmall", GOLD[1], GOLD[2], GOLD[3])
		list.hint:SetPoint("BOTTOMLEFT", 14, 11); list.hint:SetWidth(LIST_W - 28); list.hint:SetJustifyH("LEFT"); list.hint:SetWordWrap(false)
		list.offset = 0
		local function Wheel(_, delta)
			list.offset = math.max(0, math.min((list.total or 0) - ROWS, (list.offset or 0) - delta * 2))
			BGS.Refresh()
		end
		list:EnableMouseWheel(true)
		list:SetScript("OnMouseWheel", Wheel)
		local sb = CreateFrame("Slider", nil, list)
		sb:SetOrientation("VERTICAL")
		sb:SetSize(8, ROWS * ROW_H - 3); sb:SetPoint("TOPLEFT", 14 + rowW + 6, -110)
		local track = sb:CreateTexture(nil, "BACKGROUND"); track:SetAllPoints(); track:SetColorTexture(0, 0, 0, 0.45)
		local edge = sb:CreateTexture(nil, "BORDER"); edge:SetPoint("TOPLEFT", -1, 1); edge:SetPoint("BOTTOMRIGHT", 1, -1)
		edge:SetColorTexture(WAR_EDGE[1], WAR_EDGE[2], WAR_EDGE[3], 0.8)
		local thumb = sb:CreateTexture(nil, "OVERLAY"); thumb:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.85); thumb:SetSize(8, 40)
		sb:SetThumbTexture(thumb); sb.thumb = thumb
		sb:SetMinMaxValues(0, 1); sb:SetValueStep(1)
		if sb.SetObeyStepOnDrag then sb:SetObeyStepOnDrag(true) end
		sb:SetScript("OnValueChanged", function(_, v)
			if list.syncing then return end
			v = math.floor(v + 0.5)
			if v ~= list.offset then list.offset = v; BGS.Refresh() end
		end)
		sb:EnableMouseWheel(true); sb:SetScript("OnMouseWheel", Wheel)
		sb:Hide()
		list.scroll = sb
		gp.list = list

		-- right: your goal
		local goal = Panel(gp, GOAL_W, 418, "Your Goal")
		goal:SetPoint("TOPLEFT", list, "TOPRIGHT", 12, 0)
		local IW = GOAL_W - 28
		goal.icon = goal:CreateTexture(nil, "ARTWORK"); goal.icon:SetSize(40, 40); goal.icon:SetPoint("TOPLEFT", 20, -42)
		goal.ring = War() and RoundIcon(goal, goal.icon, 40) or nil
		goal.name = Text(goal, "GameFontNormal"); goal.name:SetPoint("TOPLEFT", 76, -42)
		goal.name:SetWidth(GOAL_W - 90); goal.name:SetJustifyH("LEFT"); goal.name:SetWordWrap(true); if goal.name.SetMaxLines then goal.name:SetMaxLines(2) end
		goal.sub = Text(goal, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3]); goal.sub:SetPoint("TOPLEFT", goal.name, "BOTTOMLEFT", 0, -4)
		goal.sub:SetWidth(GOAL_W - 90); goal.sub:SetJustifyH("LEFT"); goal.sub:SetWordWrap(false)
		-- hover the icon or name for the item's tooltip; shift-click links it in chat
		goal.hover = CreateFrame("Button", nil, goal)
		goal.hover:SetPoint("TOPLEFT", 14, -36); goal.hover:SetSize(GOAL_W - 28, 52)
		goal.hover:SetScript("OnEnter", function(self)
			if not goal.itemID then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			if not pcall(GameTooltip.SetItemByID, GameTooltip, goal.itemID) then GameTooltip:SetText(goal.name:GetText() or "") end
			GameTooltip:Show()
		end)
		goal.hover:SetScript("OnLeave", function() GameTooltip:Hide() end)
		goal.hover:SetScript("OnClick", function()
			if goal.link and IsModifiedClick and IsModifiedClick() and HandleModifiedItemClick then HandleModifiedItemClick(goal.link) end
		end)
		goal.bars = {}
		for i = 1, 2 do
			local y = -98 - (i - 1) * 36
			local l = Text(goal, "GameFontHighlightSmall"); l:SetPoint("TOPLEFT", 14, y)
			local v = Text(goal, "GameFontHighlightSmall"); v:SetPoint("TOPRIGHT", -14, y); v:SetJustifyH("RIGHT")
			local b = Bar(goal, IW, 10); b:SetPoint("TOPLEFT", 14, y - 16)
			goal.bars[i] = { l = l, v = v, b = b }
		end
		goal.head = Text(goal, "GameFontNormal", GOLD[1], GOLD[2], GOLD[3]); goal.head:SetPoint("TOPLEFT", 14, -170)
		-- what's needed: one row each (icon, a white headline with the amount in color, a dim pace line)
		goal.need = {}
		for i = 1, 4 do
			local n = {}
			n.icon = goal:CreateTexture(nil, "ARTWORK"); n.icon:SetSize(18, 18)
			if i == 1 then n.icon:SetPoint("TOPLEFT", goal.head, "BOTTOMLEFT", 0, -9)
			else n.icon:SetPoint("TOPLEFT", goal.need[i - 1].detail, "BOTTOMLEFT", -26, -9) end
			n.title = Text(goal, "GameFontHighlight"); n.title:SetPoint("TOPLEFT", n.icon, "TOPRIGHT", 8, 1)
			n.title:SetWidth(IW - 26); n.title:SetJustifyH("LEFT"); n.title:SetWordWrap(false)
			n.detail = Text(goal, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3]); n.detail:SetPoint("TOPLEFT", n.title, "BOTTOMLEFT", 0, -3)
			n.detail:SetWidth(IW - 26); n.detail:SetJustifyH("LEFT"); n.detail:SetWordWrap(true)
			goal.need[i] = n
		end
		goal.setL = Text(goal, "GameFontNormalSmall", GOLD[1], GOLD[2], GOLD[3]); goal.setL:SetPoint("BOTTOMLEFT", 14, 114)
		goal.dots = {}
		for i = 1, 6 do
			local d = goal:CreateTexture(nil, "ARTWORK"); d:SetSize(12, 12); d:SetPoint("BOTTOMLEFT", 14 + (i - 1) * 17, 96)
			goal.dots[i] = d
		end
		goal.setN = Text(goal, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3]); goal.setN:SetPoint("BOTTOMLEFT", 124, 96)
		goal.upL = Text(goal, "GameFontNormalSmall", 0.78, 0.55, 1); goal.upL:SetPoint("BOTTOMLEFT", 14, 74); goal.upL:SetText("Epic Upgrade")
		goal.up = Text(goal, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3]); goal.up:SetPoint("TOPLEFT", goal.upL, "BOTTOMLEFT", 0, -3)
		goal.up:SetWidth(IW); goal.up:SetJustifyH("LEFT"); goal.up:SetWordWrap(true)
		goal.clear = ActionButton(goal, "Clear Goal", 110, 22); goal.clear:SetPoint("BOTTOMLEFT", 14, 12)
		goal.clear:SetScript("OnClick", function()
			local db = BGS.db
			if db.gearGoal then db.gearGoal[UnitGUID("player")] = nil end
			BGS.Refresh()
		end)
		goal.empty = Text(goal, "GameFontDisable"); goal.empty:SetPoint("CENTER", 0, 0); goal.empty:SetWidth(IW - 20)
		goal.empty:SetText("Click an item on the left to make it your goal. EverBGStats shows what's missing and how many battlegrounds it takes at your pace.")
		gp.goal = goal
		return gp
	end

	local function SetMarks(gp, have)
		for _, c in ipairs(gp.strip.marks) do
			local n = have[c.key] or 0
			c.icon:SetTexture(MarkIcon(c.key))
			c.count:SetText(n .. "|cff8c8c99 / " .. BGS.MARK_CAP .. "|r")
			if n >= BGS.MARK_CAP then
				c.count:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
				c.label:SetText("Capped - spend some"); c.label:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
			else
				c.count:SetTextColor(1, 1, 1)
				c.label:SetText(BGS.MARK_BY_KEY[c.key].map); c.label:SetTextColor(DIM[1], DIM[2], DIM[3])
			end
		end
	end

	local function RefreshGoal(gp, have, farm)
		local goal = gp.goal
		local id = BGS.db.gearGoal and BGS.db.gearGoal[UnitGUID("player")]
		local e
		if id then for _, x in ipairs(BGS.GearAll()) do if x.id == id then e = x break end end end
		local show = e ~= nil
		for _, k in ipairs({ "icon", "name", "sub", "head", "clear" }) do goal[k]:SetShown(show) end
		for _, n in ipairs(goal.need) do n.icon:SetShown(false); n.title:SetShown(false); n.detail:SetShown(false) end
		if goal.ring then goal.ring:SetShown(show) end
		goal.empty:SetShown(not show)
		goal.hover:SetShown(show)
		if not show then goal.itemID, goal.link = nil, nil end
		local armor = show and e.group == "armor"
		goal.setL:SetShown(armor); goal.setN:SetShown(armor); goal.upL:SetShown(armor); goal.up:SetShown(armor)
		for _, d in ipairs(goal.dots) do d:SetShown(armor) end
		if not show then for _, b in ipairs(goal.bars) do b.l:Hide(); b.v:Hide(); b.b:Hide() end return end

		local name, q, icon, loc, link = BGS.GearInfo(e.id)
		local qc = QColor(q)
		goal.itemID, goal.link = e.id, link
		goal.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
		if goal.ring then goal.ring:Tint(qc) end
		goal.name:SetText(name or "Loading..."); goal.name:SetTextColor(qc[1], qc[2], qc[3])
		goal.sub:SetText(SubText(e, loc, true))
		local st = BGS.GearStatus(e, have)
		-- bars: marks, honor
		local bars = {}
		if e.mark and (e.marks or 0) > 0 then
			local m = BGS.MARK_BY_KEY[e.mark]
			bars[#bars + 1] = { m.map .. " Marks", have[e.mark] or 0, e.marks, MARK_TINT[e.mark] }
		end
		if (e.honor or 0) > 0 then bars[#bars + 1] = { "Honor", have.honor or 0, e.honor, GOLD } end
		for i, b in ipairs(goal.bars) do
			local d = bars[i]
			b.l:SetShown(d ~= nil); b.v:SetShown(d ~= nil); b.b:SetShown(d ~= nil)
			if d then
				b.l:SetText(d[1])
				b.v:SetText(Num(math.min(d[2], d[3])) .. " / " .. Num(d[3]))
				local done = d[2] >= d[3]
				if done then b.v:SetTextColor(GOOD[1], GOOD[2], GOOD[3]) else b.v:SetTextColor(1, 0.55, 0.45) end
				b.b.bar:SetStatusBarColor(d[4][1], d[4][2], d[4][3])
				b.b.bar:SetValue(math.min(1, d[2] / d[3]))
				b.b.bar.text:SetText("")
			end
		end
		-- what's still needed, with your pace
		local rows = {}
		local function Hex(c) return string.format("|cff%02x%02x%02x", c[1] * 255, c[2] * 255, c[3] * 255) end
		if st.owned then
			goal.head:SetText("You have this one"); goal.head:SetTextColor(GOOD[1], GOOD[2], GOOD[3])
		elseif st.buy then
			goal.head:SetText("You can buy this now"); goal.head:SetTextColor(GOOD[1], GOOD[2], GOOD[3])
			local src = BGS.GearSource(e.group)
			if src and src.npc then rows[#rows + 1] = { "Interface\\Icons\\INV_Misc_Coin_01", src.npc, src.zone or "" } end
		else
			goal.head:SetText("Still Needed"); goal.head:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
			if st.rank then
				local badge = string.format("Interface\\PvPRankBadges\\PvPRank%02d", st.rank)
				rows[#rows + 1] = { badge, Hex(GOLD) .. "Rank " .. st.rank .. "|r  " .. BGS.RankName(st.rank, PlayerFaction()),
					string.format("You're Rank %d. Overview shows your rank pace.", have.rank or 0) }
			end
			if st.marks then
				local m = BGS.MARK_BY_KEY[e.mark]
				local w = math.ceil(st.marks / BGS.MARK_WIN)
				rows[#rows + 1] = { MarkIcon(e.mark), Hex(MARK_TINT[e.mark]) .. st.marks .. "|r more " .. m.map .. " marks",
					string.format("%d %s or %d %s", w, w == 1 and "win" or "wins", st.marks, st.marks == 1 and "loss" or "losses") }
			end
			if st.honor then
				local detail = "Play a few battlegrounds to see your pace."
				if farm and farm.perMatch > 0 then
					local n = math.ceil(st.honor / farm.perMatch)
					detail = string.format("About %d %s %s (%s at your pace)", n, farm.map, n == 1 and "match" or "matches", Hours(st.honor / farm.hph * 3600))
				end
				rows[#rows + 1] = { HonorIcon(), Hex(GOLD) .. Num(st.honor) .. "|r more honor", detail }
			end
			if st.copper then rows[#rows + 1] = { "Interface\\MoneyFrame\\UI-GoldIcon", "Plus " .. Money(e.copper), "Paid in gold with the honor" } end
		end
		for i, n in ipairs(goal.need) do
			local r = rows[i]
			n.icon:SetShown(r ~= nil); n.title:SetShown(r ~= nil); n.detail:SetShown(r ~= nil)
			if r then
				if not pcall(n.icon.SetTexture, n.icon, r[1]) then n.icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark") end
				n.title:SetText(r[2]); n.detail:SetText(r[3])
			end
		end
		if armor then
			local set = {}
			for _, x in ipairs(BGS.GearItems("armor", e.set)) do if BGS.SET_SLOTS[x.slot] then set[#set + 1] = x end end
			local own = 0
			for _, x in ipairs(set) do if BGS.Owns(x.id) then own = own + 1 end end
			goal.setL:SetText((e.setName or "Premier") .. " Set Bonus")
			for i, d in ipairs(goal.dots) do
				if i <= own then d:SetColorTexture(qc[1], qc[2], qc[3], 1) else d:SetColorTexture(0.12, 0.09, 0.06, 1) end
			end
			goal.setN:SetText(string.format("%d of 6  (not wrists, waist)", own))
			goal.setN:SetWidth(GOAL_W - 138); goal.setN:SetWordWrap(false)
			local seal
			for _, x in ipairs(BGS.GearItems("seal")) do if x.slot == e.slot then seal = x end end
			if seal then
				goal.up:SetText(string.format("Emboldened %s Seal (%s honor, Rank %d) turns this piece Epic.", BGS.SEAL_NAMES[e.slot] or "", Num(seal.honor), seal.rank or 0))
			else
				goal.up:SetText("A Premier Emboldened Seal turns this piece Epic.")
			end
		end
	end

	function RefreshGear(gp)
		local have = BGS.GearHave()
		local farm = BestFarm()
		local strip, list = gp.strip, gp.list
		-- honor + marks
		local cap = select(2, BGS.Currency(BGS.HONOR_ID))
		cap = (cap and cap > 0) and cap or 25000
		strip.farmData = farm
		strip.honor:SetText(Num(have.honor))
		strip.honorL:SetText("honor held of " .. Num(cap))
		strip.bar.bar:SetValue(math.min(1, have.honor / cap)); strip.bar.bar.text:SetText("")
		local near = have.honor >= cap * 0.9
		strip.bar.bar:SetStatusBarColor(near and 1 or GOLD[1], near and 0.35 or GOLD[2], near and 0.3 or GOLD[3])
		strip.farm:SetText(farm and ("Best farm: " .. farm.map) or "Win 3 marks, lose 1. Marks stop at " .. BGS.MARK_CAP .. ".")
		SetMarks(gp, have)

		-- group + set buttons
		for _, b in ipairs(list.groups) do b:SetActive(b.key == gp.group) end
		local sets = BGS.GearSets()
		local okSet = false
		for _, s in ipairs(sets) do if s.index == gp.set then okSet = true end end
		if not okSet then gp.set = sets[1] and sets[1].index end
		local showSets = gp.group == "armor" and #sets > 1
		for k, b in ipairs(list.sets) do
			local s = sets[k]
			b:SetShown(showSets and s ~= nil)
			if s then b.setIndex = s.index; b:SetText(s.name); b:SetActive(s.index == gp.set) end
		end
		local src = BGS.GearSource(gp.group)
		local notes = {
			armor = #sets == 1 and (sets[1].name .. " set for your class") or (#sets == 0 and "" or nil),
			acc = "Cloaks and insignias, unlocked by rank",
			weapon = "Rank 14 weapons: Grand Marshal / High Warlord",
			seal = "Each seal turns a Premier piece Epic",
		}
		list.groupNote:SetText(notes[gp.group] or ""); list.groupNote:SetShown(not showSets)
		list.tray:SetShown(showSets)

		local items = gp.group == "armor" and (gp.set and BGS.GearItems("armor", gp.set) or {}) or BGS.GearItems(gp.group)
		list.total = #items
		list.offset = math.max(0, math.min(list.offset or 0, #items - ROWS))
		local goalID = BGS.db.gearGoal and BGS.db.gearGoal[UnitGUID("player")]
		local canBuy = 0
		for _, e in ipairs(items) do local st = BGS.GearStatus(e, have); if st.buy and not st.owned then canBuy = canBuy + 1 end end
		list.canBuy:SetText(canBuy > 0 and (canBuy .. " you can buy now") or "")
		for i, r in ipairs(list.rows) do
			local e = items[list.offset + i]
			if e then
				local name, q, icon, loc, link = BGS.GearInfo(e.id)
				local qc = QColor(q)
				r.itemID, r.link, r.fullName = e.id, link, name
				r.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
				if r.ring then r.ring:Tint(qc) end
				r.name:SetText(name and (name:gsub("^Premier ", "Prem. ")) or "Loading...")
				-- still too long (a few Rank 14 weapons): drop the prefix
				if name and (r.name:GetStringWidth() or 0) > 272 then r.name:SetText((name:gsub("^Premier ", ""))) end; r.name:SetTextColor(qc[1], qc[2], qc[3])
				r.sub:SetText(SubText(e, loc))
				r.cost:SetText(CostText(e))
				local txt, col = StatusText(BGS.GearStatus(e, have))
				r.pill:Set(txt, col)
				r.sel:SetShown(e.id == goalID)
				r:Show()
			else
				r.itemID = nil
				r:Hide()
			end
		end
		if not BGS.HasGearData() and #items == 0 then
			list.empty:SetText("Visit your faction's PvP vendors once and EverBGStats lists what they sell for honor and marks. (The EverBGStats_Data folder that comes with the download lists them for you.)")
		elseif #items == 0 then
			list.empty:SetText("Nothing listed here for your class yet.")
		else
			list.empty:SetText("")
		end
		list.empty:SetShown(#items == 0)
		local sb = list.scroll
		if #items > ROWS then
			list.syncing = true
			sb:SetMinMaxValues(0, #items - ROWS); sb:SetValue(list.offset)
			list.syncing = nil
			sb.thumb:SetHeight(math.max(18, sb:GetHeight() * ROWS / #items))
			sb:Show()
		else
			sb:Hide()
		end
		if src and src.npc then
			local how = src.builtin and "built-in list" or ("scanned " .. date("%b %d", src.at or time()))
			local full = string.format("%s, %s  -  %s", src.npc, src.zone or "?", how)
			list.note:SetText(full)
			local ok, w = pcall(list.note.GetUnboundedStringWidth, list.note)
			if ok and type(w) == "number" and w > (list.note:GetWidth() or LIST_W) then list.note:SetText(string.format("%s  -  %s", src.npc, how)) end
		else
			list.note:SetText("")
		end
		list.hint:SetText("Visit the vendor anytime to update this list.")
		RefreshGoal(gp, have, farm)
	end
end

-- =====================================================================
-- Window
-- =====================================================================
local TAB_ORDER = { { "weekly", "Weekly" }, { "history", "History" }, { "records", "Records" }, { "honor", "Honor, Rank & Rep" } }

-- =====================================================================
-- War Table theme: /bgs skin wartable
-- A dark wood war table with a wooden rim, your faction's crest, banner-cloth card ribbons,
-- loot-toast icon frames and faction title plates for tabs - all Blizzard artwork.
-- =====================================================================
local WAR_W, WAR_H = 920 + WIDEN, 690
-- with the faction art on, the table gets side gutters and a bottom shelf for it to stand in
local DECOR_PADX, DECOR_PADB = 40, 20

-- ---------- the hanging faction banner ----------
-- styles: "plain" (faction color gradient), "campaign" (the Campaign banner cloth turned upright),
-- "tabard" (gradient with the tabard window's fabric laid over it), "campaignshade" (cloth + deeper shading)
local BANNER_STYLES = { "custom", "plain", "campaign", "tabard", "campaignshade" }
local BANNER_NAMES = { custom = "Seth's banner art", plain = "1. Plain", campaign = "2. Campaign cloth", tabard = "3. Tabard fabric", campaignshade = "4. Cloth + shading" }

-- ---------- Seth's custom art (Interface\AddOns\EverBGStats\Art) ----------
-- w/h = the art's size inside its power-of-two canvas (top-left), so texcoords are w/canvasW, h/canvasH
local ART_PATH = "Interface\\AddOns\\EverBGStats\\Art\\"
local ART = {
	["alliance-banner"] = { 184, 239, 256, 256 }, ["horde-banner"] = { 182, 249, 256, 256 },
	["alliance-hand-cannon"] = { 171, 426, 256, 512 }, ["staff-of-jordan"] = { 127, 630, 128, 1024 },
	["horde-spear"] = { 135, 515, 256, 1024 }, ["horde-staff"] = { 188, 563, 256, 1024 },
	["orc-skull"] = { 97, 98, 128, 128 }, ["gnome-skull"] = { 98, 105, 128, 128 },
	["forever-backpack"] = { 133, 149, 256, 256 },
	["orcs-kill-count"] = { 75, 29, 128, 32 }, ["decor-shadow"] = { 128, 64, 128, 64 }, ["gnomes-kill-count"] = { 97, 26, 128, 32 },
	["glow-soft"] = { 64, 64, 64, 64 }, -- white radial glow for the atmosphere pulses (v2.3)
	["star-glint"] = { 64, 64, 64, 64 }, -- four-point star for the blade glint (v2.3.4)
	-- small table pieces (v2.4, Seth's art)
	["ammo-pouch-alliance"] = { 94, 93, 128, 128 }, ["free-action-potion-alliance"] = { 57, 74, 64, 128 },
	["intellect-scroll-horde"] = { 74, 42, 128, 64 }, ["healing-potion-horde"] = { 75, 107, 128, 128 },
}
-- put a piece of art on a texture; width or height given, the other follows the art's proportions
local function SetArt(t, name, w, h)
	local a = ART[name]
	if not a or not pcall(t.SetTexture, t, ART_PATH .. name) then return false end
	t:SetTexCoord(0, a[1] / a[3], 0, a[2] / a[4])
	if w and not h then h = w * a[2] / a[1] elseif h and not w then w = h * a[1] / a[2] end
	t:SetSize(w, h)
	return true
end

-- Atmosphere (v2.3): a slow, looping fade in and out, run by the game's animation system
-- (no per-frame addon code; it pauses while the window is closed). /bgs glow off turns it off.
function BGS.Pulse(t, lo, hi, dur, delay)
	if not t then return end
	if BGS.db and BGS.db.glow == false then t:Hide() return end
	t:SetAlpha(lo)
	local ok = pcall(function()
		local ag = t:CreateAnimationGroup()
		ag:SetLooping("BOUNCE")
		local a = ag:CreateAnimation("Alpha")
		a:SetFromAlpha(lo); a:SetToAlpha(hi); a:SetDuration(dur); a:SetSmoothing("IN_OUT")
		if delay and delay > 0 then C_Timer.After(delay, function() ag:Play() end) else ag:Play() end
	end)
	if not ok then t:SetAlpha((lo + hi) / 2) end
end
function BGS.GlowCommand(arg)
	arg = (arg or ""):lower()
	if arg == "off" then BGS.db.glow = false elseif arg == "on" then BGS.db.glow = nil
	else BGS.db.glow = (BGS.db.glow == false) and nil or false end
	BGS.Print("window glow " .. (BGS.db.glow == false and "off" or "on") .. " - type /reload to apply.  (/bgs glow on | off)")
end

-- A soft band of light that sweeps across a piece of art every so often, clipped to the art's
-- own shape (the art file is used as the mask). o: dir "down"|"right", band (px), alpha, color,
-- angle (radians), dur (sweep seconds), wait (seconds between sweeps), delay (first sweep).
function BGS.Gleam(fr, tex, name, o)
	if not (fr and tex) or (BGS.db and BGS.db.glow == false) then return end
	local a = ART[name]
	if not a then return end
	o = o or {}
	pcall(function()
		local sc = tex:GetHeight() / a[2]
		local w, h = tex:GetWidth(), tex:GetHeight()
		local mask = fr:CreateMaskTexture()
		mask:SetTexture(ART_PATH .. name, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
		mask:SetPoint("TOPLEFT", tex, "TOPLEFT")
		mask:SetSize(a[3] * sc, a[4] * sc) -- the whole canvas, so the art part lines up with the texture
		local b = fr:CreateTexture(nil, "ARTWORK", nil, 7)
		if not SetArt(b, "glow-soft", 10, 10) then b:Hide() return end
		b:SetBlendMode("ADD")
		local c = o.color or { 1, 0.95, 0.82 }
		b:SetVertexColor(c[1], c[2], c[3])
		b:SetAlpha(o.alpha or 0.5)
		b:AddMaskTexture(mask)
		local band = o.band or 30
		local dx, dy
		if o.dir == "right" then
			b:SetSize(band, h * 1.6); b:SetPoint("CENTER", tex, "LEFT", -band * 1.5, 0); dx, dy = w + band * 3, 0
		else
			b:SetSize(w * 1.8, band); b:SetPoint("CENTER", tex, "TOP", 0, band * 1.5); dy, dx = -(h + band * 3), 0
		end
		if o.angle then b:SetRotation(o.angle) end
		local ag = b:CreateAnimationGroup()
		ag:SetLooping("REPEAT")
		local t = ag:CreateAnimation("Translation")
		t:SetOffset(dx, dy); t:SetDuration(o.dur or 1.6); t:SetSmoothing("IN_OUT")
		t:SetStartDelay(o.wait or 7) -- parked off the art (so masked away) between sweeps
		if (o.delay or 0) > 0 then C_Timer.After(o.delay, function() ag:Play() end) else ag:Play() end
	end)
end

-- A star that waits hidden, fades in, turns while it shines, then fades out, and repeats.
-- Two stars turning opposite ways (a big one and a smaller, dimmer one) make it sparkle.
-- o: size (px), peak (alpha), wait (hidden seconds), show (visible seconds), spin (degrees), delay (first one)
function BGS.StarBurst(fr, tex, x, y, o)
	if not (fr and tex) or (BGS.db and BGS.db.glow == false) then return end
	o = o or {}
	local wait, show, peak = o.wait or 7, o.show or 2.4, o.peak or 0.75
	for k, spec in ipairs({ { 1, 1, o.spin or 70 }, { 0.62, 0.6, -(o.spin or 70) * 0.7 } }) do
		local t = fr:CreateTexture(nil, "ARTWORK", nil, 7)
		if not SetArt(t, "star-glint", (o.size or 32) * spec[1], (o.size or 32) * spec[1]) then t:Hide() return end
		t:SetPoint("CENTER", tex, "TOPLEFT", x, -y)
		t:SetBlendMode("ADD")
		t:SetVertexColor(1, 0.96, 0.86)
		t:SetAlpha(0)
		if k == 2 then t:SetRotation(math.rad(45)) end
		local ok = pcall(function()
			local ag = t:CreateAnimationGroup()
			ag:SetLooping("REPEAT")
			local fade = math.min(0.7, show / 3)
			local p = peak * spec[2]
			local a1 = ag:CreateAnimation("Alpha"); a1:SetFromAlpha(0); a1:SetToAlpha(p); a1:SetDuration(fade); a1:SetStartDelay(wait); a1:SetSmoothing("OUT")
			local a2 = ag:CreateAnimation("Alpha"); a2:SetFromAlpha(p); a2:SetToAlpha(p); a2:SetDuration(show - 2 * fade); a2:SetStartDelay(wait + fade)
			local a3 = ag:CreateAnimation("Alpha"); a3:SetFromAlpha(p); a3:SetToAlpha(0); a3:SetDuration(fade); a3:SetStartDelay(wait + show - fade); a3:SetSmoothing("IN")
			local r = ag:CreateAnimation("Rotation"); r:SetDegrees(spec[3]); r:SetDuration(show); r:SetStartDelay(wait)
			if (o.delay or 0) > 0 then C_Timer.After(o.delay, function() ag:Play() end) else ag:Play() end
		end)
		if not ok then t:Hide() end
	end
end

-- Rising motes (embers): a few soft dots that appear over an area, drift up with a little sideways
-- wander and fade in and out, then start again somewhere else. Same numbers as the preview page:
-- o: area {x0,y0,x1,y1} (art px), color, n (at once), size (px), peak, vx (+- art px/s),
--    vy {min,max} (art px/s up), life {min,max} (s). sc = art px -> screen px.
function BGS.Motes(fr, tex, sc, o)
	if not (fr and tex) or (BGS.db and BGS.db.glow == false) then return end
	local function rnd(a, b) return a + math.random() * (b - a) end
	for i = 1, o.n or 5 do
		local t = fr:CreateTexture(nil, "ARTWORK", nil, 7)
		if not SetArt(t, "glow-soft", o.size or 6.4, o.size or 6.4) then t:Hide() return end
		t:SetBlendMode("ADD")
		t:SetVertexColor(o.color[1], o.color[2], o.color[3])
		t:SetAlpha(0)
		local ok = pcall(function()
			local ag = t:CreateAnimationGroup()
			local mv = ag:CreateAnimation("Translation")
			local up = ag:CreateAnimation("Alpha"); up:SetFromAlpha(0); up:SetToAlpha(o.peak or 0.85); up:SetSmoothing("OUT")
			local down = ag:CreateAnimation("Alpha"); down:SetFromAlpha(o.peak or 0.85); down:SetToAlpha(0); down:SetSmoothing("IN")
			local function Spawn()
				local life = rnd(o.life[1], o.life[2])
				local x, y = rnd(o.area[1], o.area[3]), rnd(o.area[2], o.area[4])
				t:ClearAllPoints()
				t:SetPoint("CENTER", tex, "TOPLEFT", x * sc, -y * sc)
				mv:SetOffset(rnd(-(o.vx or 4), o.vx or 4) * life * sc, rnd(o.vy[1], o.vy[2]) * life * sc)
				mv:SetDuration(life)
				up:SetDuration(life / 2)
				down:SetDuration(life / 2); down:SetStartDelay(life / 2)
				ag:Play()
			end
			-- when one fades out, the next starts shortly after somewhere else on the area
			ag:SetScript("OnFinished", function() C_Timer.After(rnd(0, 0.6), Spawn) end)
			C_Timer.After(rnd(0, 2), Spawn)
		end)
		if not ok then t:Hide() end
	end
end

function BGS.MakeBanner(parent, style, facOverride)
	style = style or "custom" -- Seth's own banner art; the drawn styles stay in /bgs banners
	local fac = facOverride or FacKey()
	local mt = WAR_METAL[fac]
	if style == "custom" then
		-- Seth's painted banner with the faction crest laid over the cloth
		local ban = CreateFrame("Frame", nil, parent)
		local art = ban:CreateTexture(nil, "ARTWORK", nil, 0)
		local name = fac == "Horde" and "horde-banner" or "alliance-banner"
		if SetArt(art, name, 100) then
			art:SetPoint("TOPLEFT")
			ban:SetSize(art:GetWidth(), art:GetHeight())
			ban.custom = true
			local crest = ban:CreateTexture(nil, "OVERLAY", nil, 2)
			-- the cloth's centre sits slightly above the art's centre (rod at top, point at bottom)
			crest:SetSize(52, 59); crest:SetPoint("CENTER", ban, "CENTER", fac == "Horde" and -0.5 or 0, fac == "Horde" and 5 or 3)
			if pcall(crest.SetTexture, crest, "Interface\\Timer\\" .. fac .. "-Logo") then
				crest:SetTexCoord(0.2, 0.8, 0.2, 0.88)
				-- atmosphere: the crest catches the light now and then
				local cg = ban:CreateTexture(nil, "OVERLAY", nil, 3)
				cg:SetAllPoints(crest); cg:SetTexture("Interface\\Timer\\" .. fac .. "-Logo"); cg:SetTexCoord(0.2, 0.8, 0.2, 0.88)
				cg:SetBlendMode("ADD")
				BGS.Pulse(cg, 0, 0.40, 4.5, 0)
			else crest:Hide() end
			-- (a cloth gleam was tried in v2.3.1 and removed in v2.3.3; BGS.Gleam is kept for later:
			--  BGS.Gleam(ban, art, name, { dir = "right", band = 52, alpha = 0.27, angle = 0.35, dur = 2.0, wait = 8, delay = 2 }))
			return ban
		end
		ban:Hide() -- art file missing (e.g. before a full restart): fall back to the drawn banner
		style = "campaignshade"
	end
	local BW, BH = 76, 84
	local PH = BW / 2 -- height of the pointed bottom
	local yMax = (BH + PH) / BH
	local ban = CreateFrame("Frame", nil, parent)
	ban:SetSize(BW + 16, BH + 40)
	-- metal edge: a rectangle plus a rotated square for the point, 1-2 px larger than the cloth
	local edge = ban:CreateTexture(nil, "ARTWORK", nil, 0)
	edge:SetPoint("TOPLEFT", 6, -2); edge:SetSize(BW + 4, BH + 2); edge:SetColorTexture(mt.hi[1], mt.hi[2], mt.hi[3], 1)
	local anchor = CreateFrame("Frame", nil, ban); anchor:SetPoint("TOPLEFT", 8, -2); anchor:SetSize(BW, BH)
	local dsz = BW / 1.4142
	local pointEdge = ban:CreateTexture(nil, "ARTWORK", nil, 0)
	pointEdge:SetSize(dsz + 3, dsz + 3); pointEdge:SetPoint("CENTER", anchor, "BOTTOM", 0, 0)
	pointEdge:SetColorTexture(mt.hi[1], mt.hi[2], mt.hi[3], 1); pcall(pointEdge.SetRotation, pointEdge, math.rad(45))

	-- The cloth is drawn as the rectangle plus 1 px rows that narrow into the point, so every
	-- layer (color, fabric, shading) runs all the way to the tip. paint(tex, xa, xb, ya, yb) fills
	-- a piece given as fractions of the banner (y past 1 = inside the point).
	local pieces = { { 0, 1, 0, 1, 0, 0, BW, BH } }
	for i = 0, PH - 1 do
		local w = BW - 2 * i - 1
		if w < 1 then break end
		local x0 = (BW - w) / 2
		pieces[#pieces + 1] = { x0 / BW, (x0 + w) / BW, (BH + i) / BH, (BH + i + 1) / BH, x0, BH + i, w, 1 }
	end
	local function Layer(sub, paint)
		for _, pc in ipairs(pieces) do
			local t = ban:CreateTexture(nil, "ARTWORK", nil, sub)
			t:SetPoint("TOPLEFT", anchor, "TOPLEFT", pc[5], -pc[6]); t:SetSize(pc[7], pc[8])
			paint(t, pc[1], pc[2], pc[3], pc[4])
		end
	end
	local function Lerp(c1, c2, f) f = math.max(0, math.min(1, f)) return { c1[1] + (c2[1] - c1[1]) * f, c1[2] + (c2[2] - c1[2]) * f, c1[3] + (c2[3] - c1[3]) * f, (c1[4] or 1) + ((c2[4] or 1) - (c1[4] or 1)) * f } end

	local campaign = style == "campaign" or style == "campaignshade"
	local info = campaign and C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo("Campaign_" .. fac)
	if campaign and info and info.file then
		-- Campaign_<faction> cloth strip turned upright: its length runs down the banner
		local l, r, t0, b0 = info.leftTexCoord or 0, info.rightTexCoord or 1, info.topTexCoord or 0, info.bottomTexCoord or 1
		local x1, x2 = l + (r - l) * 0.08, l + (r - l) * 0.36
		local y1, y2 = t0 + (b0 - t0) * 0.04, t0 + (b0 - t0) * 0.80
		local function U(yf) return x1 + (x2 - x1) * yf end
		local function V(xf) return y2 + (y1 - y2) * xf end
		Layer(2, function(t, xa, xb, ya, yb)
			if pcall(t.SetTexture, t, info.file) then
				t:SetTexCoord(U(ya), V(xa), U(yb), V(xa), U(ya), V(xb), U(yb), V(xb))
				t:SetVertexColor(1.25, 1.25, 1.25)
			else VGrad(t, mt.f1, mt.f2) end
		end)
		-- shading that deepens toward the point
		local deep = style == "campaignshade"
		local top = { 0, 0, 0, deep and 0.15 or 0 }
		local bot = { mt.f2[1] * 0.6, mt.f2[2] * 0.6, mt.f2[3] * 0.6, deep and 0.85 or 0.55 }
		Layer(4, function(t, xa, xb, ya, yb) VGrad(t, Lerp(top, bot, ya / yMax), Lerp(top, bot, yb / yMax)) end)
		if deep then
			-- soft fold shadows down both sides (rectangle part)
			for side = 0, 1 do
				local fold = ban:CreateTexture(nil, "ARTWORK", nil, 5)
				fold:SetWidth(14); fold:SetPoint("TOP", anchor, side == 0 and "TOPLEFT" or "TOPRIGHT", side == 0 and 7 or -7, 0)
				fold:SetPoint("BOTTOM", anchor, side == 0 and "BOTTOMLEFT" or "BOTTOMRIGHT", 0, 0)
				fold:SetColorTexture(1, 1, 1, 1)
				local a0, a1 = side == 0 and 0.45 or 0, side == 0 and 0 or 0.45
				if not pcall(function() fold:SetGradient("HORIZONTAL", CreateColor(0, 0, 0, a0), CreateColor(0, 0, 0, a1)) end) then fold:Hide() end
			end
		end
	else
		-- plain faction gradient, continuing into the point
		Layer(2, function(t, xa, xb, ya, yb) VGrad(t, Lerp(mt.f1, mt.f2, ya), Lerp(mt.f1, mt.f2, yb)) end)
		if style == "tabard" then
			-- the tabard window's fabric laid over the color
			Layer(3, function(t, xa, xb, ya, yb)
				if pcall(t.SetTexture, t, "Interface\\TabardFrame\\TabardFrameBackground") then
					t:SetTexCoord(xa, xb, ya / yMax, yb / yMax)
					t:SetDesaturated(true); t:SetBlendMode("ADD"); t:SetAlpha(0.35)
				else t:Hide() end
			end)
		end
	end
	local cloth = anchor
	local rod = ban:CreateTexture(nil, "OVERLAY", nil, 1)
	rod:SetPoint("TOPLEFT", 0, -4); rod:SetSize(BW + 16, 6); VGrad(rod, mt.hi, mt.lo)
	local crest = ban:CreateTexture(nil, "OVERLAY", nil, 2)
	crest:SetSize(66, 75); crest:SetPoint("CENTER", cloth, "CENTER", 0, -16)
	if pcall(crest.SetTexture, crest, "Interface\\Timer\\" .. fac .. "-Logo") then
		crest:SetTexCoord(0.2, 0.8, 0.2, 0.88) -- trim the empty space around the logo
	else
		crest:SetSize(62, 67)
		if not SetAtlasSafe(crest, "charactercreate-icon-" .. fac) then crest:SetTexture("Interface\\Icons\\" .. FactionIcon()) end
	end
	return ban
end


-- keep the banner above the window border and title bar (the template's pieces sit on their own levels)
function BGS.PlaceBanner(f)
	if not f.banner then return end
	f.banner:ClearAllPoints()
	if f.banner.custom then f.banner:SetPoint("TOPLEFT", 10, 2) else f.banner:SetPoint("TOPLEFT", 16, 0) end
	BGS.RaiseBanner(f)
end
function BGS.RaiseBanner(f)
	if not f.banner then return end
	local top = f:GetFrameLevel()
	for _, child in ipairs({ f:GetChildren() }) do
		if child ~= f.banner and child.GetFrameLevel then top = math.max(top, child:GetFrameLevel()) end
	end
	f.banner:SetFrameLevel(top + 10)
end

-- ---------- bottom-corner ornaments (test: /bgs corners 0-5) ----------
local CORNER_STYLES = {
	{ key = "boss", name = "Boss banner filigree" },
	{ key = "bossflip", name = "Boss banner filigree, flipped" },
	{ key = "center", name = "Bottom-center filigree" },
	{ key = "diamond", name = "Diamond metal corners" },
	{ key = "garrison", name = "Garrison border corners" },
	{ key = "emblem", name = "Faction emblem (crest on crossed swords)" },
	{ key = "skull", name = "Boss banner skull" },
	{ key = "skullswords", name = "Skull over crossed swords" },
	{ key = "skullframe", name = "Skull in spiked filigree" },
}
function BGS.ApplyCorners(f)
	f = f or main
	if not (f and f.wartable) then return end
	if f.corners then f.corners:Hide() end
	local style = BGS.db.cornerStyle
	if not style or style == "none" then return end
	local cf = CreateFrame("Frame", nil, f)
	cf:SetAllPoints(); f.corners = cf
	local top = f:GetFrameLevel()
	for _, child in ipairs({ f:GetChildren() }) do
		if child ~= f.banner and child ~= cf and child.GetFrameLevel then top = math.max(top, child:GetFrameLevel()) end
	end
	cf:SetFrameLevel(top + 5)
	local function Gold(t) t:SetDesaturated(true); t:SetVertexColor(1, 0.80, 0.42) end
	local function Pair(atlasL, atlasR, w, h, flipV, dx, dy, tint)
		for i, side in ipairs({ "BOTTOMLEFT", "BOTTOMRIGHT" }) do
			local t = cf:CreateTexture(nil, "OVERLAY")
			t:SetSize(w, h)
			t:SetPoint(side, i == 1 and dx or -dx, dy)
			local ok
			if atlasR and i == 2 then ok = SetAtlasFlipped(t, atlasR, false, flipV)
			else ok = SetAtlasFlipped(t, atlasL, i == 2, flipV) end
			if not ok then t:Hide() elseif tint then Gold(t) end
		end
	end
	if style == "boss" then
		Pair("BossBanner-LeftFillagree", "BossBanner-RightFillagree", 72, 40, false, 2, 2, true)
	elseif style == "bossflip" then
		Pair("BossBanner-LeftFillagree", "BossBanner-RightFillagree", 72, 40, true, 2, 2, true)
	elseif style == "center" then
		local t = cf:CreateTexture(nil, "OVERLAY")
		t:SetSize(99, 42); t:SetPoint("BOTTOM", 0, -6)
		if SetAtlasFlipped(t, "BossBanner-BottomFillagree", false, false) then Gold(t) else t:Hide() end
	elseif style == "diamond" then
		Pair("UI-Frame-DiamondMetal-Header-CornerLeft", nil, 32, 39, true, 0, 0, false)
	elseif style == "garrison" then
		Pair("GarrMission_TopBorderCorner", nil, 44, 44, true, -2, -2, false)
	elseif style == "emblem" then
		Pair(FacKey() .. "Emblem", FacKey() .. "Emblem", 64, 64, false, -6, -6, false)
	elseif style == "skull" then
		Pair("BossBanner-SkullCircle", "BossBanner-SkullCircle", 40, 40, false, -4, -4, false)
	elseif style == "skullswords" then
		for i, side in ipairs({ "BOTTOMLEFT", "BOTTOMRIGHT" }) do
			local sw = cf:CreateTexture(nil, "OVERLAY", nil, 1)
			sw:SetSize(60, 56); sw:SetPoint(side, i == 1 and -8 or 8, -8)
			if not SetAtlasFlipped(sw, "pvptalents-warmode-swords", i == 2, false) then sw:Hide() end
			local sk = cf:CreateTexture(nil, "OVERLAY", nil, 2)
			sk:SetSize(32, 32); sk:SetPoint("CENTER", sw, "CENTER", 0, -2)
			if not SetAtlasFlipped(sk, "BossBanner-SkullCircle", false, false) then sk:Hide() end
		end
	elseif style == "skullframe" then
		Pair("BossBanner-TopFillagree", "BossBanner-TopFillagree", 96, 40, false, -10, -6, false)
	end
end

-- ---------- decor: Seth's faction art around the window edges (/bgs decor on|off) ----------
-- { art, anchor corner, x, y, width or nil, height or nil, draw order }
local DECOR = {
	Alliance = {
		{ "alliance-hand-cannon", "BOTTOMLEFT", -15, -4, nil, 250, 1 },
		{ "ammo-pouch-alliance", "BOTTOMLEFT", 74, 1, 48, nil, 0 },          -- behind the gun (layer 0 < 1)
		{ "free-action-potion-alliance", "BOTTOMLEFT", 109, 2, 30, nil, -1 }, -- behind the pouch (layer -1 < 0)
		{ "staff-of-jordan", "BOTTOMRIGHT", 7, 4, nil, 370, 1 },
		{ "forever-backpack", "BOTTOMRIGHT", 3, -1, 64, nil, 3 }, -- in front of the skull
		{ "orc-skull", "BOTTOMRIGHT", -47, 1, 52, nil, 2 },
		{ "orcs-kill-count", "BOTTOMRIGHT", -109, 16, 50, nil, 3, 0.7 },
	},
	Horde = {
		{ "horde-spear", "BOTTOMLEFT", -5, -2, nil, 300, 1 },
		{ "horde-staff", "BOTTOMRIGHT", 35, 34, nil, 340, 1 }, -- top level with the Alliance staff (374), bottom still behind the backpack
		{ "forever-backpack", "BOTTOMRIGHT", 7, 1, 70, nil, 3 }, -- in front of the skull and staff
		{ "gnome-skull", "BOTTOMLEFT", 66, 2, 50, nil, 0, nil, true },       -- behind the spear (layer 0 < 1), mirrored to face right
		{ "gnomes-kill-count", "BOTTOMLEFT", 122, 20, 64, nil, 3, 0.7 },
		{ "intellect-scroll-horde", "BOTTOMRIGHT", -78, 4, 44, nil, 1 },     -- behind the potion
		{ "healing-potion-horde", "BOTTOMRIGHT", -50, 3, 39, nil, 2 },       -- behind the backpack, clear of the History buttons
	},
}
-- soft contact shadows so the pieces stand on the table: { anchor corner, center x, center y, width, height, alpha }
local DECOR_SHADOWS = {
	Alliance = {
		{ "BOTTOMLEFT", 36, 6, 70, 14, 0.75 },   -- hand cannon
		{ "BOTTOMLEFT", 100, 6, 90, 14, 0.7 },   -- pouch + potion
		{ "BOTTOMRIGHT", -30, 6, 56, 12, 0.7 },  -- staff of Jordan
		{ "BOTTOMRIGHT", -50, 9, 130, 18, 0.8 }, -- skull + backpack
	},
	Horde = {
		{ "BOTTOMLEFT", 34, 6, 56, 12, 0.7 },    -- spear
		{ "BOTTOMLEFT", 92, 7, 70, 14, 0.75 },   -- gnome skull
		{ "BOTTOMRIGHT", -26, 8, 56, 12, 0.7 },  -- staff
		{ "BOTTOMRIGHT", -58, 9, 140, 18, 0.8 }, -- scroll + potion + backpack
	},
}
-- atmosphere glows on the decor art, in the art's own pixels (from its top-left):
-- { piece, x, y, size, {r,g,b}, low, high, seconds, delay }  halo = soft glow texture
-- { piece, x0, y0, x1, y1, low, high, seconds, delay, "inner" } = the art itself brightened (ADD) in that box
local DECOR_GLOWS = {
	Alliance = {
		{ "staff-of-jordan", 57, 45, 120, { 0.70, 0.45, 1.00 }, 0.10, 0.40, 2.8, 0 },     -- big crystal halo
		{ "staff-of-jordan", 38, 4, 80, 88, 0.00, 0.30, 2.8, 0, "inner" },               -- big crystal shimmer
		{ "staff-of-jordan", 26, 50, 34, { 0.75, 0.45, 1.00 }, 0.00, 0.45, 2.2, 0.7 },   -- small crystals twinkle
		{ "staff-of-jordan", 97, 60, 34, { 1.00, 0.55, 0.25 }, 0.00, 0.45, 3.1, 1.6 },
		{ "staff-of-jordan", 35, 75, 28, { 1.00, 0.55, 0.25 }, 0.00, 0.40, 2.6, 2.3 },
		{ "staff-of-jordan", 118, 118, 26, { 1.00, 0.55, 0.25 }, 0.00, 0.40, 3.4, 0.3 },
		{ "staff-of-jordan", 9, 128, 28, { 0.75, 0.45, 1.00 }, 0.00, 0.40, 2.9, 1.1 },
		{ "free-action-potion-alliance", 27, 47, 115, { 0.35, 0.65, 1.00 }, 0.15, 0.52, 3.0, 0.5 }, -- the potion's blue glow
		{ "free-action-potion-alliance", 26, 8, 57, 74, 0.00, 0.37, 3.0, 0.5, "inner" },             -- liquid shimmer (only the part not behind the pouch)
	},
	Horde = {
		{ "horde-staff", 107, 42, 130, { 1.00, 0.22, 0.18 }, 0.10, 0.45, 3.2, 0 },        -- orb halo
		{ "horde-staff", 76, 10, 140, 76, 0.00, 0.28, 3.2, 0, "inner" },                -- orb shimmer
		{ "horde-staff", 65, 115, 20, { 1.00, 0.30, 0.10 }, 0.00, 0.35, 4.0, 1.5 },      -- ember in the skull's eye
		-- the molten spear: two overlapping pulses on different rhythms read as a lava flicker
		{ "horde-spear", 18, 0, 118, 252, 0.00, 0.32, 1.7, 0, "inner" },
		{ "horde-spear", 18, 0, 118, 252, 0.00, 0.18, 2.6, 0.9, "inner" },
		{ "horde-spear", 62, 130, 150, { 1.00, 0.42, 0.10 }, 0.04, 0.26, 2.2, 0.4 },    -- heat around the blade
		{ "horde-spear", 65, 245, 50, { 1.00, 0.50, 0.15 }, 0.10, 0.55, 1.9, 0.2 },     -- the gem below it
	},
}
-- rising motes: { piece, Motes options } (same values as the preview page's "Rising motes")
local DECOR_MOTES = {
	Alliance = {
		{ "staff-of-jordan", { area = { 15, 0, 115, 110 }, color = { 0.75, 0.55, 1 }, n = 4, size = 6.4, peak = 0.85,
			vx = 4, vy = { 12, 20 }, life = { 2.2, 3.6 } } }, -- arcane flecks off the crystals
	},
	Horde = {
		{ "horde-spear", { area = { 25, 20, 100, 240 }, color = { 1, 0.55, 0.15 }, n = 5, size = 6.4, peak = 0.85,
			vx = 4, vy = { 12, 20 }, life = { 2.2, 3.6 } } }, -- embers off the molten blade
	},
}
-- blade stars: { piece, x, y (art px), StarBurst options }
local DECOR_STARS = {
	Alliance = {
		{ "alliance-hand-cannon", 80, 6, { size = 30, peak = 0.75, wait = 7, show = 2.4, spin = 70, delay = 3 } }, -- the blade's top (left) tip
	},
	Horde = {},
}
-- gleams: { piece, Gleam options }
local DECOR_GLEAMS = {
	Alliance = {
		-- removed in v2.3.3 (Seth): { "alliance-hand-cannon", { dir = "down", band = 72, alpha = 0.40, angle = -0.45, dur = 2.2, wait = 9, delay = 4 } },
	},
	Horde = {},
}
local function AddDecorGlows(d, f)
	for _, m in ipairs(DECOR_MOTES[FacKey()] or {}) do
		local piece, a = d.pieces and d.pieces[m[1]], ART[m[1]]
		if piece and a then BGS.Motes(d, piece, piece:GetHeight() / a[2], m[2]) end
	end
	for _, st in ipairs(DECOR_STARS[FacKey()] or {}) do
		local piece, a = d.pieces and d.pieces[st[1]], ART[st[1]]
		if piece and a then
			local sc = piece:GetHeight() / a[2]
			BGS.StarBurst(d, piece, st[2] * sc, st[3] * sc, st[4])
		end
	end
	for _, g in ipairs(DECOR_GLEAMS[FacKey()] or {}) do
		local piece = d.pieces and d.pieces[g[1]]
		if piece then BGS.Gleam(d, piece, g[1], g[2]) end
	end
	for _, g in ipairs(DECOR_GLOWS[FacKey()] or {}) do
		local piece = d.pieces and d.pieces[g[1]]
		local a = ART[g[1]]
		if piece and a then
			local sc = piece:GetHeight() / a[2]
			if g[10] == "inner" then
				local t = d:CreateTexture(nil, "ARTWORK", nil, 4)
				if pcall(t.SetTexture, t, ART_PATH .. g[1]) then
					t:SetTexCoord(g[2] / a[3], g[4] / a[3], g[3] / a[4], g[5] / a[4])
					t:SetSize((g[4] - g[2]) * sc, (g[5] - g[3]) * sc)
					t:SetPoint("TOPLEFT", piece, "TOPLEFT", g[2] * sc, -g[3] * sc)
					t:SetBlendMode("ADD")
					BGS.Pulse(t, g[6], g[7], g[8], g[9])
				end
			else
				local t = d:CreateTexture(nil, "ARTWORK", nil, 5)
				if SetArt(t, "glow-soft", g[4] * sc, g[4] * sc) then
					t:SetPoint("CENTER", piece, "TOPLEFT", g[2] * sc, -g[3] * sc)
					t:SetVertexColor(g[5][1], g[5][2], g[5][3])
					t:SetBlendMode("ADD")
					BGS.Pulse(t, g[6], g[7], g[8], g[9])
				else t:Hide() end -- glow file missing until a full game restart
			end
		end
	end
end

-- in front of everything: border, title bar, panels, cards, the scoreboard overlay
function BGS.RaiseDecor(f)
	if not (f and f.decor) then return end
	local top = f:GetFrameLevel() + 60
	for _, child in ipairs({ f:GetChildren() }) do
		if child ~= f.decor and child ~= f.banner and child.GetFrameLevel then top = math.max(top, child:GetFrameLevel() + 20) end
	end
	f.decor:SetFrameLevel(top)
end
function BGS.ApplyDecor(f)
	f = f or main
	if not (f and f.wartable) then return end
	if f.decor then f.decor:Hide() end
	if BGS.db.decor == false then f:SetClampRectInsets(0, 0, 0, 0) return end
	local d = CreateFrame("Frame", nil, f)
	d:SetAllPoints(); f.decor = d
	BGS.RaiseDecor(f)
	for _, sh in ipairs(DECOR_SHADOWS[FacKey()] or {}) do
		local t = d:CreateTexture(nil, "ARTWORK", nil, 0)
		if SetArt(t, "decor-shadow", sh[4], sh[5]) then t:SetPoint("CENTER", f, sh[1], sh[2], sh[3]); t:SetAlpha(sh[6]) else t:Hide() end
	end
	d.pieces = {}
	for _, p in ipairs(DECOR[FacKey()] or {}) do
		local t = d:CreateTexture(nil, "ARTWORK", nil, p[7] or 1)
		if SetArt(t, p[1], p[5], p[6]) then
			t:SetPoint(p[2], f, p[2], p[3], p[4]); t:SetAlpha(p[8] or 1); d.pieces[p[1]] = t
			if p[9] then -- mirror left-right
				local a = ART[p[1]]
				t:SetTexCoord(a[1] / a[3], 0, 0, a[2] / a[4])
			end
		else t:Hide() end
	end
	AddDecorGlows(d, f)
	-- keep the art that hangs outside the window on screen when it's dragged to an edge
	f:SetClampRectInsets(-20, 30, 0, -10)
end

local function WarFrame()
	-- Blizzard's window frame and border (the same PortraitFrameTemplate EverCalendar uses), with the
	-- portrait slot left to our hanging banner; a hand-drawn metal rim only if the template is missing
	local okT, f = pcall(CreateFrame, "Frame", "EverBGStatsFrame", UIParent, "PortraitFrameTemplate")
	local blizz = okT and f
	if not blizz then f = CreateFrame("Frame", "EverBGStatsFrame", UIParent) end
	f.wartable, f.native, f.blizzFrame = true, true, blizz and true or nil
	if blizz then
		pcall(function()
			if f.PortraitContainer then f.PortraitContainer:Hide() end
			if f.portrait then f.portrait:Hide() end
			if f.Bg then f.Bg:Hide() end
			if f.TopTileStreaks then f.TopTileStreaks:Hide() end
			-- the border without the round portrait ring (the banner hangs there instead)
			if NineSliceUtil and f.NineSlice then NineSliceUtil.ApplyLayoutByName(f.NineSlice, "ButtonFrameTemplateNoPortrait") end
		end)
	end
	local fac = FacKey()
	local fc, mt = FAC_COLOR[fac], Metal()
	-- the Blizzard border's left edge sits a few px in from the frame edge, so start the table there
	local L = blizz and 5 or 0
	local function Grid(cols, rows, layer, sub, setter)
		local tw, th = (WAR_W - L) / cols, WAR_H / rows
		for r = 0, rows - 1 do
			for c = 0, cols - 1 do
				local t = f:CreateTexture(nil, layer, nil, sub)
				t:SetSize(tw + 0.5, th + 0.5)
				t:SetPoint("TOPLEFT", L + c * tw, -r * th)
				setter(t, r * cols + c + 1)
			end
		end
	end
	-- the table: dark wood, tiled
	Grid(4, 3, "BACKGROUND", -6, function(t)
		if not SetAtlasSafe(t, "Garr_InfoBox-BackgroundTile") and not pcall(t.SetTexture, t, "Interface\\Garrison\\GarrisonUIBackground") then
			t:SetColorTexture(0.16, 0.11, 0.07, 1)
		end
		t:SetVertexColor(0.40, 0.33, 0.28)
	end)
	-- a faint battle map drawn on the table
	Grid(4, 3, "BACKGROUND", -5, function(t, i)
		if pcall(t.SetTexture, t, "Interface\\WorldMap\\ArathiBasin\\ArathiBasin" .. i) then
			t:SetDesaturated(true); t:SetVertexColor(0.95, 0.85, 0.65); t:SetAlpha(0.07)
		else t:Hide() end
	end)
	-- vignette: darker toward the bottom and under the header
	local shade = f:CreateTexture(nil, "BACKGROUND", nil, -4)
	shade:SetPoint("TOPLEFT", L, 0); shade:SetPoint("BOTTOMRIGHT"); VGrad(shade, { 0, 0, 0, 0.05 }, { 0, 0, 0, 0.45 })
	local head = f:CreateTexture(nil, "BACKGROUND", nil, -3)
	head:SetPoint("TOPLEFT", L, 0); head:SetPoint("TOPRIGHT"); head:SetHeight(90); VGrad(head, { 0, 0, 0, 0.5 }, { 0, 0, 0, 0 })
	-- thin metal rim: dark band, lit inner edge, black gap, faint faction line
	if not blizz then
	Outline(f, 0, 7, mt.lo, "BORDER", 0)
	Outline(f, 0, 1, { 0, 0, 0, 1 }, "BORDER", 1)
	Outline(f, 7, 1, mt.hi, "BORDER", 2)
	Outline(f, 8, 2, { 0, 0, 0, 1 }, "BORDER", 2)
	Outline(f, 10, 1, { fc[1], fc[2], fc[3], 0.45 }, "BORDER", 3)
	-- metallic finish on the 7 px band: a rounded sheen (bright down the middle, darker at the
	-- edges, like a metal rod) plus a faint brushed grain from the rock texture
	local RB = 7
	local function Band(side)
		local h = side == "TOP" or side == "BOTTOM"
		local frame = CreateFrame("Frame", nil, f)
		if side == "TOP" then frame:SetPoint("TOPLEFT", 1, -1); frame:SetPoint("TOPRIGHT", -1, -1); frame:SetHeight(RB - 1)
		elseif side == "BOTTOM" then frame:SetPoint("BOTTOMLEFT", 1, 1); frame:SetPoint("BOTTOMRIGHT", -1, 1); frame:SetHeight(RB - 1)
		elseif side == "LEFT" then frame:SetPoint("TOPLEFT", 1, -RB); frame:SetPoint("BOTTOMLEFT", 1, RB); frame:SetWidth(RB - 1)
		else frame:SetPoint("TOPRIGHT", -1, -RB); frame:SetPoint("BOTTOMRIGHT", -1, RB); frame:SetWidth(RB - 1) end
		frame:SetFrameLevel(f:GetFrameLevel())
		local a = f:CreateTexture(nil, "BORDER", nil, 1)
		local b = f:CreateTexture(nil, "BORDER", nil, 1)
		if h then
			a:SetPoint("TOPLEFT", frame); a:SetPoint("BOTTOMRIGHT", frame, "RIGHT")
			b:SetPoint("TOPLEFT", frame, "LEFT"); b:SetPoint("BOTTOMRIGHT", frame)
		else
			a:SetPoint("TOPLEFT", frame); a:SetPoint("BOTTOMRIGHT", frame, "BOTTOM")
			b:SetPoint("TOPLEFT", frame, "TOP"); b:SetPoint("BOTTOMRIGHT", frame)
		end
		-- keep the overall color close to the plain band (Seth likes it): a modest highlight, slightly darker edges
		local lit = { mt.lo[1] + (mt.hi[1] - mt.lo[1]) * 0.55, mt.lo[2] + (mt.hi[2] - mt.lo[2]) * 0.55, mt.lo[3] + (mt.hi[3] - mt.lo[3]) * 0.55 }
		local dark = { mt.lo[1] * 0.75, mt.lo[2] * 0.75, mt.lo[3] * 0.75 }
		local function G(t, c1, c2) -- c1 at the outer side, c2 toward the middle
			t:SetColorTexture(1, 1, 1, 1)
			local ok = pcall(function()
				if h then
					-- vertical gradient: min = bottom, max = top
					if t == a then t:SetGradient("VERTICAL", CreateColor(c2[1], c2[2], c2[3], 1), CreateColor(c1[1], c1[2], c1[3], 1))
					else t:SetGradient("VERTICAL", CreateColor(c1[1], c1[2], c1[3], 1), CreateColor(c2[1], c2[2], c2[3], 1)) end
				else
					if t == a then t:SetGradient("HORIZONTAL", CreateColor(c1[1], c1[2], c1[3], 1), CreateColor(c2[1], c2[2], c2[3], 1))
					else t:SetGradient("HORIZONTAL", CreateColor(c2[1], c2[2], c2[3], 1), CreateColor(c1[1], c1[2], c1[3], 1)) end
				end
			end)
			if not ok then t:SetColorTexture(mt.lo[1], mt.lo[2], mt.lo[3], 1) end
		end
		G(a, dark, lit); G(b, dark, lit)
		-- battle-worn finish: grime, scratches and specks from Blizzard's stone textures, each at its
		-- own scale and offset so the wear never repeats evenly along the frame
		local len = h and WAR_W or WAR_H
		local off = ({ TOP = 0.13, BOTTOM = 0.57, LEFT = 0.31, RIGHT = 0.79 })[side]
		local function Wear(file, scale, blend, alpha, vc, sub, shift)
			local t = f:CreateTexture(nil, "BORDER", nil, sub)
			t:SetAllPoints(frame)
			if not pcall(t.SetTexture, t, file, "REPEAT", "REPEAT") then t:Hide() return end
			t:SetDesaturated(true); t:SetBlendMode(blend); t:SetAlpha(alpha)
			if vc then t:SetVertexColor(vc[1], vc[2], vc[3]) end
			local o = off + (shift or 0)
			if h then t:SetTexCoord(o, o + len / scale, o, o + (RB - 1) / scale)
			else t:SetTexCoord(o, o + (RB - 1) / scale, o, o + len / scale) end
		end
		Wear("Interface\\FrameGeneral\\UI-Background-Rock", 160, "BLEND", 0.55, { 0.22, 0.19, 0.16 }, 2, 0)      -- grime
		Wear("Interface\\FrameGeneral\\UI-Background-Marble", 110, "ADD", 0.28, nil, 3, 0.37)                    -- scratches
		Wear("Interface\\FrameGeneral\\UI-Background-Rock", 60, "ADD", 0.16, nil, 3, 0.71)                       -- specks
		Wear("Interface\\FrameGeneral\\UI-Background-Marble", 300, "BLEND", 0.35, { 0.12, 0.10, 0.08 }, 4, 0.19) -- dark patches
	end
	for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do Band(side) end
	end
	-- hanging faction banner in the top-left (style picked with /bgs banners)
	f.banner = BGS.MakeBanner(f, BGS.db.bannerStyle)
	BGS.PlaceBanner(f)
	-- corner ornaments are parked (Seth: none for now); /bgs corners still previews them live
	-- title + close button: the template's own when we have it
	if blizz and f.SetTitle then
		pcall(f.SetTitle, f, "EverBGStats")
	else
		f.titleText = Text(f, "GameFontNormalLarge", GOLD[1], GOLD[2], GOLD[3])
		f.titleText:SetShadowColor(0, 0, 0, 1); f.titleText:SetShadowOffset(1, -2)
		f.titleText:SetPoint("TOP", 0, -16)
		function f:SetTitle(t) self.titleText:SetText(t) end
		f:SetTitle("EverBGStats")
		local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
		close:SetPoint("TOPRIGHT", -8, -8)
		close:SetScript("OnClick", function() f:Hide() end) -- the template's HideUIPanel is blocked in combat
	end
	-- metal line under the tabs, fading out at both ends
	for side = 0, 1 do
		local t = f:CreateTexture(nil, "ARTWORK")
		t:SetHeight(2)
		if side == 0 then t:SetPoint("TOPLEFT", 18, -82); t:SetPoint("TOPRIGHT", f, "TOP", 0, -82)
		else t:SetPoint("TOPLEFT", f, "TOP", 0, -82); t:SetPoint("TOPRIGHT", -18, -82) end
		t:SetColorTexture(1, 1, 1, 1)
		local a0, a1 = side == 0 and 0 or 0.9, side == 0 and 0.9 or 0
		if not pcall(function() t:SetGradient("HORIZONTAL", CreateColor(mt.hi[1], mt.hi[2], mt.hi[3], a0), CreateColor(mt.hi[1], mt.hi[2], mt.hi[3], a1)) end) then
			t:SetColorTexture(mt.hi[1], mt.hi[2], mt.hi[3], 0.5)
		end
	end
	return f
end

-- Tabs: engraved metal plates; the active one is filled with your faction's color.
local function WarTabs()
	if not main.wartable then return false end
	local mt = Metal()
	local prev
	for _, def in ipairs(TAB_ORDER) do
		local b = CreateFrame("Button", nil, main)
		b.text = b:CreateFontString(nil, "OVERLAY")
		b.text:SetFontObject(GameFontNormal); Bump(b.text)
		b.text:SetShadowColor(0, 0, 0, 1); b.text:SetShadowOffset(1, -1)
		b.text:SetPoint("CENTER", 0, -1)
		b.text:SetText(def[2])
		b:SetSize((b.text:GetStringWidth() or 80) + 34, 30)
		-- plate with rounded top corners: edge pieces + quarter circles, fill pieces on top
		local R = 5
		b.edge = {}
		local function EdgeTex() local t = b:CreateTexture(nil, "BACKGROUND", nil, 0); b.edge[#b.edge + 1] = t; return t end
		local et = EdgeTex(); et:SetPoint("TOPLEFT", R, 0); et:SetPoint("TOPRIGHT", -R, 0); et:SetHeight(1)
		local el = EdgeTex(); el:SetPoint("TOPLEFT", 0, -R); el:SetPoint("BOTTOMLEFT", 0, 0); el:SetWidth(1)
		local er = EdgeTex(); er:SetPoint("TOPRIGHT", 0, -R); er:SetPoint("BOTTOMRIGHT", 0, 0); er:SetWidth(1)
		b.edgeBottom = b:CreateTexture(nil, "BORDER", nil, 1); b.edgeBottom:SetPoint("BOTTOMLEFT"); b.edgeBottom:SetPoint("BOTTOMRIGHT"); b.edgeBottom:SetHeight(1)
		b.edge[#b.edge + 1] = b.edgeBottom
		for _, side in ipairs({ "TOPLEFT", "TOPRIGHT" }) do
			local c = Circle(b, R * 2, { 1, 1, 1, 1 }, "BACKGROUND", 0)
			c:SetPoint("CENTER", b, side, side == "TOPLEFT" and R or -R, -R)
			b.edge[#b.edge + 1] = c
		end
		b.fill = b:CreateTexture(nil, "BACKGROUND", nil, 2); b.fill:SetPoint("TOPLEFT", 1, -R); b.fill:SetPoint("BOTTOMRIGHT", -1, 0)
		b.fillTop = {}
		local ft = b:CreateTexture(nil, "BACKGROUND", nil, 2); ft:SetPoint("TOPLEFT", R, -1); ft:SetPoint("TOPRIGHT", -R, -1); ft:SetHeight(R - 1)
		b.fillTop[1] = ft
		for _, side in ipairs({ "TOPLEFT", "TOPRIGHT" }) do
			local c = Circle(b, R * 2 - 2, { 1, 1, 1, 1 }, "BACKGROUND", 1)
			c:SetPoint("CENTER", b, side, side == "TOPLEFT" and R or -R, -R)
			b.fillTop[#b.fillTop + 1] = c
		end
		b.shine = b:CreateTexture(nil, "BORDER", nil, 2); b.shine:SetPoint("TOPLEFT", R, -1); b.shine:SetPoint("TOPRIGHT", -R, -1); b.shine:SetHeight(1)
		b.shine:SetColorTexture(1, 1, 1, 0.2)
		local hl = b:CreateTexture(nil, "HIGHLIGHT"); hl:SetPoint("TOPLEFT", 1, -1); hl:SetPoint("BOTTOMRIGHT", -1, 0)
		hl:SetColorTexture(1, 0.85, 0.5, 0.08)
		if prev then b:SetPoint("BOTTOMLEFT", prev, "BOTTOMRIGHT", 6, 0) else b:SetPoint("BOTTOMLEFT", main, "TOPLEFT", 116, -82) end
		b:SetScript("OnClick", function()
			pcall(PlaySound, SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB or 841)
			BGS.Show(def[1])
		end)
		function b:SetActive(on)
			if on then
				VGrad(self.fill, mt.f1, mt.f2)
				for _, t in ipairs(self.fillTop) do t:SetColorTexture(mt.f1[1], mt.f1[2], mt.f1[3], 1) end
				for _, e in ipairs(self.edge) do e:SetColorTexture(mt.hi[1], mt.hi[2], mt.hi[3], 1) end
				self.edgeBottom:Hide()
				self.text:SetTextColor(1, 1, 1)
			else
				VGrad(self.fill, { 0.17, 0.13, 0.10 }, { 0.08, 0.055, 0.035 })
				for _, t in ipairs(self.fillTop) do t:SetColorTexture(0.17, 0.13, 0.10, 1) end
				for _, e in ipairs(self.edge) do e:SetColorTexture(mt.lo[1], mt.lo[2], mt.lo[3], 1) end
				self.edgeBottom:Show()
				self.text:SetTextColor(0.80, 0.73, 0.58)
			end
		end
		tabs[def[1]] = b
		prev = b
	end
	return true
end

-- ---------- Settings page (gear button next to the character filter) ----------
-- Most of these were slash commands only. Values and changes live in Settings.lua (BGS.SetSetting),
-- shared with the Options > AddOns entry.
local function BuildSettings(p)
	p.rows = {}
	local head = Text(p, "GameFontNormalLarge", GOLD[1], GOLD[2], GOLD[3])
	head:SetPoint("TOPLEFT", TopIndent(), -2); head:SetText("Settings")
	local CW = HALF
	local function card(x, title)
		local c = Panel(p, CW, 100, title)
		c:SetPoint("TOPLEFT", x, -34)
		c.y = -46
		return c
	end
	-- one setting: a label, a row of choice buttons, an optional note under them
	local function row(c, key, label, choices, bw, note)
		local l = Text(c, "GameFontHighlight")
		l:SetPoint("TOPLEFT", 16, c.y - 5)
		l:SetWidth(148); l:SetJustifyH("LEFT"); l:SetWordWrap(false)
		l:SetText(label)
		local r = { label = l, btns = {} }
		for i, ch in ipairs(choices) do
			local b = FilterButton(c, ch[2], bw, 24)
			b:SetPoint("TOPLEFT", 168 + (i - 1) * (bw + 6), c.y)
			b.value = ch[1]
			b:SetScript("OnClick", function()
				pcall(PlaySound, SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or 856)
				BGS.SetSetting(key, ch[1])
			end)
			r.btns[i] = b
		end
		if note then
			r.note = Text(c, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
			r.note:SetPoint("TOPLEFT", 168, c.y - 30)
			r.note:SetWidth(CW - 184); r.note:SetJustifyH("LEFT"); r.note:SetWordWrap(true)
			r.note:SetText(note)
			local nh = r.note:GetStringHeight() or 0
			c.y = c.y - 30 - math.max(14, nh) - 14
		else
			c.y = c.y - 38
		end
		p.rows[key] = r
		return r
	end

	local g = card(0, "General")
	row(g, "minimap", "Minimap button", { { "show", "Shown" }, { "hide", "Hidden" } }, 112)
	row(g, "popup", "Weekly popup", { { "on", "On" }, { "off", "Off" } }, 112,
		"Last week's report card, the first time you log in after the weekly reset.")
	row(g, "chat", "Chat summary", { { "on", "On" }, { "off", "Off" } }, 112,
		"One line in chat after each match: result, kills, honor and Rank Points.")
	row(g, "scale", "Window size", BGS.SCALES, 76)
	row(g, "pos", "Window position", { { "reset", "Reset to Center" } }, 152)
	local hint = Text(g, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
	hint:SetPoint("TOPLEFT", 16, g.y - 6)
	hint:SetText("Type |cffe8b04b/bgs help|r in chat for every command.")
	g:SetHeight(-g.y + 32)

	local k = card(CW + 12, "Look")
	row(k, "glow", "Window effects", { { "on", "On" }, { "off", "Off" } }, 112,
		"Staff glows, embers and the blade star on the war table. Changes apply after a reload.")
	p.reload = ActionButton(k, "Reload Now", 112, 22)
	p.reload:SetPoint("TOPLEFT", 168, k.y - 2)
	p.reload:SetScript("OnClick", function() ReloadUI() end)
	k.y = k.y - 34
	local lh = Text(k, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
	lh:SetPoint("TOPLEFT", 16, k.y - 6)
	lh:SetText("Also in |cffe8b04bOptions > AddOns > EverBGStats|r.")
	k:SetHeight(-k.y + 32)

	-- Thank You: credit for the gear data, under the Look card
	local t = Panel(p, CW, 100, "Thank You")
	t:SetPoint("TOPLEFT", k, "BOTTOMLEFT", 0, -12)
	local cr = Text(t, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
	cr:SetPoint("TOPLEFT", 16, -44); cr:SetWidth(CW - 32); cr:SetJustifyH("LEFT"); cr:SetWordWrap(true); cr:SetSpacing(2)
	cr:SetText("The Honor Gear lists are built from |cffffffffLootwise|r by Jamiea (GPLv2), shipped in the separate "
		.. "EverBGStats_Data download under the GPLv2. Thank you for mapping WoW Forever's PvP rewards.")
	t:SetHeight(44 + math.max(28, cr:GetStringHeight() or 28) + 18)
end

local function RefreshSettings(p)
	local val = BGS.SettingValues()
	for key, r in pairs(p.rows) do
		for _, b in ipairs(r.btns) do b:SetActive(val[key] == b.value) end
	end
	p.reload:SetShown(BGS.GlowPending())
end

local BUILD = { weekly = BuildWeekly, history = BuildHistory, records = BuildRecords, honor = BuildHonor, settings = BuildSettings }
local REFRESH = { weekly = RefreshWeekly, history = RefreshHistory, records = RefreshRecords, honor = RefreshHonor, settings = RefreshSettings }

local function BuildMain()
	local padX, padB = 0, 0
	if BGS.db.decor ~= false then padX, padB = DECOR_PADX, DECOR_PADB end
	WAR_W, WAR_H = 920 + WIDEN + 2 * padX, 690 + padB
	main = WarFrame() -- the War Table look is the only window style
	main.padX, main.padB = padX, padB
	main:SetSize(WAR_W, WAR_H)
	main:SetScale(BGS.db.scale or 1) -- Settings > Window size
	BGS.glowAtBuild = (BGS.db.glow ~= false) -- effects are drawn once; a change shows "Reload Now"
	main:SetFrameStrata("HIGH")
	main:SetToplevel(true)
	main:SetClampedToScreen(true)
	local pt = BGS.db.point
	if pt then main:SetPoint(pt[1], UIParent, pt[3], pt[4], pt[5]) else main:SetPoint("CENTER") end
	main:EnableMouse(true)
	main:SetMovable(true)
	main:RegisterForDrag("LeftButton")
	main:SetScript("OnDragStart", main.StartMoving)
	main:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local a, _, b, x, y = self:GetPoint()
		BGS.db.point = { a, "UIParent", b, x, y }
	end)
	main:Hide()
	_G.EverBGStatsFrame = main
	tinsert(UISpecialFrames, "EverBGStatsFrame")


	main.filter = FilterButton(main, "All Characters", 210, 24, true)
	main.filter:SetPoint("TOPRIGHT", -26 - padX, -54)
	main.filter:SetScript("OnClick", function(self) ShowFilterMenu(self) end)
	main:HookScript("OnHide", function() if menu then menu:Hide() end end)

	-- gear: opens the Settings page inside the window (click again to go back)
	main.gear = FilterButton(main, "", 30, 24)
	main.gear:SetPoint("RIGHT", main.filter, "LEFT", -6, 0)
	local gi = main.gear:CreateTexture(nil, "OVERLAY")
	gi:SetSize(16, 16); gi:SetPoint("CENTER")
	local gear = "Interface\\Icons\\INV_Misc_Gear_01"
	if GetFileIDFromPath then
		local ok, id = pcall(GetFileIDFromPath, "Interface\\Buttons\\UI-OptionsButton")
		if ok and id and id ~= 0 then gear = "Interface\\Buttons\\UI-OptionsButton" end
	end
	gi:SetTexture(gear)
	main.gear:SetScript("OnClick", function()
		pcall(PlaySound, SOUNDKIT and SOUNDKIT.IG_CHARACTER_INFO_TAB or 841)
		if current == "settings" then BGS.Show(BGS.settingsBack or "weekly")
		else BGS.settingsBack = current; BGS.Show("settings") end
	end)
	main.gear:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
		GameTooltip:AddLine("Settings")
		GameTooltip:AddLine("Minimap button, weekly popup, chat summary, window size and effects.", 1, 1, 1, true)
		GameTooltip:Show()
	end)
	main.gear:SetScript("OnLeave", function() GameTooltip:Hide() end)

	WarTabs()

	for key, build in pairs(BUILD) do
		local p = CreateFrame("Frame", nil, main)
		p:SetFrameLevel(main:GetFrameLevel() + 20) -- above the decor art (set before building, so children follow)
		p:SetPoint("TOPLEFT", 30 + padX, -96)
		p:SetPoint("BOTTOMRIGHT", -30 - padX, 30 + padB)
		if key ~= "weekly" then
			-- a darker cloth under list-style tabs keeps small text readable on the wood
			local cloth = p:CreateTexture(nil, "BACKGROUND", nil, -8)
			cloth:SetPoint("TOPLEFT", -6, 4); cloth:SetPoint("BOTTOMRIGHT", 6, -6)
			cloth:SetColorTexture(0.03, 0.02, 0.015, 0.45)
		end
		build(p)
		p:Hide()
		panels[key] = p
	end
	BGS.ApplyDecor(main)
	BGS.RaiseBanner(main)
	main:SetScript("OnShow", function() BGS.Refresh() end)
end

function BGS.Refresh()
	if not main or not main:IsShown() then return end
	if main.wartable then BGS.RaiseDecor(main); BGS.RaiseBanner(main) end
	main.filter.text:SetText(FilterLabel())
	if main.native then pcall(function() main:SetTitle("EverBGStats") end) end
	for key, p in pairs(panels) do
		p:SetShown(key == current)
		if tabs[key] then tabs[key]:SetActive(key == current) end
	end
	if main.gear then main.gear:SetActive(current == "settings") end
	local intro = main.wartable and BGS.warIntro and current ~= "weekly" -- Weekly runs its own intro
	local ok, err = pcall(REFRESH[current], panels[current])
	if not ok then BGS.Print("display error: " .. tostring(err)) end
	if intro then
		BGS.warIntro = nil
		local n = 0
		for _, f in ipairs(animFrames) do
			if f:IsVisible() then
				n = n + 1
				FadeIn(f, 0.03 * n)
				if f.countTarget and f.value then CountUp(f.value, f.countTarget, f.countFmt, 0.8, 0.05 + 0.03 * n) end
			end
		end
	end
end

-- Default the character filter to the character you're playing (if it has matches yet),
-- until you pick something from the list this session.
local function DefaultFilter()
	if BGS.filterChosen then return end
	local me = UnitGUID("player")
	BGS.filterChar = nil
	if not me then return end
	for _, m in ipairs(BGS.Matches()) do
		if m.char == me then BGS.filterChar = me return end
	end
end

function BGS.Show(tab)
	DefaultFilter()
	if not main then BuildMain() end
	if (tab and tab ~= current) or not main:IsShown() then BGS.warIntro = true end
	if tab then current = tab end
	if tab ~= "history" and panels.history then panels.history.detail:Hide() end
	main:Show()
	BGS.Refresh()
end

function BGS.Toggle()
	if main and main:IsShown() then main:Hide() else BGS.Show() end
end

function BGS.OnMatchRecorded()
	BGS.viewWeek = nil
	BGS.Refresh()
end

-- First login after the weekly reset: show last week's report card.
function BGS.CheckWeeklyPopup()
	local db = BGS.db
	local ws = BGS.WeekStart()
	local last = db.lastWeekSeen
	db.lastWeekSeen = ws
	if not db.weeklyPopup or not last or last == ws then return end
	local lastWeek = ws - BGS.WEEK
	if #S.Filter(db.matches, { week = lastWeek }) == 0 then return end
	BGS.viewWeek = lastWeek
	BGS.Show("weekly")
	BGS.Print("here's your report card for last week. (/bgs popup turns this off)")
end

-- =====================================================================
-- Export (CSV in a copyable text box) and Reset
-- =====================================================================
local CSV_COLS = {
	{ "date", function(m) return date("%Y-%m-%d %H:%M", m.t) end },
	{ "season", function(m) return m.season or "" end },
	{ "season_week", function(m) return m.seasonWeek or "" end },
	{ "battleground", function(m) return m.map or "" end },
	{ "character", function(m) return m.name or "" end },
	{ "class", function(m) return m.class or "" end },
	{ "level", function(m) return m.level or "" end },
	{ "faction", function(m) return m.faction or "" end },
	{ "result", function(m) return m.result == "W" and "Win" or (m.result == "D" and "Draw" or "Loss") end },
	{ "killing_blows", function(m) return m.kb or 0 end },
	{ "honorable_kills", function(m) return m.hk or 0 end },
	{ "deaths", function(m) return m.deaths or 0 end },
	{ "damage", function(m) return m.dmg or 0 end },
	{ "healing", function(m) return m.heal or 0 end },
	{ "honor", function(m) return m.honor or 0 end },
	{ "rank_points", function(m) return m.rankPts or 0 end },
	{ "rank_holiday_bonus", function(m) return m.rankBonus or 0 end },
	{ "match_seconds", function(m) return m.duration or 0 end },
	{ "queue_seconds", function(m) return m.queue or 0 end },
	{ "spec", function(m) return m.spec or "" end },
	{ "talents", function(m) return m.talents or "" end },
	{ "role", function(m) return m.role == "HEALER" and "Healer" or "Damage" end },
	{ "led_team", function(m) return (m.topKB or m.topDmg or m.topHeal) and "Yes" or "No" end },
	{ "rep_faction", function(m) local r = RepInfo(m) return r and table.concat(r.names, " / ") or "" end },
	{ "rep_gained", function(m) local r = RepInfo(m) return r and r.total or "" end },
	{ "rep_standing", function(m)
		local r = RepInfo(m)
		local st = r and m.repStanding and m.repStanding[r.names[1]]
		return st and st.label or ""
	end },
}

-- Tab-separated: Google Sheets and Excel both split tabs into columns on paste (commas only split in Excel).
local function CsvCell(v)
	return (tostring(v):gsub("[\t\r\n]", " "))
end

function BGS.BuildCSV(list)
	local lines, head = {}, {}
	local cols = {}
	for i, c in ipairs(CSV_COLS) do cols[i] = c end
	-- one column per battleground objective seen (flag_captures, bases_assaulted, ...)
	local used = {}
	for _, o in ipairs(S.Objectives(list)) do
		local key = o.name:lower():gsub("[^%w]+", "_"):gsub("^_+", ""):gsub("_+$", "")
		-- same name on two maps (Flag Captures in WSG and Darkspear Islands): add the map
		if key ~= "" and used[key] and o.map then
			key = key .. "_" .. o.map:lower():gsub("[^%w]+", "_"):gsub("^_+", ""):gsub("_+$", "")
		end
		if key == "" or used[key] then key = key .. "_" .. o.id end
		used[key] = true
		local id = o.id
		cols[#cols + 1] = { key, function(m) return m.obj and m.obj[id] or "" end }
	end
	local CSV_COLS = cols
	for i, c in ipairs(CSV_COLS) do head[i] = c[1] end
	lines[1] = table.concat(head, "\t")
	for _, m in ipairs(list) do
		local row = {}
		for i, c in ipairs(CSV_COLS) do row[i] = CsvCell(c[2](m)) end
		lines[#lines + 1] = table.concat(row, "\t")
	end
	return table.concat(lines, "\n")
end

local exportFrame
function BGS.ShowExport(list, note)
	list = list or Filtered()
	if #list == 0 then BGS.Print("no matches to export yet.") return end
	if not exportFrame then
		local f = Box(UIParent, 0.05, 0.055, 0.075, 0.98, 0.35)
		if War() then f:SetBackdropColor(0.07, 0.055, 0.04, 0.98); local hi = Metal().hi; f:SetBackdropBorderColor(hi[1], hi[2], hi[3], 1) end
		f:SetSize(720, 460)
		f:SetPoint("CENTER")
		f:SetFrameStrata("DIALOG")
		f:SetToplevel(true)
		f:EnableMouse(true)
		f:SetMovable(true)
		f:RegisterForDrag("LeftButton")
		f:SetScript("OnDragStart", f.StartMoving)
		f:SetScript("OnDragStop", f.StopMovingOrSizing)
		_G.EverBGStatsExportFrame = f
		tinsert(UISpecialFrames, "EverBGStatsExportFrame")
		local title = Text(f, "GameFontNormalLarge", GOLD[1], GOLD[2], GOLD[3])
		title:SetPoint("TOPLEFT", 16, -14)
		title:SetText("Export Matches")
		f.info = Text(f, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
		f.info:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
		local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
		close:SetPoint("TOPRIGHT", 2, 2)
		close:SetScript("OnClick", function() f:Hide() end)
		local bg = Box(f, 0.02, 0.02, 0.03, 1)
		bg:SetPoint("TOPLEFT", 14, -64)
		bg:SetPoint("BOTTOMRIGHT", -14, 44)
		local scroll = CreateFrame("ScrollFrame", nil, bg, "UIPanelScrollFrameTemplate")
		scroll:SetPoint("TOPLEFT", 8, -8)
		scroll:SetPoint("BOTTOMRIGHT", -28, 8)
		local edit = CreateFrame("EditBox", nil, scroll)
		edit:SetMultiLine(true)
		edit:SetAutoFocus(false)
		edit:SetFontObject(ChatFontNormal)
		edit:SetWidth(640)
		edit:SetScript("OnEscapePressed", function() f:Hide() end)
		edit:SetScript("OnTextChanged", function(self, user) if user then self:SetText(f.csv or "") self:HighlightText() end end)
		scroll:SetScrollChild(edit)
		f.edit = edit
		local sel = ActionButton(f, "Select All", 110, 24)
		sel:SetPoint("BOTTOMLEFT", 14, 12)
		sel:SetScript("OnClick", function() edit:SetFocus(); edit:HighlightText() end)
		local hint = Text(f, "GameFontHighlightSmall", DIM[1], DIM[2], DIM[3])
		hint:SetPoint("LEFT", sel, "RIGHT", 12, 0)
		hint:SetText("Then press Ctrl+C and paste into cell A1 of Google Sheets or Excel - columns split automatically.")
		exportFrame = f
	end
	exportFrame.csv = BGS.BuildCSV(list)
	exportFrame.info:SetText(string.format("%d matches  -  %s%s", #list, BGS.filterChar and "selected character only" or "all characters",
		note and ("  -  " .. note) or ""))
	exportFrame.edit:SetText(exportFrame.csv)
	exportFrame:Show()
	exportFrame.edit:SetFocus()
	exportFrame.edit:HighlightText()
end

-- Reset: one character (the selected one, or the one you're on) or everything. Always confirmed.
local function CharName(guid)
	for _, m in ipairs(BGS.db.matches) do if m.char == guid then return m.name end end
	return UnitName("player") or "this character"
end

local function DeleteCharacter(guid)
	local name = CharName(guid)
	local keep, removed = {}, 0
	for _, m in ipairs(BGS.db.matches) do
		if m.char == guid then removed = removed + 1 else keep[#keep + 1] = m end
	end
	BGS.db.matches = keep
	BGS.db.lastMatch = nil
	if BGS.filterChar == guid then BGS.filterChar, BGS.filterChosen = nil, nil end
	BGS.Print(string.format("deleted %d matches for %s.", removed, name))
	BGS.Refresh()
end

local function DeleteAll()
	local n = #BGS.db.matches
	wipe(BGS.db.matches)
	wipe(BGS.db.weeks)
	BGS.db.lastMatch = nil
	BGS.filterChar, BGS.filterChosen = nil, nil
	BGS.viewWeek = nil
	BGS.Print(string.format("deleted all %d matches. Settings were kept.", n))
	BGS.Refresh()
end

StaticPopupDialogs["EVERBGSTATS_RESET"] = {
	text = "EverBGStats: what do you want to delete?\n\n%s",
	button1 = "This Character",
	button3 = "Everything",
	button2 = CANCEL or "Cancel",
	OnAccept = function(self, data) DeleteCharacter(data) end,
	OnAlt = function() StaticPopup_Show("EVERBGSTATS_RESET_ALL", #BGS.db.matches) end,
	timeout = 0, whileDead = true, hideOnEscape = true, showAlert = true, preferredIndex = 3,
}

StaticPopupDialogs["EVERBGSTATS_RESET_ALL"] = {
	text = "Delete ALL %d saved battlegrounds for every character?\n\nThis can't be undone.",
	button1 = "Delete Everything",
	button2 = CANCEL or "Cancel",
	OnAccept = function() DeleteAll() end,
	timeout = 0, whileDead = true, hideOnEscape = true, showAlert = true, preferredIndex = 3,
}

function BGS.ConfirmReset()
	if #BGS.db.matches == 0 then BGS.Print("nothing to reset - no matches saved.") return end
	local guid = BGS.filterChar or UnitGUID("player")
	local n = 0
	for _, m in ipairs(BGS.db.matches) do if m.char == guid then n = n + 1 end end
	local text = string.format("This Character: %s (%d matches)\nEverything: all %d matches", CharName(guid), n, #BGS.db.matches)
	local dialog = StaticPopup_Show("EVERBGSTATS_RESET", text)
	if dialog then dialog.data = guid end
end

