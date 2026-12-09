--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService

-- Static References --
const LocalPlayer = Players.LocalPlayer :: Player
const Character = (script.Parent and script.Parent.Parent) :: Model?
if not Character or not Character:IsA("Model") then
	return
end

const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder

-- Libraries --
const RunTrace = require(Shared:WaitForChild("Utilities"):WaitForChild("Flight"):WaitForChild("Core"):WaitForChild("RunTrace"))

-- Configs --
export type RidingState = {
	root: BasePart,
	sled: BasePart,
	offset: CFrame,
}

-- Variables --
local Riding: RidingState? = nil
local MarkerWait = false

-- Functions --
-- ============================================================================
-- 1. SLED DETACHMENT DEBRIS SEEDING
-- ============================================================================
const SimulationConnection = RunService.PreSimulation:Connect(function()
	if LocalPlayer.Character ~= Character then
		Riding = nil
		return
	end
	const Root = Character:FindFirstChild("HumanoidRootPart")
	if not Root or not Root:IsA("BasePart") then
		Riding = nil
		return
	end
	const RiderWeld = Root:FindFirstChild("SledRiderWeld")
	if RiderWeld and RiderWeld:IsA("WeldConstraint") and RiderWeld.Part0 then
		const SledPart = RiderWeld.Part0
		if not Riding or Riding.sled ~= SledPart then
			Riding = {
				root = Root,
				sled = SledPart,
				offset = Root.CFrame:ToObjectSpace(SledPart.CFrame),
			}
			MarkerWait = false
			if RunTrace.enabled() then
				RunTrace.write(LocalPlayer, "debris.rider_observed", {
					sled = SledPart,
					traceId = SledPart:GetAttribute("RunTraceId") or false,
					state = RunTrace.snapshot(LocalPlayer, Root),
				})
			end
		end
		return
	end

	const DropState = Riding
	if not DropState then
		return
	end
	if DropState.root ~= Root or not DropState.sled.Parent then
		Riding = nil
		return
	end
	if DropState.sled:GetAttribute("DropOwner") ~= LocalPlayer.UserId then
		if not MarkerWait then
			MarkerWait = true
			if RunTrace.enabled() then
				RunTrace.write(LocalPlayer, "debris.marker_wait", {
					sled = DropState.sled,
					traceId = DropState.sled:GetAttribute("RunTraceId") or false,
					runId = DropState.sled:GetAttribute("RunTraceRunId"),
				})
			end
		end
		return
	end

	Riding = nil
	if RunTrace.enabled() then
		RunTrace.write(LocalPlayer, "debris.seeded", {
			sled = DropState.sled,
			traceId = DropState.sled:GetAttribute("RunTraceId") or false,
			runId = DropState.sled:GetAttribute("RunTraceRunId"),
			offset = DropState.offset,
			oldFrame = DropState.sled.CFrame,
			targetFrame = Root.CFrame * DropState.offset,
		})
	end
	DropState.sled.CFrame = Root.CFrame * DropState.offset
	DropState.sled.AssemblyLinearVelocity = Vector3.zero
	DropState.sled.AssemblyAngularVelocity = Vector3.zero
end)

script.Destroying:Connect(function()
	SimulationConnection:Disconnect()
	Riding = nil
	MarkerWait = false
end)
