--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService

-- Libraries --
const Janitor = require(ReplicatedStorage.Packages.Janitor)
const FlightAssetsEquipmentHelper = require(script.Parent.FlightAssetsEquipmentHelper)
const FlightAssetsStationHelper = require(script.Parent.FlightAssetsStationHelper)

-- Configs --
const WARMUP_TIMEOUT_SECONDS = 20

export type WarmupState = {
	scope: FlightAssetsStationHelper.JanitorLike,
	finished: boolean,
	releasing: boolean,
	status: string?,
}

-- Tables --
const FlightAssetsGenerationHelper = {}

-- Functions --
-- ============================================================================
-- 1. WARMUP GENERATION LIFECYCLE & VIEW RELEASE
-- ============================================================================

--[=[
	Releases off-screen warmup ViewportFrames after two rendered frames.
	@param TargetState WarmupState -- Warmup generation state to release.
]=]
function FlightAssetsGenerationHelper.ReleaseViews(TargetState: WarmupState)
	if TargetState.releasing then
		return
	end
	TargetState.releasing = true
	FlightAssetsStationHelper.OwnThread(
		TargetState.scope,
		task.defer(function()
			RunService.RenderStepped:Wait()
			RunService.RenderStepped:Wait()
			TargetState.scope:Remove("Views")
		end),
		nil
	)
end

--[=[
	Starts a new equipment warmup generation, preloading all selected gear and scheduling one automatic retry on failure.
	@param Lifetime FlightAssetsStationHelper.JanitorLike -- Root FlightAssets Janitor.
	@param TargetPlayer Player -- LocalPlayer reference.
	@param TargetPlayerGui PlayerGui -- PlayerGui attribute target.
	@param Retry boolean -- Whether this run is already a recovery retry.
	@param IsGlided () -> boolean -- Predicate returning whether the player has already glided.
	@param IsStopped () -> boolean -- Lifecycle stop predicate.
	@param GetCurrent () -> WarmupState? -- Getter for the latest warmup generation state.
	@param SetCurrent (NextState: WarmupState) -> () -- Setter updating the latest warmup generation state.
	@param RequestInitialLaunch () -> () -- Callback triggering non-retrying launch area streaming.
]=]
function FlightAssetsGenerationHelper.StartGeneration(
	Lifetime: FlightAssetsStationHelper.JanitorLike,
	TargetPlayer: Player,
	TargetPlayerGui: PlayerGui,
	Retry: boolean,
	IsGlided: () -> boolean,
	IsStopped: () -> boolean,
	GetCurrent: () -> WarmupState?,
	SetCurrent: (NextState: WarmupState) -> (),
	RequestInitialLaunch: () -> ()
)
	Lifetime:Remove("Recovery")
	Lifetime:Remove("Generation")
	const Scope = Janitor.new()
	Lifetime:Add(Scope, "Destroy", "Generation")

	const GenerationState: WarmupState = {
		scope = Scope,
		finished = false,
		releasing = false,
		status = nil,
	}
	SetCurrent(GenerationState)

	TargetPlayerGui:SetAttribute("FlightWarmupPending", true)
	TargetPlayerGui:SetAttribute("FlightWarmupStatus", "Loading")
	TargetPlayerGui:SetAttribute("FlightWarmupCompleted", 0)
	TargetPlayerGui:SetAttribute("FlightWarmupAssets", 0)
	TargetPlayerGui:SetAttribute("FlightWarmupFailures", 0)

	const Selected = {} :: { FlightAssetsEquipmentHelper.SelectedItem }
	for _, Slot: FlightAssetsEquipmentHelper.EquipmentSlot in FlightAssetsEquipmentHelper.EQUIPMENT_SLOTS do
		const ItemId = TargetPlayer:GetAttribute(Slot.attribute)
		if type(ItemId) == "string" and ItemId ~= "" then
			table.insert(Selected, { id = ItemId, folder = Slot.folder })
		end
	end
	TargetPlayerGui:SetAttribute("FlightWarmupTotal", #Selected)

	const ViewsGui = Instance.new("ScreenGui")
	ViewsGui.Name, ViewsGui.ResetOnSpawn, ViewsGui.IgnoreGuiInset = "FlightAssetWarmup", false, true
	ViewsGui.DisplayOrder = 1001
	ViewsGui.Parent = TargetPlayerGui
	Scope:Add(ViewsGui, "Destroy", "Views")

	const function Finish(Status: string)
		if GetCurrent() ~= GenerationState or GenerationState.finished then
			return
		end
		GenerationState.finished, GenerationState.status = true, Status
		TargetPlayerGui:SetAttribute("FlightWarmupStatus", Status)
		TargetPlayerGui:SetAttribute("FlightWarmupPending", false)
		if Status ~= "Ready" or IsGlided() then
			FlightAssetsGenerationHelper.ReleaseViews(GenerationState)
		end
		if Status ~= "Ready" and not Retry then
			FlightAssetsStationHelper.OwnThread(
				Lifetime,
				task.delay(2, function()
					if not IsStopped() and GetCurrent() == GenerationState then
						FlightAssetsGenerationHelper.StartGeneration(
							Lifetime,
							TargetPlayer,
							TargetPlayerGui,
							true,
							IsGlided,
							IsStopped,
							GetCurrent,
							SetCurrent,
							RequestInitialLaunch
						)
					end
				end),
				"Recovery"
			)
		end
	end

	FlightAssetsStationHelper.OwnThread(
		Scope,
		task.delay(WARMUP_TIMEOUT_SECONDS, function()
			if not GenerationState.finished then
				Scope:Remove("Worker")
				Finish("TimedOut")
			end
		end),
		nil
	)

	FlightAssetsStationHelper.OwnThread(Lifetime, task.defer(RequestInitialLaunch), "InitialLaunchRequest")

	const WorkerThread = task.defer(function()
		const Fetched = {} :: { [string]: boolean }
		const Counters = { loaded = 0, failures = 0 }
		const function IsGenerationActive(): boolean
			return GetCurrent() == GenerationState and not GenerationState.finished
		end
		for Index, Item: FlightAssetsEquipmentHelper.SelectedItem in Selected do
			FlightAssetsEquipmentHelper.WarmEquipmentItem(
				Item,
				Index,
				ViewsGui,
				TargetPlayerGui,
				Fetched,
				Counters,
				IsGenerationActive
			)
		end
		RunService.RenderStepped:Wait()
		RunService.RenderStepped:Wait()
		RunService.RenderStepped:Wait()
		Finish(if Counters.failures == 0 and #Selected > 0 then "Ready" else "Failed")
	end)
	FlightAssetsStationHelper.OwnThread(Scope, WorkerThread, "Worker")
end

return FlightAssetsGenerationHelper
