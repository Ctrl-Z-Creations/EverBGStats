-- EverBGStats: settings shared by the in-window Settings page (gear button, UI.lua) and the entry in
-- the game's Options > AddOns list. Every change is live except Window effects, which need a reload.
local _, ns = ...
local BGS = ns.BGS

BGS.SCALES = { { "0.8", "Small" }, { "0.9", "Medium" }, { "1", "Large" } }

-- current value of each setting, as the strings the choice buttons use
function BGS.SettingValues()
	local db = BGS.db
	return {
		minimap = db.minimap.hide and "hide" or "show",
		popup = db.weeklyPopup and "on" or "off",
		chat = db.chatSummary and "on" or "off",
		glow = db.glow == false and "off" or "on",
		scale = tostring(db.scale or 1),
	}
end

-- Window effects are drawn when the window is first built, so a change waits for a reload
function BGS.GlowPending()
	return BGS.glowAtBuild ~= nil and BGS.glowAtBuild ~= (BGS.db.glow ~= false)
end

function BGS.SetSetting(key, v)
	local db = BGS.db
	if key == "minimap" then
		db.minimap.hide = (v == "hide")
		if BGS.UpdateMinimap then BGS.UpdateMinimap() end
	elseif key == "popup" then db.weeklyPopup = (v == "on")
	elseif key == "chat" then db.chatSummary = (v == "on")
	elseif key == "glow" then db.glow = (v == "off") and false or nil
	elseif key == "scale" then
		db.scale = tonumber(v)
		if db.scale == 1 then db.scale = nil end
		if EverBGStatsFrame then EverBGStatsFrame:SetScale(db.scale or 1) end
	elseif key == "pos" then
		db.point = nil
		if EverBGStatsFrame then EverBGStatsFrame:ClearAllPoints(); EverBGStatsFrame:SetPoint("CENTER") end
	end
	if BGS.Refresh then BGS.Refresh() end
	if BGS.optionsPanel and BGS.optionsPanel:IsVisible() and BGS.optionsPanel.Sync then BGS.optionsPanel.Sync() end
end

-- ---------- Options > AddOns > EverBGStats ----------
local function Check(parent, y, key, label, note)
	local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	cb:SetPoint("TOPLEFT", 16, y)
	local fs = cb.Text or cb.text or parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	fs:ClearAllPoints(); fs:SetPoint("LEFT", cb, "RIGHT", 4, 1)
	fs:SetFontObject(GameFontHighlight); fs:SetText(label)
	if note then
		local n = parent:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
		n:SetPoint("TOPLEFT", cb, "BOTTOMLEFT", 30, 4)
		n:SetWidth(520); n:SetJustifyH("LEFT"); n:SetText(note)
	end
	cb:SetScript("OnClick", function(self)
		local on = self:GetChecked() and true or false
		if key == "minimap" then BGS.SetSetting(key, on and "show" or "hide")
		else BGS.SetSetting(key, on and "on" or "off") end
	end)
	cb.key = key
	return cb
end

local function Plain(parent, text, w)
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(w or 110, 22); b:SetText(text)
	return b
end

local function BuildOptions()
	local f = CreateFrame("Frame")
	f.name = "EverBGStats"
	local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", 16, -16); title:SetText("EverBGStats")
	local sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	sub:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
	sub:SetText("Battleground history and stats. The same options are on the gear button in the EverBGStats window.")
	local open = Plain(f, "Open EverBGStats", 150)
	open:SetPoint("TOPRIGHT", -16, -14)
	open:SetScript("OnClick", function()
		if SettingsPanel and SettingsPanel:IsShown() then pcall(HideUIPanel, SettingsPanel) end
		BGS.Show("settings")
	end)

	f.checks = {
		Check(f, -64, "minimap", "Minimap button"),
		Check(f, -96, "popup", "Weekly report popup", "Shows last week's report card the first time you log in after the weekly reset."),
		Check(f, -142, "chat", "Chat summary after each match", "One line in chat with your result, kills, honor and Rank Points."),
		Check(f, -188, "glow", "Window effects", "Staff glows, embers and the blade star on the war table. Applies after a reload."),
	}
	local reload = Plain(f, "Reload Now", 110)
	reload:SetPoint("LEFT", f.checks[4].Text or f.checks[4], "RIGHT", 16, 0)
	reload:SetScript("OnClick", function() ReloadUI() end)

	local sl = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	sl:SetPoint("TOPLEFT", 20, -246); sl:SetText("Window size")
	f.scaleBtns = {}
	for i, s in ipairs(BGS.SCALES) do
		local b = Plain(f, s[2], 90)
		b:SetPoint("TOPLEFT", 140 + (i - 1) * 96, -242)
		b:SetScript("OnClick", function() BGS.SetSetting("scale", s[1]) end)
		b.value = s[1]
		f.scaleBtns[i] = b
	end
	local pl = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	pl:SetPoint("TOPLEFT", 20, -280); pl:SetText("Window position")
	local pos = Plain(f, "Reset to Center", 140)
	pos:SetPoint("TOPLEFT", 140, -276)
	pos:SetScript("OnClick", function() BGS.SetSetting("pos") end)

	local hint = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
	hint:SetPoint("TOPLEFT", 20, -318)
	hint:SetText("Type |cffe8b04b/bgs help|r in chat for every command.")

	local th = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	th:SetPoint("TOPLEFT", 20, -352); th:SetText("Thank You")
	local cr = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	cr:SetPoint("TOPLEFT", th, "BOTTOMLEFT", 0, -6); cr:SetWidth(560); cr:SetJustifyH("LEFT"); cr:SetWordWrap(true)
	cr:SetText("The Honor Gear lists are built from |cffffffffLootwise|r by Jamiea (GPLv2), shipped in the separate "
		.. "EverBGStats_Data download under the GPLv2. Thank you for mapping WoW Forever's PvP rewards.")

	function f.Sync()
		if not BGS.db then return end
		local val = BGS.SettingValues()
		for _, cb in ipairs(f.checks) do
			cb:SetChecked(cb.key == "minimap" and val.minimap == "show" or cb.key ~= "minimap" and val[cb.key] == "on")
		end
		for _, b in ipairs(f.scaleBtns) do
			-- the picked size reads as pressed: disabled button = current choice
			b:SetEnabled(b.value ~= val.scale)
		end
		reload:SetShown(BGS.GlowPending())
	end
	f:SetScript("OnShow", f.Sync)

	-- modern Settings API first, the old Interface Options list as a fallback
	local ok = pcall(function()
		local cat = Settings.RegisterCanvasLayoutCategory(f, "EverBGStats")
		Settings.RegisterAddOnCategory(cat)
		BGS.optionsCategory = cat
	end)
	if not ok and InterfaceOptions_AddCategory then pcall(InterfaceOptions_AddCategory, f) end
	BGS.optionsPanel = f
end

BGS.On("PLAYER_LOGIN", function() pcall(BuildOptions) end)
