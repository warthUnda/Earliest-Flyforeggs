--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService
const Workspace = game:GetService("Workspace") :: Workspace

-- Libraries --
const Janitor = require(ReplicatedStorage.Packages.Janitor)

-- Configs --
const HANGING_BOOST_LEAN_RAD = math.rad(-65)
const LEAN_RESPONSE_RATE = 12
const CARRY_UPPER_PITCH = math.rad(160)
const CARRY_UPPER_YAW = math.rad(15)
const CARRY_LOWER_PITCH = math.rad(-35)
const TWO_PI = 2 * math.pi

type PoseEntry = {
	Visual: Instance,
	Motors: { [Instance]: boolean },
	Connections: { RBXScriptConnection },
	Lean: number,
}

-- Variables --
local PoseDeltaTime = 0

-- Tables --
const Cleanup = Janitor.new()
const CachedCharacters = {} :: { [Model]: PoseEntry }

-- Local Functions --
const function ClearCache(Character: Model)
	const Entry = CachedCharacters[Character]
	if not Entry then
		return
	end
	for _, Connection: RBXScriptConnection in Entry.Connections do
		Connection:Disconnect()
	end
	CachedCharacters[Character] = nil
end

const function ResolveVisual(Character: Model): Instance?
	local Visual: Instance? = Character:FindFirstChild("EquippedGlider")
	if not Visual or not Visual:GetAttribute("FlightFrame") then
		const Root = Character:FindFirstChild("HumanoidRootPart")
		const Weld = if Root then Root:FindFirstChild("SledRiderWeld") else nil
		if Weld and Weld:IsA("WeldConstraint") and Weld.Part0 then
			Visual = Weld.Part0:FindFirstChild("SledVisual")
		else
			Visual = nil
		end
	end
	if not Visual then
		const Root = Character:FindFirstChild("HumanoidRootPart")
		Visual = Character:FindFirstChild("CarriedEgg") or (if Root then Root:FindFirstChild("LeftPetGrip") else nil)
	end
	return Visual
end

const function ApplyMotorPose(
	MotorInstance: Instance,
	Hanging: boolean,
	Carrying: boolean,
	LeanRotation: CFrame,
	ServerNow: number
)
	const Motor = MotorInstance :: { [string]: any }
	const TransformAttr = MotorInstance:GetAttribute("PilotPoseTransform")
	const FanSpeed = MotorInstance:GetAttribute("FanSpinSpeed")
	const LeanBase = MotorInstance:GetAttribute("BoosterLeanFrame")
	const LimbName = if Motor.Part1 then Motor.Part1.Name else nil

	if Carrying and MotorInstance:IsA("AnimationConstraint") and LimbName then
		local CarryPose: CFrame? = nil
		if LimbName == "LeftUpperArm" or LimbName == "RightUpperArm" then
			const Sign = if LimbName == "LeftUpperArm" then -1 else 1
			CarryPose = CFrame.Angles(CARRY_UPPER_PITCH, 0, Sign * CARRY_UPPER_YAW)
		elseif LimbName == "LeftLowerArm" or LimbName == "RightLowerArm" then
			CarryPose = CFrame.Angles(CARRY_LOWER_PITCH, 0, 0)
		elseif LimbName == "LeftHand" or LimbName == "RightHand" then
			CarryPose = CFrame.identity
		end
		if CarryPose then
			const C1Rotation = (Motor.C1 :: CFrame).Rotation
			Motor.Transform = C1Rotation:Inverse() * CarryPose * C1Rotation
		end
		return
	end

	if not MotorInstance.Parent then
		return
	end
	if typeof(FanSpeed) == "number" then
		if Hanging and typeof(LeanBase) == "CFrame" then
			Motor.C0 = LeanRotation * LeanBase
		end
		Motor.Transform = CFrame.Angles(0, ServerNow * FanSpeed % TWO_PI, 0)
	elseif typeof(LeanBase) == "CFrame" then
		Motor.Transform = LeanBase:Inverse() * LeanRotation * LeanBase
	elseif MotorInstance:GetAttribute("PilotPoseFixed") and typeof(TransformAttr) == "CFrame" then
		const IsRootHanging = Hanging and Motor.Part0 ~= nil and Motor.Part0.Name == "HumanoidRootPart"
		if IsRootHanging then
			const C0Frame = Motor.C0 :: CFrame
			Motor.Transform = C0Frame:Inverse() * CFrame.Angles(math.pi / 2, 0, 0) * LeanRotation * C0Frame
		else
			Motor.Transform = TransformAttr
		end
	end
end

const function ApplyTransforms(DeltaTime: number)
	const Present = {} :: { [Model]: boolean }
	const ServerNow = Workspace:GetServerTimeNow()
	const Blend = math.min(DeltaTime * LEAN_RESPONSE_RATE, 1)

	for _, TargetPlayer: Player in Players:GetPlayers() do
		const Character = TargetPlayer.Character
		if not Character then
			continue
		end
		const Visual = ResolveVisual(Character)
		if not Visual then
			continue
		end

		Present[Character] = true
		local Entry = CachedCharacters[Character]
		if not Entry or Entry.Visual ~= Visual then
			ClearCache(Character)
			const Motors = {} :: { [Instance]: boolean }
			const function AddMotor(Descendant: Instance)
				if Descendant:IsA("Motor6D") or Descendant:IsA("AnimationConstraint") then
					Motors[Descendant] = true
				end
			end
			const Connections = {
				Character.DescendantAdded:Connect(AddMotor),
				Character.DescendantRemoving:Connect(function(Descendant: Instance)
					Motors[Descendant] = nil
				end),
			}
			for _, Descendant: Instance in Character:GetDescendants() do
				AddMotor(Descendant)
			end
			const NextEntry: PoseEntry = {
				Visual = Visual,
				Motors = Motors,
				Connections = Connections,
				Lean = 0,
			}
			Entry = NextEntry
			CachedCharacters[Character] = NextEntry
		end

		const Hanging = Visual:GetAttribute("PilotStyle") == "Hanging"
		const Carrying = Visual.Name == "CarriedEgg" or Visual.Name == "LeftPetGrip"
		const Goal = if Hanging and Visual:GetAttribute("Boosting") then HANGING_BOOST_LEAN_RAD else 0
		Entry.Lean += (Goal - Entry.Lean) * Blend
		const LeanRotation = CFrame.Angles(Entry.Lean, 0, 0)

		for MotorInstance: Instance in Entry.Motors do
			ApplyMotorPose(MotorInstance, Hanging, Carrying, LeanRotation, ServerNow)
		end
	end

	for Character: Model in CachedCharacters do
		if not Present[Character] then
			ClearCache(Character)
		end
	end
end

-- ============================================================================
-- 1. POST-ANIMATOR POSE SIMULATION PASS
-- ============================================================================

const BeforeAnimation = RunService.PreAnimation:Connect(function(DeltaTime: number)
	PoseDeltaTime = DeltaTime
end)

const PreSimConnection = RunService.PreSimulation:Connect(function()
	ApplyTransforms(PoseDeltaTime)
	PoseDeltaTime = 0
end)

Cleanup:Add(function()
	PreSimConnection:Disconnect()
	BeforeAnimation:Disconnect()
	for Character: Model in CachedCharacters do
		ClearCache(Character)
	end
end, true)

script.Destroying:Connect(function()
	Cleanup:Destroy()
end)
