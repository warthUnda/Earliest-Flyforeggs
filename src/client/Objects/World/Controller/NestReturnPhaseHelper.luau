--!strict
--!native
--!optimize 2

-- Services --
const ContentProvider = game:GetService("ContentProvider") :: ContentProvider
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const LocalPlayer = Players.LocalPlayer :: Player

-- Libraries --
const EggsPetsNetwork = require(ReplicatedStorage.Shared.Utilities.Network.Controller.EggsPetsNetwork)
const RunTrace = require(ReplicatedStorage.Shared.Utilities.Flight.Core.RunTrace)
const NestReturnCoverHelper = require(script.Parent.NestReturnCoverHelper)
const NestReturnReadinessHelper = require(script.Parent.NestReturnReadinessHelper)

-- Configs --
export type TransitionContext = NestReturnCoverHelper.TransitionContext

-- Tables --
const NestReturnPhaseHelper = {
	HandleCover = NestReturnCoverHelper.HandleCover,
}

-- Functions --
-- ============================================================================
-- 1. REVEAL TRANSITION & DESTINATION PRELOAD SEQUENCING
-- ============================================================================

--[=[
	Executes the Reveal transition phase: awaits teleport arrival, station/carry readiness, asset preload, and fades out.
	@param Context TransitionContext -- Shared return transition controller state.
	@param TransitionId number -- Server transition sequence ID.
	@param Destination Vector3 -- Target station spawn world position.
	@param Berth number? -- Assigned 1..6 berth number.
	@param RequiresEgg boolean? -- Whether an overhead CarriedEgg pose is expected.
]=]
function NestReturnPhaseHelper.HandleReveal(
	Context: TransitionContext,
	TransitionId: number,
	Destination: Vector3,
	Berth: number?,
	RequiresEgg: boolean?
)
	const RevealingTraceId = Context.traceId
	const RevealingRunId = Context.traceRunId
	const Token = Context.generation
	const RevealDeadline = os.clock() + 9
	local Deadline = os.clock() + 6
	const Character = LocalPlayer.Character

	const function IsActive(): boolean
		return not Context.stopped
			and Context.generation == Token
			and Context.currentId == TransitionId
			and LocalPlayer.Character == Character
	end

	local Root = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
	local Ready = false
	while IsActive() and os.clock() < Deadline do
		Root = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
		if
			Root
			and Root:IsA("BasePart")
			and (Root.Position - Destination).Magnitude < 3
			and Context.streamRequestFinished
			and NestReturnReadinessHelper.IsStationReady(Berth)
			and Character
			and (not RequiresEgg or NestReturnReadinessHelper.IsCarryReady(Character))
		then
			Ready = true
			break
		end
		RunService.Heartbeat:Wait()
	end
	if not IsActive() or not Character then
		return
	end

	if RunTrace.enabled() then
		RunTrace.write(LocalPlayer, "return.client.destination_checked", {
			traceId = RevealingTraceId,
			runId = RevealingRunId,
			id = TransitionId,
			ready = Ready,
			streamFinished = Context.streamRequestFinished,
			stationReady = NestReturnReadinessHelper.IsStationReady(Berth),
			requiresEgg = RequiresEgg,
			state = RunTrace.snapshot(LocalPlayer),
		})
	end
	if not Ready then
		warn("Station return destination did not arrive before timeout")
		Context.cancel()
		return
	end

	const CurrentCamera = Workspace.CurrentCamera
	if CurrentCamera and Root and Root:IsA("BasePart") then
		if Context.cameraOffset and Context.focusOffset then
			CurrentCamera.CFrame = CFrame.new(Root.Position) * Context.cameraOffset
			CurrentCamera.Focus = CFrame.new(Root.Position + Context.focusOffset)
		end
		CurrentCamera.CameraSubject = Character:FindFirstChildOfClass("Humanoid")
	end

	local Loaded = false
	Context.transitionCleanup:Add(
		task.defer(function()
			local Failures = 0
			const Ok: boolean, Failure: any = pcall(function()
				ContentProvider:PreloadAsync(
					NestReturnReadinessHelper.CollectViewAssets(Destination, Berth, Character),
					function(_Asset: string, Status: Enum.AssetFetchStatus)
						if IsActive() and Status ~= Enum.AssetFetchStatus.Success then
							Failures += 1
						end
					end
				)
			end)
			if not IsActive() then
				return
			end
			if not Ok then
				warn("Station return preload failed: " .. tostring(Failure))
			elseif Failures > 0 then
				warn(`Station return revealed with {Failures} unavailable assets`)
			end
			Loaded = true
			if RunTrace.enabled() then
				RunTrace.write(LocalPlayer, "return.client.preload_complete", {
					traceId = RevealingTraceId,
					runId = RevealingRunId,
					id = TransitionId,
					ok = Ok,
					failure = Failure,
					failures = Failures,
				})
			end
		end),
		true,
		"Preload"
	)

	Deadline = math.min(os.clock() + 6, RevealDeadline - 0.5)
	while IsActive() and not Loaded and os.clock() < Deadline do
		RunService.RenderStepped:Wait()
	end
	if not IsActive() then
		return
	end
	if not Loaded then
		if RunTrace.enabled() then
			RunTrace.write(
				LocalPlayer,
				"return.client.preload_timeout",
				{ traceId = RevealingTraceId, runId = RevealingRunId, id = TransitionId }
			)
		end
		warn("Station return preload timed out")
	end

	Context.releaseCamera()
	local ReadyFrames = 0
	while IsActive() and ReadyFrames < 2 and os.clock() < RevealDeadline - 0.4 do
		RunService.RenderStepped:Wait()
		const Settled = NestReturnReadinessHelper.IsStationReady(Berth)
			and (not RequiresEgg or NestReturnReadinessHelper.IsCarryReady(Character))
		ReadyFrames = if Settled then ReadyFrames + 1 else 0
	end
	if not IsActive() then
		return
	end
	if ReadyFrames < 2 then
		warn("Station return carrying pose did not settle before timeout")
		Context.cancel()
		return
	end

	Context.fade(1, 0.35)
	if IsActive() then
		Context.currentId = nil
		Context.transitionCleanup:Cleanup()
		if RunTrace.enabled() then
			RunTrace.write(
				LocalPlayer,
				"return.client.revealed",
				{ traceId = RevealingTraceId, runId = RevealingRunId, id = TransitionId, loaded = Loaded }
			)
		end
		EggsPetsNetwork.packets.NestReturnAck.send({
			id = TransitionId,
			phase = "Revealed",
		})
	end
end

return NestReturnPhaseHelper
