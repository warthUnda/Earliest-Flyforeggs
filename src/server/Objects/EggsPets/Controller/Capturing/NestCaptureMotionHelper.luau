--!strict
--!native
--!optimize 2

-- Services --
const PhysicsService = game:GetService("PhysicsService") :: PhysicsService
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const FlightCore = SharedFolder:WaitForChild("Utilities"):WaitForChild("Flight"):WaitForChild("Core") :: Folder

-- Libraries --
const LandingGround = require(FlightCore:WaitForChild("LandingGround"))
const RunTrace = require(FlightCore:WaitForChild("RunTrace"))
const AnimationApplier = require(script.Parent:WaitForChild("AnimationApplier"))

-- Configs --
const WATER_WALKER = "NestWaterWalker" :: string
const WATER_SUPPORT = "NestWaterSupport" :: string

export type Capture = {
	character: Model,
	nest: Model?,
	savedEggId: string?,
	savedEggKind: ("Fusion" | "Apex")?,
	egg: Model,
	rig: { Instance },
	stopWaterWalk: (() -> ())?,
	waterSupport: Part?,
	placementPrompt: ProximityPrompt?,
}

export type Cheer = {
	character: Model,
	capture: Capture?,
	track: AnimationTrack?,
	egg: Model?,
}

export type ReturnTransition = {
	id: number,
	phase: "Covering" | "Covered" | "Revealing" | "Revealed",
}

for _, GroupName: string in { WATER_WALKER, WATER_SUPPORT } do
	if not PhysicsService:IsCollisionGroupRegistered(GroupName) then
		PhysicsService:RegisterCollisionGroup(GroupName)
	end
end

-- Tables --
const NestCaptureMotionHelper = {}

-- Functions --

-- ============================================================================
-- 1. WATER WALKING SUPPORT
-- ============================================================================

--[=[
	Tears down temporary water-walking collision groups and support parts for an active capture.

	@param TargetCapture Capture -- Active capture record.
]=]
function NestCaptureMotionHelper.StopWaterWalk(TargetCapture: Capture)
	const StopCallback = TargetCapture.stopWaterWalk
	if StopCallback then
		TargetCapture.stopWaterWalk = nil
		StopCallback()
	end
end

--[=[
	Creates or updates an invisible water-surface support slab beneath the walking character
	whenever the capture approach crosses terrain water.

	@param TargetPlayer Player -- Player approaching a nest.
	@param TargetCapture Capture -- Active capture record.
	@param Root BasePart -- Character HumanoidRootPart.
	@param Humanoid Humanoid -- Character Humanoid.
	@param Hit RaycastResult? -- Ground probe result beneath the character.
	@param Parameters RaycastParams -- Shared walk raycast parameters.
	@param Excluded { Instance } -- Base raycast exclusion list.
]=]
function NestCaptureMotionHelper.UpdateWaterWalk(
	TargetPlayer: Player,
	TargetCapture: Capture,
	Root: BasePart,
	Humanoid: Humanoid,
	Hit: RaycastResult?,
	Parameters: RaycastParams,
	Excluded: { Instance }
)
	if not Hit or Hit.Material ~= Enum.Material.Water then
		NestCaptureMotionHelper.StopWaterWalk(TargetCapture)
		return
	end

	local Surface = TargetCapture.waterSupport
	if not TargetCapture.stopWaterWalk then
		for _, Group in PhysicsService:GetRegisteredCollisionGroups() do
			PhysicsService:CollisionGroupSetCollidable(WATER_SUPPORT, Group.name, Group.name == WATER_WALKER)
		end
		const SavedGroups = {} :: { [BasePart]: string }
		const function ChangeGroup(TargetInstance: Instance)
			if not TargetInstance:IsA("BasePart") then
				return
			end
			if SavedGroups[TargetInstance] == nil then
				SavedGroups[TargetInstance] = TargetInstance.CollisionGroup
			end
			TargetInstance.CollisionGroup = WATER_WALKER
		end

		for _, Descendant: Instance in TargetCapture.character:GetDescendants() do
			ChangeGroup(Descendant)
		end
		const AddedConn = TargetCapture.character.DescendantAdded:Connect(ChangeGroup)
		const WasSwimming = Humanoid:GetStateEnabled(Enum.HumanoidStateType.Swimming)
		Humanoid:SetStateEnabled(Enum.HumanoidStateType.Swimming, false)
		Humanoid:SetStateEnabled(Enum.HumanoidStateType.Climbing, false)
		TargetPlayer:SetAttribute("NestWaterWalking", true)

		const Support = Instance.new("Part")
		Surface = Support
		Support.Name = "NestWaterSupport"
		Support.Size = Vector3.new(8, 0.5, 8)
		Support.Anchored = true
		Support.Transparency = 1
		Support.CanTouch = false
		Support.CanQuery = false
		Support.CollisionGroup = WATER_SUPPORT
		Support.CFrame = CFrame.new(Root.Position.X, Hit.Position.Y - 0.25, Root.Position.Z)
		Support.Parent = Workspace
		TargetCapture.waterSupport = Support

		const Filtered = table.clone(Excluded)
		table.insert(Filtered, Support)
		Parameters.FilterDescendantsInstances = Filtered

		TargetCapture.stopWaterWalk = function()
			TargetCapture.waterSupport = nil
			Parameters.FilterDescendantsInstances = Excluded
			AddedConn:Disconnect()
			for Part: BasePart, OriginalGroup: string in SavedGroups do
				if Part.Parent then
					Part.CollisionGroup = OriginalGroup
				end
			end
			Support:Destroy()
			Humanoid:SetStateEnabled(Enum.HumanoidStateType.Swimming, WasSwimming)
			TargetPlayer:SetAttribute("NestWaterWalking", nil)
			if RunTrace.enabled() then
				RunTrace.write(TargetPlayer, "capture.water.stop", { state = RunTrace.snapshot(TargetPlayer, Root) })
			end
		end

		AnimationApplier.SnapToWaterSurface(TargetCapture.character, Root, Humanoid, Hit.Position.Y)

		if RunTrace.enabled() then
			RunTrace.write(
				TargetPlayer,
				"capture.water.begin",
				{ surface = Hit.Position, state = RunTrace.snapshot(TargetPlayer, Root) }
			)
		end
	end

	if Surface then
		Surface.CFrame = CFrame.new(Root.Position.X, Hit.Position.Y - 0.25, Root.Position.Z)
	end
end

-- ============================================================================
-- 2. STEP-UP JUMP CLEARANCE
-- ============================================================================

--[=[
	Evaluates whether an automated character walk should jump over a low step obstacle
	with sufficient headroom and landing support.

	@param Character Model -- Walking character model.
	@param Root BasePart -- Character HumanoidRootPart.
	@param Humanoid Humanoid -- Character Humanoid.
	@param Target Vector3 -- Walk destination position.
	@param Parameters RaycastParams -- Shared raycast parameters.
	@return boolean -- True when a jump over the step is unobstructed and reachable.
]=]
function NestCaptureMotionHelper.SafeJump(
	Character: Model,
	Root: BasePart,
	Humanoid: Humanoid,
	Target: Vector3,
	Parameters: RaycastParams
): boolean
	const Delta = Vector3.new(Target.X - Root.Position.X, 0, Target.Z - Root.Position.Z)
	if
		Delta.Magnitude < 3
		or not Humanoid:GetStateEnabled(Enum.HumanoidStateType.Jumping)
		or Workspace.Gravity <= 0
	then
		return false
	end

	const Direction = Delta.Unit
	const Floor = Workspace:Raycast(
		Root.Position,
		Vector3.new(0, -LandingGround.standHeight(Character, Root, Humanoid) - 0.75, 0),
		Parameters
	)
	if not Floor or Floor.Normal.Y <= 0.5 then
		return false
	end

	const Face = Workspace:Raycast(
		Floor.Position + Vector3.new(0, 0.65, 0),
		Direction * math.min(Root.Size.Z / 2 + 2, Delta.Magnitude),
		Parameters
	)
	if
		not Face
		or Face.Instance:IsA("TrussPart")
		or math.abs(Face.Normal.Y) >= 0.5
		or Face.Normal:Dot(Direction) >= -0.2
	then
		return false
	end

	const Beyond = Vector3.new(Face.Position.X, Floor.Position.Y, Face.Position.Z)
		+ Direction * (Root.Size.Z / 2 + 0.75)
	const Support = Workspace:Raycast(Beyond + Vector3.new(0, 3.75, 0), Vector3.new(0, -4, 0), Parameters)
	if not Support or Support.Normal.Y <= 0.5 then
		return false
	end

	const Rise = Support.Position.Y - Floor.Position.Y
	const JumpHeight = if Humanoid.UseJumpPower
		then (Humanoid.JumpPower ^ 2) / (2 * Workspace.Gravity)
		else Humanoid.JumpHeight
	if Rise <= 0.25 or Rise > 3.5 or JumpHeight <= Rise + 0.25 then
		return false
	end

	const Bounds: CFrame, Size: Vector3 = Character:GetBoundingBox()
	const BodySize = Vector3.new(math.max(Size.X - 0.1, 0.1), math.max(Size.Y - 0.1, 0.1), math.max(Size.Z - 0.1, 0.1))
	if Workspace:Blockcast(Bounds, BodySize, Vector3.new(0, JumpHeight, 0), Parameters) then
		return false
	end

	const Lift = Rise + 0.1
	const Overhead = JumpHeight - Lift
	if Workspace:Blockcast(Bounds + Vector3.new(0, JumpHeight, 0), BodySize, Vector3.new(0, -Overhead, 0), Parameters) then
		return false
	end

	const Corridor = Bounds + Vector3.new(0, Lift + Overhead / 2, 0)
	const CorridorSize = BodySize + Vector3.new(0, Overhead, 0)
	const Travel = Vector3.new(Beyond.X - Root.Position.X, 0, Beyond.Z - Root.Position.Z)
	return Workspace:Blockcast(Corridor, CorridorSize, Travel, Parameters) == nil
end

return NestCaptureMotionHelper
