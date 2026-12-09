--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const FlightCore = SharedFolder:WaitForChild("Utilities"):WaitForChild("Flight"):WaitForChild("Core") :: Folder

-- Libraries --
const LandingGround = require(FlightCore:WaitForChild("LandingGround"))
const RunTrace = require(FlightCore:WaitForChild("RunTrace"))
const NestSpawns = require(script.Parent.Parent:WaitForChild("SpawnerService"):WaitForChild("NestSpawns"))
const MotionHelper = require(script.Parent:WaitForChild("NestCaptureMotionHelper"))
const SequenceHelper = require(script.Parent:WaitForChild("NestCaptureSequenceHelper"))
const AnimationApplier = require(script.Parent:WaitForChild("AnimationApplier"))

-- Configs --
type Capture = MotionHelper.Capture
type SequenceContext = SequenceHelper.SequenceContext

-- Tables --
const NestCaptureWalkHelper = {}

-- Functions --

-- ============================================================================
-- 1. NEST RESERVATION & AUTOMATED APPROACH WALK
-- ============================================================================

--[=[
	Validates landing eligibility, reserves the nearest nest, clones its egg metadata,
	and prepares the character for the automated approach walk.

	@param Context SequenceContext -- Shared NestCapture sequence state.
	@param HasPendingRewards boolean -- True when player already holds pendingFusion or pendingApex.
	@param TargetPlayer Player -- Landed player.
	@param LandingPosition Vector3 -- World landing position.
	@param GroundY number -- World landing ground Y.
	@return (Capture?, Model?, Model?, BasePart?, Humanoid?) -- Reserved capture state, or nil when ineligible.
]=]
function NestCaptureWalkHelper.ReserveApproach(
	Context: SequenceContext,
	HasPendingRewards: boolean,
	TargetPlayer: Player,
	LandingPosition: Vector3,
	GroundY: number
): (Capture?, Model?, Model?, BasePart?, Humanoid?)
	if RunTrace.enabled() then
		RunTrace.write(TargetPlayer, "capture.request", { landingPosition = LandingPosition, groundY = GroundY })
	end
	if Context.pending[TargetPlayer] or Context.carrying[TargetPlayer] or HasPendingRewards then
		if RunTrace.enabled() then
			RunTrace.write(TargetPlayer, "capture.rejected", { reason = "pending or already carrying" })
		end
		return nil, nil, nil, nil, nil
	end
	const Character = TargetPlayer.Character
	const Humanoid = if Character then Character:FindFirstChildOfClass("Humanoid") else nil
	const Root = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
	if not Character or not Humanoid or not Root or not Root:IsA("BasePart") or Humanoid.Health <= 0 then
		return nil, nil, nil, nil, nil
	end
	const ReservedNest = NestSpawns.reserveNearLanding(TargetPlayer, LandingPosition, GroundY)
	if not ReservedNest then
		if RunTrace.enabled() then
			RunTrace.write(TargetPlayer, "capture.rejected", { reason = "no eligible nest" })
		end
		return nil, nil, nil, nil, nil
	end
	const SourceEgg = ReservedNest:FindFirstChild("Egg")
	if not SourceEgg or not SourceEgg:IsA("Model") then
		NestSpawns.releaseReservation(ReservedNest)
		return nil, nil, nil, nil, nil
	end
	const ClonedEgg = SourceEgg:Clone()
	for _, Key: string in ipairs({ "EggRarity", "EggNumber", "EggSizeVariant", "EggSizeMultiplier", "Mutation", "WeightRoll", "OnboardingOwnerUserId" }) do
		ClonedEgg:SetAttribute(Key, ReservedNest:GetAttribute(Key))
	end
	const ActiveCapture: Capture = { character = Character, nest = ReservedNest, egg = ClonedEgg, rig = {} }
	Context.pending[TargetPlayer] = ActiveCapture
	Root.Anchored = false
	Root:SetNetworkOwner(nil)
	Humanoid:ChangeState(Enum.HumanoidStateType.Running)
	Context.setPhase(TargetPlayer, "Walking")
	if RunTrace.enabled() then
		RunTrace.write(TargetPlayer, "capture.walk.begin", { nest = ReservedNest, state = RunTrace.snapshot(TargetPlayer, Root) })
	end
	return ActiveCapture, ReservedNest, Character, Root, Humanoid
end

--[=[
	Drives the server-owned character approach toward a reserved nest, handling water
	crossing and low step-up jumps, and faces the nest upon arrival.

	@param Context SequenceContext -- Shared NestCapture sequence state.
	@param TargetPlayer Player -- Player walking to the nest.
	@param ActiveCapture Capture -- Active capture record.
	@param ReservedNest Model -- Reserved world or starter nest.
	@param Character Model -- Player character model.
	@param Root BasePart -- Character HumanoidRootPart.
	@param Humanoid Humanoid -- Character Humanoid.
	@param LandingPosition Vector3 -- Initial landing world position.
	@param GroundY number -- Initial landing ground Y elevation.
	@return (boolean, boolean) -- Tuple of (arrived, timedOutOrFailedWhileAlive).
]=]
function NestCaptureWalkHelper.RunApproach(
	Context: SequenceContext,
	TargetPlayer: Player,
	ActiveCapture: Capture,
	ReservedNest: Model,
	Character: Model,
	Root: BasePart,
	Humanoid: Humanoid,
	LandingPosition: Vector3,
	GroundY: number
): (boolean, boolean)
	if
		Context.pending[TargetPlayer] ~= ActiveCapture
		or TargetPlayer.Parent == nil
		or TargetPlayer.Character ~= ActiveCapture.character
		or Humanoid.Health <= 0
	then
		return false, false
	end

	const Center = ReservedNest:GetAttribute("CaptureCenter") :: Vector3
	const Offset = Vector3.new(LandingPosition.X - Center.X, 0, LandingPosition.Z - Center.Z)
	const Direction = if Offset.Magnitude > 0.001 then Offset.Unit else Vector3.new(1, 0, 0)
	const _: CFrame, NestSize: Vector3 = ReservedNest:GetBoundingBox()
	local Edge = Center + Direction * (math.max(NestSize.X, NestSize.Z) / 2 + 2)

	const Parameters = RaycastParams.new()
	Parameters.FilterType = Enum.RaycastFilterType.Exclude
	const Excluded: { Instance } = { Character }
	const SpawnedNests = Workspace:FindFirstChild("SpawnedNests")
	if SpawnedNests then
		table.insert(Excluded, SpawnedNests)
	end
	for _, OtherPlayer: Player in Players:GetPlayers() do
		if OtherPlayer.Character and OtherPlayer.Character ~= Character then
			table.insert(Excluded, OtherPlayer.Character)
		end
	end
	Parameters.FilterDescendantsInstances, Parameters.RespectCanCollide = Excluded, true
	Parameters.CollisionGroup = Root.CollisionGroup

	const IsTutorial = ReservedNest:GetAttribute("OnboardingOwnerUserId") == TargetPlayer.UserId
	const DistanceToEgg = Vector3.new(Root.Position.X - Edge.X, 0, Root.Position.Z - Edge.Z).Magnitude
	const WalkTimeout = if IsTutorial then math.max(6, DistanceToEgg / math.max(1, Humanoid.WalkSpeed) * 2 + 4) else 6
	const Deadline = os.clock() + WalkTimeout

	local ProgressDistance, ProgressAt = DistanceToEgg, os.clock()
	local JumpDistance = nil :: number?
	local GroundedSamples = 0 :: number

	while
		Context.pending[TargetPlayer] == ActiveCapture
		and TargetPlayer.Parent ~= nil
		and TargetPlayer.Character == ActiveCapture.character
		and Humanoid.Health > 0
		and Context.phaseOf(TargetPlayer) == "Walking"
		and os.clock() < Deadline
	do
		const ProbeTop = math.max(Root.Position.Y + 4, GroundY + 4)
		const Surface = Workspace:Raycast(
			Vector3.new(Root.Position.X, ProbeTop, Root.Position.Z),
			Vector3.new(0, Root.Position.Y - LandingGround.standHeight(Character, Root, Humanoid) - 6 - ProbeTop, 0),
			Parameters
		)
		MotionHelper.UpdateWaterWalk(TargetPlayer, ActiveCapture, Root, Humanoid, Surface, Parameters, Excluded)
		Humanoid.Jump = false

		if RunTrace.sample(TargetPlayer, "capture.walk") and RunTrace.enabled() then
			RunTrace.write(TargetPlayer, "capture.walk.sample", { edge = Edge, progressAt = ProgressAt, jumpDistance = JumpDistance, groundedSamples = GroundedSamples, state = RunTrace.snapshot(TargetPlayer, Root) })
		end

		local CurrentDistance = Vector3.new(Root.Position.X - Edge.X, 0, Root.Position.Z - Edge.Z).Magnitude
		const IsGrounded = Humanoid.FloorMaterial ~= Enum.Material.Air and math.abs(Root.AssemblyLinearVelocity.Y) < 2
		const OnNestLevel = math.abs(Root.Position.Y - LandingGround.standHeight(Character, Root, Humanoid) - Center.Y) <= 3.5

		if CurrentDistance < 3 and IsGrounded and not OnNestLevel and Edge ~= Center then
			Edge = Center
			ProgressDistance = Vector3.new(Root.Position.X - Center.X, 0, Root.Position.Z - Center.Z).Magnitude
			CurrentDistance, ProgressAt, JumpDistance = ProgressDistance, os.clock(), nil
		end

		GroundedSamples = if CurrentDistance < 3 and IsGrounded and OnNestLevel then GroundedSamples + 1 else 0
		if GroundedSamples >= 2 or (IsTutorial and os.clock() - ProgressAt > 5) then
			break
		end
		if ProgressDistance - CurrentDistance > 0.5 then
			ProgressDistance, ProgressAt = CurrentDistance, os.clock()
		end
		if JumpDistance and IsGrounded and JumpDistance - CurrentDistance > 1 then
			JumpDistance = nil
		end
		if IsGrounded and not JumpDistance and os.clock() - ProgressAt >= 0.4 and MotionHelper.SafeJump(Character, Root, Humanoid, Edge, Parameters) then
			JumpDistance = CurrentDistance
			if RunTrace.enabled() then
				RunTrace.write(TargetPlayer, "capture.walk.jump", { distance = CurrentDistance, target = Edge, state = RunTrace.snapshot(TargetPlayer, Root) })
			end
			AnimationApplier.TriggerJump(Humanoid)
		end

		AnimationApplier.StepWalk(Humanoid, Edge)
		task.wait(0.1)
	end

	if
		Context.pending[TargetPlayer] ~= ActiveCapture
		or TargetPlayer.Parent == nil
		or TargetPlayer.Character ~= ActiveCapture.character
		or Humanoid.Health <= 0
	then
		return false, false
	end
	if GroundedSamples < 2 or Context.phaseOf(TargetPlayer) ~= "Walking" then
		if RunTrace.enabled() then
			RunTrace.write(TargetPlayer, "capture.walk.failed", { groundedSamples = GroundedSamples, remaining = (Root.Position - Edge).Magnitude, expired = os.clock() >= Deadline, state = RunTrace.snapshot(TargetPlayer, Root) })
		end
		return false, true
	end

	if RunTrace.enabled() then
		RunTrace.write(TargetPlayer, "capture.walk.arrived", { target = Edge, groundedSamples = GroundedSamples })
	end
	Humanoid:MoveTo(Root.Position)
	Humanoid.Jump = false
	Root.AssemblyLinearVelocity, Root.AssemblyAngularVelocity, Root.Anchored = Vector3.zero, Vector3.zero, true
	MotionHelper.StopWaterWalk(ActiveCapture)

	const Facing = Vector3.new(Center.X - Root.Position.X, 0, Center.Z - Root.Position.Z)
	Root.CFrame = CFrame.lookAt(Root.Position, Root.Position + (if Facing.Magnitude > 0.001 then Facing else -Direction))
	return true, false
end

return NestCaptureWalkHelper
