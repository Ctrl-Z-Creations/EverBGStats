-- EverBGStats: minimap button through LibDBIcon-1.0 + LibDataBroker-1.1 (click = open, drag = move),
-- with a quick weekly summary in the tooltip. Using the shared library means minimap addons (SexyMap,
-- square minimaps, button bags, Titan/ChocolateBar-style broker bars) can find, skin and place the button.
local _, ns = ...
local BGS = ns.BGS

local NAME = "EverBGStats"
local button, ldbObj

local function FactionIcon()
	local faction = (BGS.PlayerFaction and BGS.PlayerFaction()) or UnitFactionGroup("player")
	return faction == "Horde" and "Interface\\Icons\\INV_BannerPVP_01" or "Interface\\Icons\\INV_BannerPVP_02"
end

local function FillTooltip(tt)
	tt:AddLine("EverBGStats", 0.91, 0.69, 0.29)
	local s = BGS.Stats.Summary(BGS.Stats.Filter(BGS.db.matches, { week = BGS.WeekStart() }))
	if s.n > 0 then
		tt:AddDoubleLine("This week", string.format("%d-%d  (%s)", s.wins, s.losses, BGS.Pct(s.winRate)), 1, 1, 1, 1, 1, 1)
		tt:AddDoubleLine("Honor", BGS.Num(s.honor), 1, 1, 1, 1, 1, 1)
		tt:AddDoubleLine("KB : deaths", BGS.Ratio(s.kb, s.deaths), 1, 1, 1, 1, 1, 1)
	else
		tt:AddLine("No battlegrounds this week yet.", 0.7, 0.7, 0.7)
	end
	local held, cap = BGS.Currency(BGS.HONOR_ID)
	if held and cap and cap > 0 then
		local full = held >= cap
		tt:AddDoubleLine("Honor held", BGS.Num(held) .. " / " .. BGS.Num(cap), 1, 1, 1,
			1, full and 0.35 or 1, full and 0.3 or 1)
	end
	tt:AddLine(" ")
	tt:AddLine("|cffe8b04bClick|r to open  |cffe8b04bDrag|r to move", 1, 1, 1)
end

function BGS.BuildMinimap()
	local LibStub = _G.LibStub
	local ldb = LibStub and LibStub("LibDataBroker-1.1", true)
	local icon = LibStub and LibStub("LibDBIcon-1.0", true)
	if not (ldb and icon) then BGS.Print("minimap button: LibDBIcon / LibDataBroker didn't load.") return end
	local db = BGS.db.minimap
	-- LibDBIcon keeps its position in db.minimapPos (degrees, same direction as our old db.minimap.angle)
	if db.minimapPos == nil then db.minimapPos = db.angle or 215 end
	ldbObj = ldb:GetDataObjectByName(NAME) or ldb:NewDataObject(NAME, {
		type = "launcher",
		label = "EverBGStats",
		icon = FactionIcon(),
		OnClick = function() BGS.Toggle() end,
		OnTooltipShow = FillTooltip,
	})
	ldbObj.icon = FactionIcon()
	if not icon:IsRegistered(NAME) then icon:Register(NAME, ldbObj, db) end
	button = icon:GetMinimapButton(NAME)
	BGS.UpdateMinimap()
end

-- /bgs minimap flips db.minimap.hide, then calls this
function BGS.UpdateMinimap()
	local icon = _G.LibStub and LibStub("LibDBIcon-1.0", true)
	if not (icon and icon:IsRegistered(NAME)) then return end
	if BGS.db.minimap.hide then icon:Hide(NAME) else icon:Show(NAME) end
end
