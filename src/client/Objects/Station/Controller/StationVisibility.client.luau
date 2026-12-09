--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const UserInputService = game:GetService("UserInputService") :: UserInputService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const LocalPlayer = Players.LocalPlayer :: Player

-- Libraries --
const Janitor = require(ReplicatedStorage.Packages.Janitor)
const StationVisibilityHelper = require(script.Parent.StationVisibilityHelper)
const StationDressingHelper = require(script.Parent.StationDressingHelper)

-- Configs --
const DETAIL_POLL_INTERVAL = 0.2

-- Variables --
local PollElapsed = 0 :: number

-- Tables --
const Cleanup = Janitor.new()
const Stations = {} :: { [Instance]: StationVisibilityHelper.StationRecord }
const Dressing = StationDressingHelper.CreateDressingController(LocalPlayer, Cleanup, Stations)

-- Local Functions --
const function RefreshAllPlates()
	for PlateInstance, Record in Stations do
		StationVisibilityHelper.RefreshPlate(LocalPlayer, PlateInstance, Record)
	end
end

const function BindPlate(CandidatePlate: Instance)
	if
		Stations[CandidatePlate]
		or not CandidatePlate:IsA("BasePart")
		or not string.match(CandidatePlate.Name, "^PlayerPlate[1-6]$")
	then
		return
	end

	const PlateScope = Janitor.new()
	const Record: StationVisibilityHelper.StationRecord = {
		Hidden = {},
		Details = false,
	}
	CandidatePlate:SetAttribute("StationDetailVisible", false)
	Stations[CandidatePlate] = Record
	Cleanup:Add(PlateScope, "Destroy", CandidatePlate)

	PlateScope:Add(function()
		Stations[CandidatePlate] = nil
		CandidatePlate:SetAttribute("StationDetailVisible", nil)
		for HiddenInstance, SavedState in Record.Hidden do
			StationVisibilityHelper.RestoreInstance(HiddenInstance, SavedState)
		end
		table.clear(Record.Hidden)
		Dressing.RefreshDressing()
	end, true)

	PlateScope:Add(CandidatePlate.DescendantAdded:Connect(function(Descendant: Instance)
		StationVisibilityHelper.UpdateDescendantVisibility(LocalPlayer, CandidatePlate, Record, Descendant)
	end))
	PlateScope:Add(CandidatePlate.DescendantRemoving:Connect(function(Descendant: Instance)
		const SavedState = Record.Hidden[Descendant]
		if SavedState then
			Record.Hidden[Descendant] = nil
			StationVisibilityHelper.RestoreInstance(Descendant, SavedState)
		end
	end))
	PlateScope:Add(CandidatePlate:GetAttributeChangedSignal("StationOwnerUserId"):Connect(function()
		StationVisibilityHelper.RefreshPlate(LocalPlayer, CandidatePlate, Record)
		Dressing.RefreshDressing()
	end))

	StationVisibilityHelper.RefreshPlate(LocalPlayer, CandidatePlate, Record)
	StationVisibilityHelper.RefreshDetails(LocalPlayer, CandidatePlate, Record)
	Dressing.RefreshDressing()
end

-- Functions --
-- ============================================================================
-- 1. STATION VISIBILITY & DRESSING LIFECYCLE
-- ============================================================================

script.Destroying:Connect(function()
	Cleanup:Destroy()
end)

Cleanup:Add(Workspace.ChildAdded:Connect(BindPlate))
Cleanup:Add(Workspace.ChildRemoved:Connect(function(RemovedPlate: Instance)
	if Stations[RemovedPlate] then
		Cleanup:Remove(RemovedPlate)
	end
end))
Cleanup:Add(LocalPlayer:GetPropertyChangedSignal("RespawnLocation"):Connect(function()
	RefreshAllPlates()
	Dressing.RefreshDressing()
end))
Cleanup:Add(UserInputService:GetPropertyChangedSignal("PreferredInput"):Connect(RefreshAllPlates))
Cleanup:Add(LocalPlayer:GetAttributeChangedSignal("OnboardingStage"):Connect(RefreshAllPlates))
Cleanup:Add(LocalPlayer:GetAttributeChangedSignal("FavoriteRewardClaimed"):Connect(RefreshAllPlates))

for _, ChildPlate: Instance in ipairs(Workspace:GetChildren()) do
	BindPlate(ChildPlate)
end

Cleanup:Add(RunService.Heartbeat:Connect(function(DeltaTime: number)
	PollElapsed += DeltaTime
	if PollElapsed < DETAIL_POLL_INTERVAL then
		return
	end
	PollElapsed = 0
	for PlateInstance, Record in Stations do
		if PlateInstance:IsA("BasePart") then
			StationVisibilityHelper.RefreshDetails(LocalPlayer, PlateInstance, Record)
		end
	end
end))

Cleanup:Add(ReplicatedStorage.ChildAdded:Connect(Dressing.BindDressing))
const InitialBank = ReplicatedStorage:FindFirstChild("StationDressing")
if InitialBank then
	Dressing.BindDressing(InitialBank)
end
