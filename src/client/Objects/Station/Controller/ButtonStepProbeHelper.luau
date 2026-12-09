--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const Workspace = game:GetService("Workspace") :: Workspace

-- Libraries --
const LandingGround = require(ReplicatedStorage.Shared.Utilities.Flight.Core.LandingGround)
const OnboardingRules = require(ReplicatedStorage.Shared.Utilities.Economy.Core.OnboardingRules)

-- Configs --
export type StepController = {
	_button: BasePart,
	_model: Model,
	_janitor: any,
	_inputFeedback: (self: any, stepped: boolean?) -> (),
}

type StandingRecord = {
	Controller: StepController,
	Character: Model,
	SeenAt: number,
}

-- Variables --
local StepConnection: RBXScriptConnection? = nil
local CurrentStanding: StandingRecord? = nil

-- Tables --
const StepControllers = {} :: { [BasePart]: StepController }
const StepRaycastParams = RaycastParams.new()
StepRaycastParams.RespectCanCollide = true

const ButtonStepProbeHelper = {}

-- Local Functions --
const function ProbeStandingButton(LocalPlayer: Player): (StepController?, Model?)
	const Character = LocalPlayer.Character
	const HumanoidInstance = Character and Character:FindFirstChildOfClass("Humanoid")
	const RootPart = Character and Character:FindFirstChild("HumanoidRootPart")
	if
		not Character
		or not HumanoidInstance
		or HumanoidInstance.Health <= 0
		or HumanoidInstance.Sit
		or not RootPart
		or not RootPart:IsA("BasePart")
	then
		return nil, Character
	end

	StepRaycastParams.FilterDescendantsInstances = { Character }
	StepRaycastParams.CollisionGroup = RootPart.CollisionGroup
	const StandHeight = LandingGround.standHeight(Character, RootPart, HumanoidInstance)
	const HitResult = Workspace:Raycast(RootPart.Position, Vector3.new(0, -StandHeight - 0.5, 0), StepRaycastParams)
	if HitResult and HitResult.Normal.Y > 0.7 then
		return StepControllers[HitResult.Instance], Character
	end
	return nil, Character
end

const function StepFootProbe()
	const LocalPlayer = Players.LocalPlayer
	const HitController, Character = ProbeStandingButton(LocalPlayer)
	const PreviousStanding = CurrentStanding
	const NowClock = os.clock()

	if HitController and Character then
		CurrentStanding = {
			Controller = HitController,
			Character = Character,
			SeenAt = NowClock,
		}
		const IsNewContact = not PreviousStanding
			or PreviousStanding.Controller ~= HitController
			or PreviousStanding.Character ~= Character
		const StageAttr = LocalPlayer:GetAttribute("OnboardingStage")
		const StageName = if type(StageAttr) == "string" then StageAttr else "Complete"
		if IsNewContact and OnboardingRules.buttonsVisible(StageName, HitController._model.Name) then
			HitController:_inputFeedback(true)
		end
		return
	end

	if PreviousStanding and (PreviousStanding.Character ~= Character or NowClock - PreviousStanding.SeenAt >= 0.25) then
		CurrentStanding = nil
	end
end

-- Functions --
-- ============================================================================
-- 1. SHARED FOOT-STEP GROUND PROBE
-- ============================================================================

--[=[
	Registers a station button controller with the shared local foot-step raycast probe.

	@param Controller The `ButtonEffects` controller instance to watch.
]=]
function ButtonStepProbeHelper.WatchSteps(Controller: StepController)
	StepControllers[Controller._button] = Controller
	Controller._janitor:Add(function()
		StepControllers[Controller._button] = nil
		if CurrentStanding and CurrentStanding.Controller == Controller then
			CurrentStanding = nil
		end
		if next(StepControllers) == nil and StepConnection then
			StepConnection:Disconnect()
			StepConnection = nil
		end
	end, true)

	if not StepConnection then
		StepConnection = RunService.Heartbeat:Connect(StepFootProbe)
	end
end

return ButtonStepProbeHelper
