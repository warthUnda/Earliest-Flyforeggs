--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UtilitiesFolder = SharedFolder:WaitForChild("Utilities") :: Folder

-- Libraries --
const OnboardingRules = require(UtilitiesFolder.Economy.Core.OnboardingRules)
const LandingGround = require(UtilitiesFolder.Flight.Core.LandingGround)

-- Configs --
const PROMPT_RANGE = 12
const PRESS_LOCKOUT = 0.35
const STEP_INTERVAL = 0.1
const STEP_RELEASE = 0.25
const GO_FEEDBACK_DELAY = 0.245
const GO_STEP_FEEDBACK_DELAY = 0.07

type StandingRecord = {
	part: BasePart,
	character: Model,
	seen: number,
}

-- Variables --
local StepElapsed = 0
const ProbeParams = RaycastParams.new()
ProbeParams.RespectCanCollide = true

-- Tables --
const StepActions = {} :: { [BasePart]: (Player) -> () }
const StandingByPlayer = {} :: { [Player]: StandingRecord }
const StationButtons = {}

-- Functions --
-- ============================================================================
-- 1. GROUND-PROBE STEP DETECTION & BUTTON BINDING
-- ============================================================================

const function ProbeSteppedButton(Character: Model, Humanoid: Humanoid, RootPart: BasePart): BasePart?
	if Humanoid.Health <= 0 or Humanoid.Sit then
		return nil
	end
	const StandHeight = LandingGround.standHeight(Character, RootPart, Humanoid)
	ProbeParams.FilterDescendantsInstances = { Character }
	ProbeParams.CollisionGroup = RootPart.CollisionGroup
	const HitResult = Workspace:Raycast(RootPart.Position, Vector3.new(0, -StandHeight - 0.5, 0), ProbeParams)
	if HitResult and HitResult.Normal.Y > 0.7 and StepActions[HitResult.Instance] then
		return HitResult.Instance
	end
	return nil
end

RunService.Heartbeat:Connect(function(DeltaTime: number)
	StepElapsed += DeltaTime
	if StepElapsed < STEP_INTERVAL or next(StepActions) == nil then
		return
	end
	StepElapsed = 0

	const Now = os.clock()
	for _, TargetPlayer: Player in ipairs(Players:GetPlayers()) do
		const Character = TargetPlayer.Character
		const Humanoid = if Character then Character:FindFirstChildOfClass("Humanoid") else nil
		const RootCandidate = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
		const RootPart = if RootCandidate and RootCandidate:IsA("BasePart") then RootCandidate else nil
		const SteppedPart = if Character and Humanoid and RootPart
			then ProbeSteppedButton(Character, Humanoid, RootPart)
			else nil

		const PreviousStanding = StandingByPlayer[TargetPlayer]
		if SteppedPart and Character then
			StandingByPlayer[TargetPlayer] = {
				part = SteppedPart,
				character = Character,
				seen = Now,
			}
			const IsNewStep = not PreviousStanding
				or PreviousStanding.part ~= SteppedPart
				or PreviousStanding.character ~= Character
			const ButtonParent = SteppedPart.Parent
			const StageAttr = (TargetPlayer:GetAttribute("OnboardingStage") or "Complete") :: any
			if IsNewStep and ButtonParent and OnboardingRules.buttonsVisible(StageAttr, ButtonParent.Name) then
				task.spawn(StepActions[SteppedPart], TargetPlayer)
			end
		elseif
			PreviousStanding
			and (PreviousStanding.character ~= Character or Now - PreviousStanding.seen >= STEP_RELEASE)
		then
			StandingByPlayer[TargetPlayer] = nil
		end
	end
end)

Players.PlayerRemoving:Connect(function(LeavingPlayer: Player)
	StandingByPlayer[LeavingPlayer] = nil
end)

--[=[
	Binds step, ClickDetector, and ProximityPrompt interactions with debounce to a station button part.
	@param ButtonPart BasePart -- Physical `Button` part inside a station button model.
	@param ClickRange number -- Maximum ClickDetector activation distance in studs.
	@param ActionText string -- ProximityPrompt action label.
	@param ObjectText string -- ProximityPrompt object label.
	@param OnActivate (Player) -> boolean -- Server-authoritative button callback.
]=]
function StationButtons.bind(
	ButtonPart: BasePart,
	ClickRange: number,
	ActionText: string,
	ObjectText: string,
	OnActivate: (Player) -> boolean
)
	ButtonPart:SetAttribute("StationButton", true)
	const LastPressByPlayer = {} :: { [Player]: number }
	setmetatable(LastPressByPlayer, { __mode = "k" })

	const function Activate(TargetPlayer: Player, WasStepped: boolean?)
		const Now = os.clock()
		if Now - (LastPressByPlayer[TargetPlayer] or -math.huge) < PRESS_LOCKOUT then
			return
		end
		LastPressByPlayer[TargetPlayer] = Now

		if ButtonPart.Parent and ButtonPart.Parent.Name == "GoButton" then
			const CapturedCharacter = TargetPlayer.Character
			task.wait(if WasStepped then GO_STEP_FEEDBACK_DELAY else GO_FEEDBACK_DELAY)
			if
				TargetPlayer.Parent ~= Players
				or TargetPlayer.Character ~= CapturedCharacter
				or not ButtonPart.Parent
			then
				return
			end
		end
		OnActivate(TargetPlayer)
	end

	StepActions[ButtonPart] = function(TargetPlayer: Player)
		Activate(TargetPlayer, true)
	end

	ButtonPart.Destroying:Connect(function()
		StepActions[ButtonPart] = nil
		for TrackedPlayer: Player, State: StandingRecord in pairs(StandingByPlayer) do
			if State.part == ButtonPart then
				StandingByPlayer[TrackedPlayer] = nil
			end
		end
	end)

	const Detector = ButtonPart:FindFirstChildOfClass("ClickDetector") or Instance.new("ClickDetector")
	Detector.MaxActivationDistance = ClickRange
	Detector.Parent = ButtonPart
	Detector.MouseClick:Connect(function(TargetPlayer: Player)
		Activate(TargetPlayer, false)
	end)

	const Prompt = Instance.new("ProximityPrompt")
	Prompt.Name = "StationButtonPrompt"
	Prompt.ActionText = ActionText
	Prompt.ObjectText = ObjectText
	Prompt.KeyboardKeyCode = Enum.KeyCode.None
	Prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	Prompt.RequiresLineOfSight = false
	Prompt.MaxActivationDistance = PROMPT_RANGE
	Prompt.Triggered:Connect(function(TargetPlayer: Player)
		const Character = TargetPlayer.Character
		const RootPart = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
		if RootPart and RootPart:IsA("BasePart") and (RootPart.Position - ButtonPart.Position).Magnitude <= PROMPT_RANGE then
			Activate(TargetPlayer, false)
		end
	end)
	Prompt.Parent = ButtonPart
end

return table.freeze(StationButtons)
