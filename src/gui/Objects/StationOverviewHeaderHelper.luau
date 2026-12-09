--!strict
--!native
--!optimize 2

-- Services --
const MarketplaceService = game:GetService("MarketplaceService") :: MarketplaceService
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const Packages = ReplicatedStorage:WaitForChild("Packages") :: Folder
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const EggsPetsCore = Shared:WaitForChild("Utilities"):WaitForChild("EggsPets") :: Folder

-- Libraries --
const Janitor = require(Packages:WaitForChild("Janitor"))
const EggPetPools = require(EggsPetsCore.info.EggPetPools)
const StationOverviewWidgetsHelper = require(script.Parent:WaitForChild("StationOverviewWidgetsHelper"))

-- Configs --
type OverviewUi = StationOverviewWidgetsHelper.OverviewUi

export type OverviewCounts = {
	eggs: number,
	pets: number,
	capacity: number?,
	ready: boolean,
}

export type PriceTracker = {
	GetLivePrice: () -> number?,
	RequestPrice: () -> (),
	UpdateHeader: () -> (),
}

const WOOD_COLOR = StationOverviewWidgetsHelper.WOOD_COLOR
const TEAL_COLOR = StationOverviewWidgetsHelper.TEAL_COLOR
const GOLD_COLOR = StationOverviewWidgetsHelper.GOLD_COLOR

-- Tables --
const StationOverviewHeaderHelper = {}

-- Functions --
-- ============================================================================
-- 1. HEADER & GROW-ALL PRODUCT PRICE CONTROLLER
-- ============================================================================

--[=[
	Creates the header state updater and GrowAll Robux product price fetcher.
]=]
function StationOverviewHeaderHelper.createHeaderController(
	player: Player,
	ui: OverviewUi,
	cleanup: any,
	getCounts: () -> OverviewCounts,
	getActiveTab: () -> string?,
	isPurchasePending: () -> boolean
): PriceTracker
	local LiveGrowPrice: number? = nil
	local IsPriceLoading = false

	const function ReadGrowAllCredits(): number
		const RawCredits = player:GetAttribute("GrowAllCredits")
		return if type(RawCredits) == "number" then RawCredits else 0
	end

	const function UpdateHeader()
		const Counts = getCounts()
		const CurrentTab = getActiveTab()
		ui.Gui:SetAttribute("ActiveTab", CurrentTab or "")

		for TabName: string, Button: TextButton in pairs(ui.TabButtons) do
			const IsSelected = TabName == CurrentTab
			Button:SetAttribute("Selected", IsSelected)
			const Stroke = Button:FindFirstChildWhichIsA("UIStroke")
			if Stroke then
				Stroke.Color = if IsSelected then (if TabName == "Pets" then TEAL_COLOR else GOLD_COLOR) else WOOD_COLOR
				Stroke.Thickness = if IsSelected then 5 else 4
			end
		end

		ui.Heading.Text = if CurrentTab == "Eggs" then "Growing Eggs" else "Active Pets"
		const Capacity = Counts.capacity
		ui.CountLabel.Text = if CurrentTab == "Eggs"
			then `{Counts.eggs} growing`
			else `{Counts.pets} / {if type(Capacity) == "number" then Capacity else "..."} active`

		const ItemCount = if CurrentTab == "Eggs" then Counts.eggs else Counts.pets
		ui.Empty.Visible = ItemCount == 0
		ui.Empty.Text = if not Counts.ready
			then "Loading your station..."
			elseif CurrentTab == "Eggs" then "Plant an egg on your grow patch to see it here."
			else "Place a pet from your inventory to earn cash."

		ui.Grow.Visible, ui.EquipBest.Visible = CurrentTab == "Eggs", CurrentTab == "Pets"
		const CanEquipBest = Counts.ready and Counts.capacity ~= nil
		ui.EquipBest.Active, ui.EquipBest.Selectable = CanEquipBest, CanEquipBest

		const Credits = ReadGrowAllCredits()
		const IsPending = isPurchasePending()
		const CanGrow = (Credits > 0 or (EggPetPools.growAllProductId > 0 and not IsPriceLoading)) and Counts.eggs > 0 and not IsPending
		ui.Grow.Active, ui.Grow.Selectable = CanGrow, CanGrow
		ui.Grow:SetAttribute("BaseImageColor", if ui.Grow.Active then Color3.new(1, 1, 1) else Color3.fromRGB(165, 151, 132))
		ui.Grow.Label.Text = if IsPending
			then "Purchasing..."
			elseif Credits > 0 then `Redeem Grow All ({Credits})`
			elseif IsPriceLoading then "Loading price..."
			elseif LiveGrowPrice == nil then "Retry price"
			else "Grow All"
		ui.GrowPrice.Text = if LiveGrowPrice ~= nil then tostring(LiveGrowPrice) else ""
		const ShowPrice = LiveGrowPrice ~= nil and Credits <= 0 and not IsPending
		ui.GrowPrice.Visible, ui.GrowRobux.Visible = ShowPrice, ShowPrice
		ui.Grow.Label.Size = UDim2.fromScale(0.84, if ShowPrice then 0.42 else 0.78)
	end

	const function RequestPrice()
		if IsPriceLoading or EggPetPools.growAllProductId <= 0 or not ui.Gui.Parent then
			return
		end
		IsPriceLoading, LiveGrowPrice = true, nil
		UpdateHeader()

		const PriceScope = Janitor.new()
		cleanup:Add(PriceScope, "Destroy", "GrowAllPrice")
		local IsFinished = false

		const function FinishPrice(ResolvedPrice: number?)
			if IsFinished or not ui.Gui.Parent then
				return
			end
			IsFinished, IsPriceLoading, LiveGrowPrice = true, false, ResolvedPrice
			cleanup:Remove("GrowAllPrice")
			UpdateHeader()
		end

		const function OwnThread(Worker: thread)
			PriceScope:Add(function()
				if coroutine.status(Worker) == "suspended" then
					task.cancel(Worker)
				end
			end, true)
		end

		OwnThread(task.delay(10, function()
			FinishPrice(nil)
		end))
		OwnThread(task.defer(function()
			const Ok, Info = pcall(MarketplaceService.GetProductInfoAsync, MarketplaceService, EggPetPools.growAllProductId, Enum.InfoType.Product)
			const RawPrice = if Ok and type(Info) == "table" then Info.PriceInRobux else nil
			const ValidPrice = if type(RawPrice) == "number" and RawPrice >= 0 and RawPrice < math.huge and RawPrice % 1 == 0 then RawPrice else nil
			FinishPrice(ValidPrice)
		end))
	end

	return {
		GetLivePrice = function(): number?
			return LiveGrowPrice
		end,
		RequestPrice = RequestPrice,
		UpdateHeader = UpdateHeader,
	}
end

return StationOverviewHeaderHelper
