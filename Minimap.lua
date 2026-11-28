-- EverBGStats: minimap button (click = open, drag = move) with a quick weekly tooltip.
local _, ns = ...
local BGS = ns.BGS

local button

local function Place()
	local angle = math.rad(BGS.db.minimap.angle or 215)
	local r = (Minimap:GetWidth() / 2) + 5
	button:ClearAllPoints()
	button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * r, math.sin(angle) * r)
end

local function DragUpdate()
	local mx, my = Minimap:GetCenter()
	local px, py = GetCursorPosition()
	local s = Minimap:GetEffectiveScale()
	BGS.db.minimap.angle = math.deg(math.atan2(py / s - my, px / s - mx)) % 360
	Place()
end

local function Tooltip(self)
	GameTooltip:SetOwner(self, "ANCHOR_LEFT")
	GameTooltip:AddLine("EverBGStats", 0.91, 0.69, 0.29)
	local s = BGS.Stats.Summary(BGS.Stats.Filter(BGS.db.matches, { week = BGS.WeekStart() }))
	if s.n > 0 then
		GameTooltip:AddDoubleLine("This week", string.format("%d-%d  (%s)", s.wins, s.losses, BGS.Pct(s.winRate)), 1, 1, 1, 1, 1, 1)
		GameTooltip:AddDoubleLine("Honor", BGS.Num(s.honor), 1, 1, 1, 1, 1, 1)
		GameTooltip:AddDoubleLine("KB : deaths", BGS.Ratio(s.kb, s.deaths), 1, 1, 1, 1, 1, 1)
	else
		GameTooltip:AddLine("No battlegrounds this week yet.", 0.7, 0.7, 0.7)
	end
	local held, cap = BGS.Currency(BGS.HONOR_ID)
	if held and cap and cap > 0 then
		GameTooltip:AddDoubleLine("Honor held", BGS.Num(held) .. " / " .. BGS.Num(cap), 1, 1, 1,
			held >= cap and 1 or 1, held >= cap and 0.35 or 1, held >= cap and 0.3 or 1)
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine("|cffe8b04bClick|r to open  |cffe8b04bDrag|r to move", 1, 1, 1)
	GameTooltip:Show()
end

function BGS.BuildMinimap()
	button = CreateFrame("Button", "EverBGStatsMinimapButton", Minimap)
	button:SetSize(31, 31)
	button:SetFrameStrata("MEDIUM")
	button:SetFrameLevel(8)
	button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	button:RegisterForDrag("LeftButton")
	button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

	local icon = button:CreateTexture(nil, "BACKGROUND")
	icon:SetSize(20, 20)
	icon:SetPoint("TOPLEFT", 7, -5)
	local faction = UnitFactionGroup("player")
	icon:SetTexture(faction == "Horde" and "Interface\\Icons\\INV_BannerPVP_01" or "Interface\\Icons\\INV_BannerPVP_02")
	icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

	local border = button:CreateTexture(nil, "OVERLAY")
	border:SetSize(53, 53)
	border:SetPoint("TOPLEFT")
	border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

	button:SetScript("OnClick", function() BGS.Toggle() end)
	button:SetScript("OnDragStart", function(self) self:SetScript("OnUpdate", DragUpdate) end)
	button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
	button:SetScript("OnEnter", Tooltip)
	button:SetScript("OnLeave", function() GameTooltip:Hide() end)
	Place()
	BGS.UpdateMinimap()
end

function BGS.UpdateMinimap()
	if not button then return end
	button:SetShown(not BGS.db.minimap.hide)
end
