--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Libraries --
const EggPetPools = require(ReplicatedStorage.Shared.Utilities.EggsPets.info.EggPetPools)
const EggPetsStateHelper = require(script.Parent.EggPetsStateHelper)
const EggPetsGreetingHelper = require(script.Parent.EggPetsGreetingHelper)
const EggPetsRoamHelper = require(script.Parent.EggPetsRoamHelper)

-- Configs --
const ARM_SIDES = { "Left", "Right" }

-- Tables --
const EggPetsPoseHelper = {}

-- Local Functions --
const function AttachHeldArmIk(
	Pet: EggPetsStateHelper.PetVisual,
	Character: Model,
	RootPart: BasePart,
	HumanoidInstance: Humanoid,
	BottomY: number
)
	local BothArmsReady = true
	for _, SideName: string in ipairs(ARM_SIDES) do
		const HandPart = Character:FindFirstChild(SideName .. "Hand")
		const UpperArmPart = Character:FindFirstChild(SideName .. "UpperArm")
		if not HandPart or not HandPart:IsA("BasePart") or not UpperArmPart or not UpperArmPart:IsA("BasePart") then
			BothArmsReady = false
			break
		end
	end

	if not BothArmsReady and HumanoidInstance.RigType ~= Enum.HumanoidRigType.R6 then
		return
	end

	for _, SideName: string in ipairs(ARM_SIDES) do
		const HandPart = Character:FindFirstChild(SideName .. "Hand")
		const UpperArmPart = Character:FindFirstChild(SideName .. "UpperArm")
		if HandPart and HandPart:IsA("BasePart") and UpperArmPart and UpperArmPart:IsA("BasePart") then
			const SideSign = if SideName == "Left" then -1 else 1
			const GripTarget = Instance.new("Attachment")
			GripTarget.Name = SideName .. "PetGrip"
			GripTarget.CFrame = CFrame.new(
				SideSign * math.min(Pet.radius * 0.3, 1.2),
				BottomY - RootPart.Position.Y + 0.2,
				0
			) * CFrame.Angles(0, 0, SideSign * math.rad(150))
			GripTarget.Parent = RootPart

			const ElbowPole = Instance.new("Attachment")
			ElbowPole.Name = SideName .. "PetElbow"
			ElbowPole.Position = Vector3.new(SideSign * 3, 1, 0.5)
			ElbowPole.Parent = RootPart

			const ArmIk = Instance.new("IKControl")
			ArmIk.Name = SideName .. "PetArm"
			ArmIk.Type = Enum.IKControlType.Transform
			ArmIk.ChainRoot = UpperArmPart
			ArmIk.EndEffector = HandPart
			ArmIk.Target = GripTarget
			ArmIk.Pole = ElbowPole
			ArmIk.SmoothTime = 0
			ArmIk.Parent = HumanoidInstance

			table.insert(Pet.heldRig, GripTarget)
			table.insert(Pet.heldRig, ElbowPole)
			table.insert(Pet.heldRig, ArmIk)
		end
	end
	Pet.heldCharacter = Character
end

-- Functions --
-- ============================================================================
-- 1. HELD IK, ABSORB ARC, AND WORLD POSE EVALUATION
-- ============================================================================

--[=[
	Computes the overhead held `CFrame` for a selected pet and maintains dual-arm `IKControl` rigs on the owner.

	@param Pet Active `PetVisual` record in `Held` mode.
	@return World-space overhead `CFrame`, or `nil` when character parts are missing.
]=]
function EggPetsPoseHelper.ComputeHeldFrame(Pet: EggPetsStateHelper.PetVisual): CFrame?
	const OwnerId = Pet.record:GetAttribute("OwnerUserId")
	const OwnerPlayer = if type(OwnerId) == "number" then Players:GetPlayerByUserId(OwnerId) else nil
	const Character = OwnerPlayer and OwnerPlayer.Character
	const RootPart = Character and Character:FindFirstChild("HumanoidRootPart")
	const HeadPart = Character and Character:FindFirstChild("Head")
	const HumanoidInstance = Character and Character:FindFirstChildOfClass("Humanoid")
	if
		not Character
		or not RootPart
		or not RootPart:IsA("BasePart")
		or not HeadPart
		or not HeadPart:IsA("BasePart")
		or not HumanoidInstance
	then
		EggPetsGreetingHelper.ClearHeldPose(Pet)
		return nil
	end

	const BottomY = HeadPart.Position.Y + HeadPart.Size.Y * 0.5 + 0.4
	if Pet.heldCharacter ~= Character then
		if Pet.heldCharacter or #Pet.heldRig > 0 then
			EggPetsGreetingHelper.ClearHeldPose(Pet)
		end
		AttachHeldArmIk(Pet, Character, RootPart, HumanoidInstance, BottomY)
	end

	return CFrame.new(RootPart.Position.X, BottomY + Pet.bottom, RootPart.Position.Z)
		* RootPart.CFrame.Rotation
		* Pet.rotation
end

--[=[
	Evaluates the quadratic Bezier shrink-and-absorb trajectory from the station into the owner's torso.

	@param Pet Active `PetVisual` record being absorbed.
	@param BaseFrame Fallback/starting world `CFrame`.
	@param ServerNow Current synchronized server timestamp.
	@return World `CFrame`, scale multiplier, and `true` once absorption completes.
]=]
function EggPetsPoseHelper.ComputeAbsorbFrame(
	Pet: EggPetsStateHelper.PetVisual,
	BaseFrame: CFrame,
	ServerNow: number
): (CFrame, number, boolean)
	const OwnerId = Pet.record:GetAttribute("OwnerUserId")
	const OwnerPlayer = if type(OwnerId) == "number" then Players:GetPlayerByUserId(OwnerId) else nil
	const Character = OwnerPlayer and OwnerPlayer.Character
	const RootPart = Character and Character:FindFirstChild("HumanoidRootPart")

	if RootPart and RootPart:IsA("BasePart") then
		if not Pet.absorbStartedAt then
			Pet.absorbStartedAt = ServerNow
			Pet.absorbFrom = BaseFrame.Position
		end
		const RawProgress = math.clamp((ServerNow - (Pet.absorbStartedAt :: number)) / EggPetPools.petAbsorbSeconds, 0, 1)
		const SmoothT = RawProgress * RawProgress * (3 - 2 * RawProgress)
		const StartPos = Pet.absorbFrom :: Vector3
		const EndPos = RootPart.Position + Vector3.new(0, 1.5, 0)
		const ControlPos = (StartPos + EndPos) * 0.5 + Vector3.new(0, 7, 0)
		const InvT = 1 - SmoothT
		const ArcPos = StartPos * (InvT * InvT) + ControlPos * (2 * InvT * SmoothT) + EndPos * (SmoothT * SmoothT)
		const NextFrame = CFrame.new(ArcPos) * BaseFrame.Rotation

		if Pet.model:GetAttribute("HatchPhase") ~= "Absorbing" then
			Pet.model:SetAttribute("HatchPhase", "Absorbing")
		end
		Pet.model:SetAttribute("AbsorbProgress", RawProgress)
		return NextFrame, 0.04 + 0.96 * (InvT * InvT), RawProgress == 1
	end

	const HoldDuration = if Pet.mode == "Hatching" then EggPetPools.petRevealHoldSeconds else 0
	if ServerNow > (Pet.revealFinishedAt :: number) + HoldDuration + 3 then
		return BaseFrame, 0.04, true
	elseif Pet.absorbStartedAt then
		return Pet.model:GetPivot(), Pet.model:GetScale() / Pet.ratio, false
	end

	return BaseFrame, 1, false
end

--[=[
	Evaluates a non-companion pet's target world `CFrame`, visual scale ratio, and completion flag for this frame.

	@param Visual Active `PetVisual` record.
	@param ServerNow Current synchronized server timestamp.
	@param DeltaTime Visual update delta time in seconds.
	@param IsFlying Whether the pet species hovers/flies.
	@return Target world `CFrame` (or `nil`), scale factor, and `true` if absorb/reveal finished and visual should despawn.
]=]
function EggPetsPoseHelper.EvaluatePetFrame(
	Visual: EggPetsStateHelper.PetVisual,
	ServerNow: number,
	DeltaTime: number,
	IsFlying: boolean
): (CFrame?, number, boolean)
	if Visual.mode ~= "Roaming" then
		Visual.nameplate.Enabled = Visual.mode == "Hatching" and Visual.nameplate.Name == "HatchOdds"
	end

	if Visual.mode == "Held" then
		if Visual.model:GetAttribute("HatchPhase") ~= "Held" then
			Visual.model:SetAttribute("HatchPhase", "Held")
		end
		if Visual.model:GetScale() ~= Visual.ratio then
			Visual.model:ScaleTo(Visual.ratio)
		end
		return EggPetsPoseHelper.ComputeHeldFrame(Visual), 1, false
	end

	if Visual.mode == "Returning" then
		const ReturnFrame, ReturnScale, IsComplete =
			EggPetsPoseHelper.ComputeAbsorbFrame(Visual, Visual.model:GetPivot(), ServerNow)
		if Visual.model:GetScale() ~= Visual.ratio * ReturnScale then
			Visual.model:ScaleTo(Visual.ratio * ReturnScale)
		end
		return ReturnFrame, ReturnScale, IsComplete
	end

	if
		not Visual.plate
		or not Visual.patch
		or not Visual.plate:IsDescendantOf(Workspace)
		or Visual.patch.Parent ~= Visual.plate
	then
		return nil, 1, false
	end

	const Pet = Visual :: EggPetsStateHelper.StationPetVisual
	local RevealScale = 1
	local BounceLift = 0
	local PitchLean = 0

	if Pet.mode == "Hatching" then
		const RevealStart = Pet.revealStartedAt :: number
		const Progress = math.clamp((ServerNow - RevealStart) / EggPetPools.petRevealSeconds, 0, 1)
		const Rem = Progress - 1
		RevealScale = 1 + 0.75 * (Rem * Rem * Rem) + 0.5 * (Rem * Rem)
		const Parabola = 4 * Progress * (1 - Progress)
		BounceLift = 1.8 * Parabola * Parabola * (1 + 0.25 * math.sin(Progress * math.pi * 4))

		if Pet.model:GetAttribute("HatchPhase") ~= "Reveal" then
			Pet.model:SetAttribute("HatchPhase", "Reveal")
		end
		if Pet.flash then
			Pet.flash.FillTransparency = 0.05 + 0.95 * Progress
		end
		if Progress == 1 and not Pet.revealFinishedAt then
			if Pet.flash then
				Pet.flash:Destroy()
				Pet.flash = nil
			end
			Pet.revealFinishedAt = ServerNow
		end
	else
		if Pet.model:GetAttribute("HatchPhase") ~= "Roaming" then
			Pet.model:SetAttribute("HatchPhase", "Roaming")
		end
		PitchLean = EggPetsRoamHelper.StepRoam(Pet, ServerNow, DeltaTime, IsFlying)
	end

	const LocalHeight = Pet.position.Y + Pet.bottom * RevealScale + 0.1 + Pet.flightLift + BounceLift
	local WorldFrame = Pet.plate.CFrame
		* CFrame.new(Pet.position.X, LocalHeight, Pet.position.Z)
		* CFrame.Angles(-PitchLean, Pet.yaw, 0)
		* Pet.rotation

	if
		Pet.mode == "Hatching"
		and Pet.revealFinishedAt
		and ServerNow > Pet.revealFinishedAt + EggPetPools.petRevealHoldSeconds + 1 / 60
	then
		local IsAbsorbed: boolean
		WorldFrame, RevealScale, IsAbsorbed = EggPetsPoseHelper.ComputeAbsorbFrame(Pet, WorldFrame, ServerNow)
		if IsAbsorbed then
			EggPetsStateHelper.CompletedHatches[EggPetsStateHelper.PetKey(Pet.record)] = true
			Pet.record:SetAttribute("HatchVisualComplete", true)
			return WorldFrame, RevealScale, true
		end
	end

	if Pet.mode == "Hatching" then
		Pet.yaw = EggPetsStateHelper.ComputeHatchYaw(
			Pet.plate,
			Pet.plate.CFrame:PointToObjectSpace(WorldFrame.Position),
			Pet.record:GetAttribute("OwnerUserId") :: number,
			Pet.yaw
		)
		WorldFrame = CFrame.new(WorldFrame.Position)
			* Pet.plate.CFrame.Rotation
			* CFrame.Angles(0, Pet.yaw, 0)
			* Pet.rotation
	end

	if Pet.model:GetScale() ~= Pet.ratio * RevealScale then
		Pet.model:ScaleTo(Pet.ratio * RevealScale)
	end
	return WorldFrame, RevealScale, false
end

return EggPetsPoseHelper
