--!strict
--!native
--!optimize 2

-- Libraries --
const StationOverviewWidgetsHelper = require(script.Parent:WaitForChild("StationOverviewWidgetsHelper"))
const StationOverviewRowsHelper = require(script.Parent:WaitForChild("StationOverviewRowsHelper"))

-- Configs --
type OverviewUi = StationOverviewWidgetsHelper.OverviewUi
type OverviewRow = StationOverviewWidgetsHelper.OverviewRow

const FADE_EDGES = table.freeze({ "Top", "Bottom" })

-- Tables --
const StationOverviewLayoutHelper = {}

-- Functions --

-- ============================================================================
-- 1. RESPONSIVE DRAWER, TAB RAIL & CURRENCY REFLOW
-- ============================================================================

--[=[
	Resizes the StationOverviewGui drawer, scroll fade strips, right tab rail, active rows, and currency trackers.
	@param ui OverviewUi references.
	@param cleanup Root Janitor.
	@param rows Active record-to-OverviewRow dictionary.
	@param currentInset Previous drawerRightInset fallback.
	@param isAtStation True when LocalPlayer is at their station.
	@param activeTab Current open tab ("Pets" | "Eggs" | nil).
	@param resizeCurrency Callback resizing CashTracker and LuckTracker.
	@return Updated drawerRightInset in pixels.
]=]
function StationOverviewLayoutHelper.resizeOverview(
	ui: OverviewUi,
	cleanup: any,
	rows: { [Instance]: OverviewRow },
	currentInset: number,
	isAtStation: boolean,
	activeTab: string?,
	resizeCurrency: (guiSize: Vector2, isCompact: boolean, hasActiveTab: boolean) -> ()
): number
	const GuiSize = ui.Gui.AbsoluteSize
	if GuiSize.X <= 68 or GuiSize.Y <= 40 then
		return currentInset
	end

	const IsCompact = math.min(GuiSize.X, GuiSize.Y) < 650
	ui.Scale.Scale = if IsCompact then 0.7 else math.min(1, (GuiSize.X - 150) / 372)
	const DrawerWidth = if IsCompact
		then math.floor(math.min(408, GuiSize.X - 68) / ui.Scale.Scale)
		else 372
	const DrawerHeight = if IsCompact
		then math.floor(math.min(586, GuiSize.Y - 8) / ui.Scale.Scale)
		else math.min(586, (GuiSize.Y - 40) / ui.Scale.Scale)

	ui.Drawer.Size = UDim2.fromOffset(DrawerWidth, DrawerHeight)
	ui.Header.Size = UDim2.fromOffset(DrawerWidth + 44, 70)
	const DrawerRightInset = if IsCompact then 12 + 22 * ui.Scale.Scale else 126

	const ActionHeight = if IsCompact then math.max(52, math.ceil(44 / ui.Scale.Scale)) else 52
	ui.Grow.Size = UDim2.fromOffset(216, ActionHeight)
	ui.EquipBest.Size = UDim2.fromOffset(216, ActionHeight)
	const ActionY = if IsCompact then -70 else -82
	ui.Grow.Position = UDim2.new(0.5, -108, 1, ActionY)
	ui.EquipBest.Position = UDim2.new(0.5, -108, 1, ActionY)

	for ListName: string, List: ScrollingFrame in pairs(ui.Lists) do
		const BottomOffset = if IsCompact then 80 else 94
		List.Size = UDim2.new(1, -50, 1, -70 - BottomOffset)
		for _, Edge: string in ipairs(FADE_EDGES) do
			const Fade = ui.Drawer:FindFirstChild(ListName .. Edge .. "Fade")
			if Fade and Fade:IsA("Frame") then
				const FadeHeight = if IsCompact
					then 14
					elseif ListName == "Pets" and Edge == "Bottom" then 40
					else 22
				Fade.Position = if Edge == "Top"
					then UDim2.fromOffset(33, 70)
					else UDim2.new(0, 33, 1, -BottomOffset - FadeHeight)
				Fade.Size = UDim2.new(1, -65, 0, FadeHeight)
			end
		end
	end

	ui.Close.AnchorPoint = Vector2.new(1, 0)
	ui.Close.Position = UDim2.new(1, -10, 0, 8)
	ui.Close.Size = UDim2.fromOffset(ActionHeight, ActionHeight)

	const TitleInset = 72 + ActionHeight - 52
	const TitleWidthCut = -144 - 2 * (ActionHeight - 52)
	ui.Heading.Position = UDim2.fromOffset(TitleInset, 12)
	ui.CountLabel.Position = UDim2.fromOffset(TitleInset, 38)
	ui.Heading.Size = UDim2.new(1, TitleWidthCut, 0, 25)
	ui.CountLabel.Size = UDim2.new(1, TitleWidthCut, 0, 17)

	for _, Row: OverviewRow in pairs(rows) do
		StationOverviewRowsHelper.resizeRow(ui, Row)
	end

	const IsLandscape = IsCompact and GuiSize.X > GuiSize.Y
	ui.TabsScale.Scale = if IsLandscape
		then math.clamp((GuiSize.Y - 154) / 164, 44 / 76, 0.75)
		elseif IsCompact then 0.75
		else 1
	ui.Tabs.AnchorPoint = if IsCompact then Vector2.new(1, 0) else Vector2.new(1, 0.5)
	ui.Tabs.Position = if IsCompact
		then UDim2.new(1, -14, 0, if IsLandscape then 56 else 136)
		else UDim2.new(1, -14, 0.5, 0)
	ui.Tabs.Size = UDim2.fromOffset(76, 164)
	ui.EggTab.Position = UDim2.fromOffset(0, 88)
	ui.Tabs.Visible = isAtStation and (not IsCompact or activeTab == nil)

	if activeTab then
		cleanup:Remove("DrawerTween")
		ui.Drawer.Position = UDim2.new(1, -DrawerRightInset, 0.5, 0)
	end

	resizeCurrency(GuiSize, IsCompact, activeTab ~= nil)
	return DrawerRightInset
end

return StationOverviewLayoutHelper
