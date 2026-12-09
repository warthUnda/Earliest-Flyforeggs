--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const LocalPlayer = Players.LocalPlayer :: Player

-- Libraries --
const EggsPetsNetwork = require(ReplicatedStorage.Shared.Utilities.Network.Controller.EggsPetsNetwork)
const RunTrace = require(ReplicatedStorage.Shared.Utilities.Flight.Core.RunTrace)

-- Configs --
export type TransitionContext = {
	playerGui: PlayerGui,
	transitionCleanup: any,
	stopped: boolean,
	generation: number,
	currentId: number?,
	traceId: number?,
	traceRunId: number?,
	heldCamera: Camera?,
	cameraType: Enum.CameraType?,
	cameraOffset: CFrame?,
	focusOffset: Vector3?,
	streamRequestFinished: boolean,
	fade: (Transparency: number, Duration: number) -> Enum.PlaybackState?,
	releaseCamera: () -> (),
	cancel: () -> (),
}

-- Tables --
const NestReturnCoverHelper = {}

-- Functions --
-- ============================================================================
-- 1. COVER TRANSITION & DESTINATION STREAMING
-- ============================================================================

--[=[
	Executes the Cover transition phase: freezes camera offset, requests destination streaming, fades to black, and notifies server.
	@param Context TransitionContext -- Shared return transition controller state.
	@param TransitionId number -- Server transition sequence ID.
	@param Destination Vector3 -- Target station spawn world position.
]=]
function NestReturnCoverHelper.HandleCover(
	Context: TransitionContext,
	TransitionId: number,
	Destination: Vector3
)
	Context.playerGui:SetAttribute("RunReturnCoveredAt", nil)
	const RawTraceId = LocalPlayer:GetAttribute("RunTraceId")
	const RawRunId = LocalPlayer:GetAttribute("RunTraceRunId")
	Context.traceId = if type(RawTraceId) == "number" then RawTraceId else nil
	Context.traceRunId = if type(RawRunId) == "number" then RawRunId else nil
	const CoveringTraceId = Context.traceId
	const CoveringRunId = Context.traceRunId

	Context.generation += 1
	Context.transitionCleanup:Cleanup()
	Context.releaseCamera()

	const Token = Context.generation
	Context.currentId = TransitionId
	Context.cameraOffset = nil
	Context.focusOffset = nil
	Context.streamRequestFinished = not Workspace.StreamingEnabled

	const Character = LocalPlayer.Character
	const function IsActive(): boolean
		return not Context.stopped
			and Context.generation == Token
			and Context.currentId == TransitionId
			and LocalPlayer.Character == Character
	end

	const Root = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
	const CurrentCamera = Workspace.CurrentCamera
	if Root and Root:IsA("BasePart") and CurrentCamera then
		Context.cameraOffset = CFrame.new(Root.Position):ToObjectSpace(CurrentCamera.CFrame)
		Context.focusOffset = CurrentCamera.Focus.Position - Root.Position
		Context.heldCamera = CurrentCamera
		Context.cameraType = CurrentCamera.CameraType
		CurrentCamera.CameraType = Enum.CameraType.Scriptable
	end

	Context.transitionCleanup:Add(
		task.defer(function()
			if not Workspace.StreamingEnabled then
				return
			end
			const Ok: boolean, Failure: any = pcall(function()
				LocalPlayer:RequestStreamAroundAsync(Destination, 6)
			end)
			if not IsActive() then
				return
			end
			if not Ok then
				warn("Station return streaming failed: " .. tostring(Failure))
			end
			Context.streamRequestFinished = true
			if RunTrace.enabled() then
				RunTrace.write(LocalPlayer, "return.client.stream_complete", {
					traceId = CoveringTraceId,
					runId = CoveringRunId,
					id = TransitionId,
					ok = Ok,
					failure = Failure,
				})
			end
		end),
		true,
		"Streaming"
	)

	Context.transitionCleanup:Add(
		task.delay(25, function()
			Context.transitionCleanup:RemoveNoClean("Watchdog")
			if IsActive() then
				if RunTrace.enabled() then
					RunTrace.write(
						LocalPlayer,
						"return.client.watchdog",
						{ traceId = CoveringTraceId, runId = CoveringRunId, id = TransitionId }
					)
				end
				Context.cancel()
			end
		end),
		true,
		"Watchdog"
	)

	const CoverState = Context.fade(0, 0.22)
	if IsActive() and CoverState == Enum.PlaybackState.Completed then
		Context.playerGui:SetAttribute("RunReturnCoveredAt", os.clock())
		if RunTrace.enabled() then
			RunTrace.write(LocalPlayer, "return.client.covered", {
				traceId = CoveringTraceId,
				runId = CoveringRunId,
				id = TransitionId,
				streamFinished = Context.streamRequestFinished,
			})
		end
		EggsPetsNetwork.packets.NestReturnAck.send({
			id = TransitionId,
			phase = "Covered",
		})
	end
end

return NestReturnCoverHelper
