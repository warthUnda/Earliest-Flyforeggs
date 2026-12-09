--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Libraries --
const Janitor = require(ReplicatedStorage.Packages.Janitor)
const FlightAssetsEquipmentHelper = require(script.Parent.FlightAssetsEquipmentHelper)
const FlightAssetsGenerationHelper = require(script.Parent.FlightAssetsGenerationHelper)
const FlightAssetsStationHelper = require(script.Parent.FlightAssetsStationHelper)

-- Configs --
const WARMUP_TIMEOUT_SECONDS = 20

-- Variables --
local Started = false

-- Tables --
const FlightAssets = {}

-- Functions --
-- ============================================================================
-- 1. FLIGHT & STATION ASSET WARMUP ORCHESTRATION
-- ============================================================================

--[=[
	Starts idempotent background preloading for equipped flight gear and station ramp surfaces.
]=]
function FlightAssets.start()
	if Started then
		return
	end
	Started = true

	const LocalPlayer = Players.LocalPlayer :: Player
	const PlayerGui = LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui
	const Lifetime = Janitor.new()

	local CurrentState: FlightAssetsGenerationHelper.WarmupState? = nil
	local Queued = false
	local Glided = false
	local Stopped = false
	const RequestedRamps = setmetatable(
		{} :: { [Instance]: FlightAssetsStationHelper.RampRequestRecord },
		{ __mode = "k" }
	) :: any

	const function IsStopped(): boolean
		return Stopped
	end
	const function IsGlided(): boolean
		return Glided
	end
	const function GetCurrent(): FlightAssetsGenerationHelper.WarmupState?
		return CurrentState
	end
	const function SetCurrent(NextState: FlightAssetsGenerationHelper.WarmupState)
		CurrentState = NextState
	end
	const function RequestInitialLaunch()
		FlightAssetsStationHelper.RequestLaunchArea(
			Lifetime,
			LocalPlayer,
			PlayerGui,
			RequestedRamps,
			false,
			IsStopped
		)
	end

	Lifetime:Add(function()
		Stopped = true
		PlayerGui:SetAttribute("FlightWarmupPending", false)
	end, true)

	script.Destroying:Connect(function()
		Lifetime:Destroy()
	end)

	if Stopped then
		return
	end

	PlayerGui:SetAttribute("FlightWarmupPending", true)
	PlayerGui:SetAttribute("FlightWarmupStatus", "WaitingForData")
	PlayerGui:SetAttribute("FlightLaunchRequestStatus", "NotRequested")
	PlayerGui:SetAttribute("FlightLaunchRequestCount", 0)
	PlayerGui:SetAttribute("StationWarmupStatus", "WaitingForGeometry")

	FlightAssetsStationHelper.StartStationWarmup(Lifetime, LocalPlayer, PlayerGui, IsStopped)

	const function ObserveGlide()
		const Character = LocalPlayer.Character
		if
			LocalPlayer:GetAttribute("UiRunPhase") == "gliding"
			and Character
			and Character:FindFirstChild("EquippedGlider")
		then
			Glided = true
			if CurrentState and CurrentState.finished then
				FlightAssetsGenerationHelper.ReleaseViews(CurrentState)
			end
		end
	end

	const function WatchCharacter(Character: Model)
		Lifetime:Remove("Character")
		Lifetime:Add(
			Character.ChildAdded:Connect(function(Child: Instance)
				if Child.Name == "EquippedGlider" then
					ObserveGlide()
				end
			end),
			"Disconnect",
			"Character"
		)
		ObserveGlide()
	end

	Lifetime:Add(LocalPlayer.CharacterAdded:Connect(WatchCharacter))
	if LocalPlayer.Character then
		WatchCharacter(LocalPlayer.Character)
	end

	const function Schedule()
		if Queued or Stopped or LocalPlayer:GetAttribute("PlayerDataReady") ~= true then
			return
		end
		Queued = true
		FlightAssetsStationHelper.OwnThread(
			Lifetime,
			task.defer(function()
				Queued = false
				if not Stopped then
					FlightAssetsGenerationHelper.StartGeneration(
						Lifetime,
						LocalPlayer,
						PlayerGui,
						false,
						IsGlided,
						IsStopped,
						GetCurrent,
						SetCurrent,
						RequestInitialLaunch
					)
				end
			end),
			"Schedule"
		)
	end

	for _, Slot: FlightAssetsEquipmentHelper.EquipmentSlot in FlightAssetsEquipmentHelper.EQUIPMENT_SLOTS do
		Lifetime:Add(LocalPlayer:GetAttributeChangedSignal(Slot.attribute):Connect(Schedule))
	end
	Lifetime:Add(LocalPlayer:GetAttributeChangedSignal("PlayerDataReady"):Connect(Schedule))
	Lifetime:Add(LocalPlayer:GetAttributeChangedSignal("UiRunPhase"):Connect(function()
		const Phase = LocalPlayer:GetAttribute("UiRunPhase")
		if Phase == "readied" then
			if CurrentState and CurrentState.finished and CurrentState.status ~= "Ready" then
				Schedule()
			end
			FlightAssetsStationHelper.OwnThread(
				Lifetime,
				task.defer(function()
					FlightAssetsStationHelper.RequestLaunchArea(
						Lifetime,
						LocalPlayer,
						PlayerGui,
						RequestedRamps,
						true,
						IsStopped
					)
				end),
				"LaunchRetry"
			)
		elseif Phase == "gliding" then
			ObserveGlide()
		end
	end))

	Lifetime:Add(ReplicatedStorage.DescendantAdded:Connect(function(Descendant: Instance)
		if not CurrentState or not CurrentState.finished or CurrentState.status == "Ready" or Queued or Stopped then
			return
		end
		for _, Slot: FlightAssetsEquipmentHelper.EquipmentSlot in FlightAssetsEquipmentHelper.EQUIPMENT_SLOTS do
			const ItemId = LocalPlayer:GetAttribute(Slot.attribute)
			const FolderInst = FlightAssetsEquipmentHelper.ResolveTemplateFolder(Slot.folder)
			const Source = if type(ItemId) == "string" and FolderInst then FolderInst:FindFirstChild(ItemId) else nil
			if
				Source
				and (Descendant == Source or Descendant:IsDescendantOf(Source))
				and #Source:GetDescendants() == Source:GetAttribute("FlightWarmupDescendantCount")
			then
				Schedule()
				return
			end
		end
	end))

	FlightAssetsStationHelper.OwnThread(
		Lifetime,
		task.delay(WARMUP_TIMEOUT_SECONDS, function()
			if not CurrentState then
				PlayerGui:SetAttribute("FlightWarmupStatus", "TimedOut")
				PlayerGui:SetAttribute("FlightWarmupPending", false)
			end
		end),
		nil
	)
	Schedule()
end

return FlightAssets
