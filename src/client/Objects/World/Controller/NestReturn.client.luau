--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const TweenService = game:GetService("TweenService") :: TweenService

-- Static References --
const LocalPlayer = Players.LocalPlayer :: Player
const PlayerGui = LocalPlayer:WaitForChild("PlayerGui") :: PlayerGui

-- Libraries --
const Janitor = require(ReplicatedStorage.Packages.Janitor)
const EggsPetsNetwork = require(ReplicatedStorage.Shared.Utilities.Network.Controller.EggsPetsNetwork)
const RunTrace = require(ReplicatedStorage.Shared.Utilities.Flight.Core.RunTrace)
const NestReturnPhaseHelper = require(script.Parent.NestReturnPhaseHelper)

-- Variables --
local ActiveTween: Tween? = nil

-- Tables --
const Cleanup = Janitor.new()
const TransitionCleanup = Janitor.new()
Cleanup:Add(TransitionCleanup, "Destroy")

const Gui = Instance.new("ScreenGui")
Gui.Name = "NestReturnTransition"
Gui.ResetOnSpawn = false
Gui.ScreenInsets = Enum.ScreenInsets.None
Gui.DisplayOrder = 1000

const Shade = Instance.new("Frame")
Shade.Name = "Shade"
Shade.Size = UDim2.fromScale(1, 1)
Shade.BackgroundColor3 = Color3.fromRGB(12, 17, 24)
Shade.BackgroundTransparency = 1
Shade.BorderSizePixel = 0
Shade.Parent = Gui
Gui.Parent = PlayerGui

local Context: NestReturnPhaseHelper.TransitionContext

-- Local Functions --
const function FadeShade(Transparency: number, Duration: number): Enum.PlaybackState?
	if Context.stopped then
		return nil
	end
	if ActiveTween then
		ActiveTween:Cancel()
	end
	const NextTween = TweenService:Create(
		Shade,
		TweenInfo.new(Duration, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut),
		{ BackgroundTransparency = Transparency }
	)
	ActiveTween = NextTween
	NextTween:Play()
	return NextTween.Completed:Wait()
end

const function ReleaseCamera()
	if Context.heldCamera and Context.cameraType then
		Context.heldCamera.CameraType = Context.cameraType
	end
	Context.heldCamera = nil
	Context.cameraType = nil
end

const function CancelTransition()
	if Context.stopped then
		return
	end
	PlayerGui:SetAttribute("RunReturnCoveredAt", nil)
	if RunTrace.enabled() then
		RunTrace.write(
			LocalPlayer,
			"return.client.cancel",
			{ traceId = Context.traceId, runId = Context.traceRunId, id = Context.currentId }
		)
	end
	Context.generation += 1
	Context.currentId = nil
	TransitionCleanup:Cleanup()
	ReleaseCamera()
	FadeShade(1, 0.2)
end

Context = {
	playerGui = PlayerGui,
	transitionCleanup = TransitionCleanup,
	stopped = false,
	generation = 0,
	currentId = nil,
	traceId = nil,
	traceRunId = nil,
	heldCamera = nil,
	cameraType = nil,
	cameraOffset = nil,
	focusOffset = nil,
	streamRequestFinished = true,
	fade = FadeShade,
	releaseCamera = ReleaseCamera,
	cancel = CancelTransition,
}

-- ============================================================================
-- 1. TRANSITION REMOTE & LIFECYCLE BINDINGS
-- ============================================================================

Cleanup:Add(function()
	Context.stopped = true
	Context.generation += 1
	Context.currentId = nil
	if ActiveTween then
		ActiveTween:Cancel()
		ActiveTween = nil
	end
	ReleaseCamera()
	PlayerGui:SetAttribute("RunReturnCoveredAt", nil)
	Gui:Destroy()
end, true)

Cleanup:Add(
	EggsPetsNetwork.packets.NestReturnCommand.listen(function(Payload: EggsPetsNetwork.NestReturnCommandPayload)
		const TransitionId = Payload.id
		const Phase = Payload.phase
		const Destination = Payload.destination
		const Berth = Payload.berth
		const RequiresEgg = Payload.requiresEgg
		if Context.stopped then
			return
		end
		if RunTrace.enabled() then
			RunTrace.write(
				LocalPlayer,
				"return.client.message",
				{
					id = TransitionId,
					phase = Phase,
					destination = Destination,
					berth = Berth,
					requiresEgg = RequiresEgg,
				}
			)
		end
		if Phase == "Cover" and Destination then
			NestReturnPhaseHelper.HandleCover(Context, TransitionId, Destination)
		elseif Phase == "Reveal" and Context.currentId == TransitionId and Destination then
			NestReturnPhaseHelper.HandleReveal(Context, TransitionId, Destination, Berth, RequiresEgg)
		elseif Phase == "Cancel" and Context.currentId == TransitionId then
			CancelTransition()
		end
	end),
	true
)

Cleanup:Add(LocalPlayer.CharacterRemoving:Connect(CancelTransition), "Disconnect")

script.Destroying:Connect(function()
	Cleanup:Destroy()
end)
