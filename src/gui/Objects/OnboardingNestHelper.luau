--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const PlayerScripts = Players.LocalPlayer:WaitForChild("PlayerScripts") :: PlayerScripts
const ClientEggsPetsController = PlayerScripts:WaitForChild("Client"):WaitForChild("Objects"):WaitForChild("EggsPets"):WaitForChild("Controller") :: Folder
const Shared = ReplicatedStorage:WaitForChild("Shared") :: Folder
const Utilities = Shared:WaitForChild("Utilities") :: Folder
const UiCore = Utilities:WaitForChild("UI"):WaitForChild("Core") :: Folder

-- Libraries --
const PetTraitVisuals = require(ClientEggsPetsController:WaitForChild("PetTraitVisuals"))
const PetLabelStyle = require(UiCore:WaitForChild("PetLabelStyle"))

-- Configs --
export type NestVisualState = {
	privateNest: Model?,
	privateFrame: CFrame?,
	ring: Model?,
	ringRadius: number?,
	ringPosition: Vector3?,
}

-- Tables --
const OnboardingNestHelper = {}

-- Functions --

-- ============================================================================
-- 1. STARTER EGG NEST & CAPTURE RING VISUALS
-- ============================================================================

--[=[
	Creates, updates, or destroys the local PrivateStarterEgg nest and neon capture radius circle for LaunchFirst / FlyFirst.
	@param player LocalPlayer.
	@param guidanceFolder LocalOnboardingGuidance workspace Folder.
	@param isActive True when onboarding is active.
	@param stage Current OnboardingStage string.
	@param state Mutable NestVisualState record.
]=]
function OnboardingNestHelper.syncStarterNest(
	player: Player,
	guidanceFolder: Folder,
	isActive: boolean,
	stage: string,
	state: NestVisualState
)
	const Position = player:GetAttribute("OnboardingNestPosition")
	const FrameValue = player:GetAttribute("OnboardingNestFrame")
	const Radius = player:GetAttribute("OnboardingNestRadius")
	const ShouldShow = isActive
		and (stage == "LaunchFirst" or stage == "FlyFirst")
		and typeof(Position) == "Vector3"
		and typeof(FrameValue) == "CFrame"
		and type(Radius) == "number"

	if not ShouldShow then
		if state.privateNest then
			state.privateNest:Destroy()
			state.privateNest = nil
		end
		if state.ring then
			state.ring:Destroy()
			state.ring = nil
		end
		state.privateFrame, state.ringRadius, state.ringPosition = nil, nil, nil
		return
	end

	const ValidPosition, ValidFrame, ValidRadius = Position :: Vector3, FrameValue :: CFrame, Radius :: number
	const Template = ReplicatedStorage:FindFirstChild("OnboardingNestTemplate")
	const ExpectedCount = if Template then Template:GetAttribute("FlightWarmupDescendantCount") else nil
	if
		not state.privateNest
		and Template
		and Template:IsA("Model")
		and type(ExpectedCount) == "number"
		and #Template:GetDescendants() == ExpectedCount
	then
		const Clone = Template:Clone()
		Clone.Name = "PrivateStarterEgg"
		for _, Descendant: Instance in ipairs(Clone:GetDescendants()) do
			if Descendant:IsA("BasePart") then
				Descendant.Anchored, Descendant.CanCollide = true, false
				Descendant.CanTouch, Descendant.CanQuery = false, false
			elseif Descendant:IsA("LuaSourceContainer") or Descendant:IsA("ProximityPrompt") then
				Descendant:Destroy()
			end
		end
		state.privateNest = Clone

		const EggModel = Clone:FindFirstChild("Egg")
		if EggModel and EggModel:IsA("Model") then
			PetTraitVisuals.apply(EggModel, tostring(player:GetAttribute("OnboardingNestMutation") or "Ordinary"))
			const EggPart = EggModel:FindFirstChildWhichIsA("BasePart", true)
			if EggPart then
				const Bounds, BoundsSize = EggModel:GetBoundingBox()
				PetLabelStyle.eggLabel(
					EggModel,
					EggPart,
					tostring(player:GetAttribute("OnboardingNestEggRarity") or "Common"),
					Vector3.new(0, Bounds.Position.Y + BoundsSize.Y / 2 - EggPart.Position.Y + 2, 0)
				)
			end
		end
		Clone.Parent = guidanceFolder
	end

	if state.privateNest and state.privateFrame ~= ValidFrame then
		state.privateNest:PivotTo(ValidFrame)
		state.privateFrame = ValidFrame
	end

	if state.ring and (state.ringRadius ~= ValidRadius or state.ringPosition ~= ValidPosition) then
		state.ring:Destroy()
		state.ring = nil
	end

	if not state.ring then
		const Circle = Instance.new("Model")
		Circle.Name = "StarterEggCaptureRadius"
		for SegmentIndex = 0, 47 do
			const AngleA, AngleB = SegmentIndex * math.pi / 24, (SegmentIndex + 1) * math.pi / 24
			const FirstPt = ValidPosition + Vector3.new(math.cos(AngleA) * ValidRadius, 0.25, math.sin(AngleA) * ValidRadius)
			const LastPt = ValidPosition + Vector3.new(math.cos(AngleB) * ValidRadius, 0.25, math.sin(AngleB) * ValidRadius)

			const Line = Instance.new("Part")
			Line.Name, Line.Material, Line.Color = "Circle", Enum.Material.Neon, Color3.fromRGB(78, 214, 255)
			Line.Anchored, Line.CanCollide, Line.CanTouch, Line.CanQuery, Line.CastShadow = true, false, false, false, false
			Line.Size = Vector3.new(0.65, 0.12, (LastPt - FirstPt).Magnitude)
			Line.CFrame = CFrame.lookAt((FirstPt + LastPt) / 2, LastPt)
			Line.Transparency, Line.Parent = 0.2, Circle
		end
		Circle.Parent = guidanceFolder
		state.ring, state.ringRadius, state.ringPosition = Circle, ValidRadius, ValidPosition
	end
end

return OnboardingNestHelper
