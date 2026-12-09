--!strict
--!native
--!optimize 2

-- Services --
const RunService = game:GetService("RunService") :: RunService
const Workspace = game:GetService("Workspace") :: Workspace

-- Libraries --
const PilotPoseIkHelper = require(script.Parent:WaitForChild("PilotPoseIkHelper"))

-- Configs --
const UPRIGHT_FRAME = PilotPoseIkHelper.UPRIGHT_FRAME

type PoseStyle = { root: CFrame, arm: number, hip: number, knee: number }
type SavedJointState = PilotPoseIkHelper.SavedJointState

-- Tables --
const PoseStyles = {
	Prone = { root = CFrame.identity, arm = 170, hip = 0, knee = 0 },
	Wings = { root = CFrame.identity, arm = 0, hip = 0, knee = 0 },
	Seated = { root = UPRIGHT_FRAME * CFrame.Angles(math.rad(-12), 0, 0), arm = 55, hip = 85, knee = -85 },
	Hanging = { root = UPRIGHT_FRAME, arm = 0, hip = 8, knee = -12 },
	Standing = { root = UPRIGHT_FRAME, arm = 25, hip = 0, knee = 0 },
} :: { [string]: PoseStyle }

const PilotPose = {}

-- Functions --
-- ============================================================================
-- 1. AVATAR JOINT POSING, ROTOR SPIN & BOOSTER LEAN STEPPING
-- ============================================================================

const function PoseLimbJoint(Joint: any, SavedJoints: { [Instance]: SavedJointState }, AnatomicalOffset: CFrame)
	if not Joint then
		return
	end
	if not SavedJoints[Joint] then
		SavedJoints[Joint] = {
			transform = Joint.Transform,
			fixed = Joint:GetAttribute("PilotPoseFixed"),
			pose = Joint:GetAttribute("PilotPoseTransform"),
		}
	end
	const OriginalC0: CFrame = Joint.C0
	const PosedC0 = CFrame.new(OriginalC0.Position)
		* OriginalC0.Rotation
		* Joint.C1.Rotation:Inverse()
		* AnatomicalOffset
		* Joint.C1.Rotation
	PilotPoseIkHelper.setJointTransform(Joint, OriginalC0:Inverse() * PosedC0)
end

--[=[
	Applies R6/R15 pilot limb poses, grip/foot IK targets, fan rotors, and booster lean to a rider character.
	@param Character Model -- Pilot character model.
	@param VisualModel Model -- Mounted sled or glider visual model carrying `PilotStyle` attributes.
	@return (() -> ())? -- Idempotent cleanup closure restoring original avatar joint state, or nil on failure.
]=]
function PilotPose.apply(Character: Model, VisualModel: Model): (() -> ())?
	const StyleNameAttr = VisualModel:GetAttribute("PilotStyle")
	const StyleName = if type(StyleNameAttr) == "string" then StyleNameAttr else ""
	const StyleConfig = PoseStyles[StyleName]
	const RootPart = Character:FindFirstChild("HumanoidRootPart")
	const Humanoid = Character:FindFirstChildOfClass("Humanoid")
	if not StyleConfig or not RootPart or not RootPart:IsA("BasePart") or not Humanoid then
		warn("[Gliders] PilotStyle and a live character are required")
		return nil
	end

	const JointsByName = {} :: { [string]: any }
	const JointsByPart = {} :: { [BasePart]: any }
	const RotorMotors = {} :: { Motor6D }
	const LeaningMotors = {} :: { Motor6D }

	for _, Descendant: Instance in ipairs(VisualModel:GetDescendants()) do
		if Descendant:IsA("Motor6D") then
			if typeof(Descendant:GetAttribute("FanSpinSpeed")) == "number" then
				table.insert(RotorMotors, Descendant)
			end
			if typeof(Descendant:GetAttribute("BoosterLeanFrame")) == "CFrame" then
				table.insert(LeaningMotors, Descendant)
			end
		end
	end

	for _, Descendant: Instance in ipairs(Character:GetDescendants()) do
		if Descendant:IsA("Motor6D") or Descendant:IsA("AnimationConstraint") then
			const JointRecord = Descendant :: any
			if JointRecord.Part0 and JointRecord.Part1 then
				JointsByName[JointRecord.Part1.Name] = JointRecord
				JointsByPart[JointRecord.Part1] = JointRecord
			end
		end
	end

	const BodyJoint = JointsByName.LowerTorso or JointsByName.Torso
	if not BodyJoint or BodyJoint.Part0 ~= RootPart then
		warn("[Gliders] Pilot pose requires an R6 or R15 avatar root joint")
		return nil
	end

	const SavedJoints = {} :: { [Instance]: SavedJointState }
	const SuspendedEggControls = {} :: { [IKControl]: boolean }
	const ReclineAttr = VisualModel:GetAttribute("PilotRecline")
	const ArmAngleAttr = VisualModel:GetAttribute("PilotArmAngle")
	const HeadAngleAttr = VisualModel:GetAttribute("PilotHeadAngle")
	const KneeAngleAttr = VisualModel:GetAttribute("PilotKneeAngle")

	PoseLimbJoint(BodyJoint, SavedJoints, CFrame.identity)
	const BodyFrame = if StyleName == "Seated" and type(ReclineAttr) == "number"
		then UPRIGHT_FRAME * CFrame.Angles(math.rad(ReclineAttr), 0, 0)
		else StyleConfig.root
	const ShoulderDeg = if type(ArmAngleAttr) == "number" then ArmAngleAttr else StyleConfig.arm
	PilotPoseIkHelper.setJointTransform(BodyJoint, BodyJoint.C0:Inverse() * BodyFrame * BodyJoint.C0)
	PoseLimbJoint(JointsByName.UpperTorso, SavedJoints, CFrame.identity)

	const NeckDeg = if type(HeadAngleAttr) == "number"
		then HeadAngleAttr
		elseif StyleName == "Prone" or StyleName == "Wings" then 70
		else 0
	PoseLimbJoint(JointsByName.Head, SavedJoints, CFrame.Angles(math.rad(NeckDeg), 0, 0))

	const KneeDeg = if type(KneeAngleAttr) == "number" then KneeAngleAttr else StyleConfig.knee
	for _, Side: string in ipairs({ "Left", "Right" }) do
		const SideSign = if Side == "Left" then -1 else 1
		const SpreadRad = if StyleName == "Wings" then SideSign * math.rad(75) else SideSign * math.rad(8)
		const ArmJoint = JointsByName[Side .. "UpperArm"] or JointsByName[Side .. " Arm"]
		const LegJoint = JointsByName[Side .. "UpperLeg"] or JointsByName[Side .. " Leg"]
		PoseLimbJoint(ArmJoint, SavedJoints, CFrame.Angles(math.rad(ShoulderDeg), 0, SpreadRad))
		PoseLimbJoint(JointsByName[Side .. "LowerArm"], SavedJoints, CFrame.Angles(math.rad(-15), 0, 0))
		PoseLimbJoint(JointsByName[Side .. "Hand"], SavedJoints, CFrame.identity)
		PoseLimbJoint(LegJoint, SavedJoints, CFrame.Angles(math.rad(StyleConfig.hip), 0, 0))
		PoseLimbJoint(JointsByName[Side .. "LowerLeg"], SavedJoints, CFrame.Angles(math.rad(KneeDeg), 0, 0))
		PoseLimbJoint(JointsByName[Side .. "Foot"], SavedJoints, CFrame.identity)
	end

	for _, Child: Instance in ipairs(Humanoid:GetChildren()) do
		if Child:IsA("IKControl") and (Child.Name == "LeftEggArm" or Child.Name == "RightEggArm") then
			SuspendedEggControls[Child] = Child.Enabled
			Child.Enabled = false
		end
	end

	const CreatedControls = PilotPoseIkHelper.bindLimbTargets(
		Character,
		Humanoid,
		RootPart,
		VisualModel,
		JointsByName,
		JointsByPart,
		SavedJoints
	)

	local LeanAngle = 0
	const function StepTransforms(DeltaTime: number)
		if StyleName == "Hanging" then
			const GoalAngle = if VisualModel:GetAttribute("Boosting") then math.rad(-65) else 0
			LeanAngle += (GoalAngle - LeanAngle) * math.min(DeltaTime * 12, 1)
			const LeanRotation = CFrame.Angles(LeanAngle, 0, 0)
			PilotPoseIkHelper.setJointTransform(BodyJoint, BodyJoint.C0:Inverse() * StyleConfig.root * LeanRotation * BodyJoint.C0)
			for _, LeanMotor: Motor6D in ipairs(LeaningMotors) do
				const BaseLeanFrame = LeanMotor:GetAttribute("BoosterLeanFrame") :: CFrame
				if LeanMotor:GetAttribute("FanSpinSpeed") then
					LeanMotor.C0 = LeanRotation * BaseLeanFrame
				else
					LeanMotor.Transform = BaseLeanFrame:Inverse() * LeanRotation * BaseLeanFrame
				end
			end
		end

		const ServerNow = Workspace:GetServerTimeNow()
		for _, Rotor: Motor6D in ipairs(RotorMotors) do
			if Rotor.Parent then
				const SpinSpeed = Rotor:GetAttribute("FanSpinSpeed") :: number
				Rotor.Transform = CFrame.Angles(0, (ServerNow * SpinSpeed) % (2 * math.pi), 0)
			end
		end

		for JointInstance: Instance in pairs(SavedJoints) do
			const JointRecord = JointInstance :: any
			const PosedTransform = JointRecord:GetAttribute("PilotPoseTransform")
			if JointRecord.Parent and JointRecord:GetAttribute("PilotPoseFixed") and typeof(PosedTransform) == "CFrame" then
				JointRecord.Transform = PosedTransform
			end
		end
	end

	const PreAnimConnection = RunService.PreAnimation:Connect(StepTransforms)
	const PreSimConnection = RunService.PreSimulation:Connect(function()
		StepTransforms(0)
	end)

	local IsActive = true
	return function()
		if not IsActive then
			return
		end
		IsActive = false
		PreAnimConnection:Disconnect()
		PreSimConnection:Disconnect()
		for _, Control: IKControl in ipairs(CreatedControls) do
			Control:Destroy()
		end
		for JointInstance: Instance, SavedState: SavedJointState in pairs(SavedJoints) do
			const JointRecord = JointInstance :: any
			if JointRecord.Parent then
				JointRecord.Transform = SavedState.transform
				JointRecord:SetAttribute("PilotPoseFixed", SavedState.fixed)
				JointRecord:SetAttribute("PilotPoseTransform", SavedState.pose)
			end
		end
		for EggControl: IKControl, WasEnabled: boolean in pairs(SuspendedEggControls) do
			if EggControl.Parent then
				EggControl.Enabled = WasEnabled
			end
		end
	end
end

return table.freeze(PilotPose)
