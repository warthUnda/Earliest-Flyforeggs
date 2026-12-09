--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const FlightCore = SharedFolder:WaitForChild("Utilities"):WaitForChild("Flight"):WaitForChild("Core") :: Folder

-- Libraries --
const LandingGround = require(FlightCore:WaitForChild("LandingGround"))

-- Tables --
const AnimationApplier = {}

-- Functions --

-- ============================================================================
-- 1. ARM IK & CARRIED EGG MOTION RIGGING
-- ============================================================================

--[=[
	Installs dual-arm IKControl rigs and grip/elbow attachments on `Character` to hold an egg overhead.
	@param Character Model -- Carrying character model.
	@param Root BasePart -- Character HumanoidRootPart.
	@param Humanoid Humanoid -- Character Humanoid.
	@param SizeX number -- Width of the carried egg bounding box.
	@param BottomY number -- World Y elevation of the carried egg bottom.
	@param Rig { Instance } -- Mutable rig cleanup array.
]=]
function AnimationApplier.ApplyCarryArms(
	Character: Model,
	Root: BasePart,
	Humanoid: Humanoid,
	SizeX: number,
	BottomY: number,
	Rig: { Instance }
)
	for _, Side: string in ipairs({ "Left", "Right" }) do
		const Hand = Character:FindFirstChild(Side .. "Hand")
		const UpperArm = Character:FindFirstChild(Side .. "UpperArm")
		if not Hand or not UpperArm or not Hand:IsA("BasePart") or not UpperArm:IsA("BasePart") then
			continue
		end
		const Sign = if Side == "Left" then -1 else 1
		const Grip = Root.Position
			+ Root.CFrame.RightVector * (Sign * math.min(SizeX * 0.25, 1.2))
			+ Vector3.new(0, BottomY + 0.2 - Root.Position.Y, 0)

		const Target = Instance.new("Attachment")
		Target.Name, Target.Parent = Side .. "EggGrip", Root
		Target.CFrame = CFrame.new(Root.CFrame:PointToObjectSpace(Grip)) * CFrame.Angles(0, 0, Sign * math.rad(150))

		const Pole = Instance.new("Attachment")
		Pole.Name, Pole.Position, Pole.Parent = Side .. "EggElbow", Vector3.new(Sign * 3, 1, 0.5), Root

		const Control = Instance.new("IKControl")
		Control.Name, Control.Type = Side .. "EggArm", Enum.IKControlType.Transform
		Control.ChainRoot, Control.EndEffector = UpperArm, Hand
		Control.Target, Control.Pole, Control.SmoothTime, Control.Parent = Target, Pole, 0, Humanoid
		table.insert(Rig, Target)
		table.insert(Rig, Pole)
		table.insert(Rig, Control)
	end
end

--[=[
	Destroys all IK arm controls, attachments, and prompts stored in a capture rig list.
	@param Rig { Instance } -- Mutable rig cleanup array.
]=]
function AnimationApplier.ClearRig(Rig: { Instance })
	for _, RigInstance: Instance in ipairs(Rig) do
		RigInstance:Destroy()
	end
	table.clear(Rig)
end

--[=[
	Scales, positions overhead, welds, and attaches dual-arm IK grips onto a carried egg model.
	@param Character Model -- Carrying character model.
	@param Root BasePart -- Character HumanoidRootPart.
	@param Head BasePart? -- Optional character Head part.
	@param Humanoid Humanoid -- Character Humanoid.
	@param EggModel Model -- Egg model to mount overhead.
	@param CarryScale number -- Scale multiplier for carried eggs.
	@param Rig { Instance } -- Mutable rig cleanup array.
]=]
function AnimationApplier.MountCarriedEgg(
	Character: Model,
	Root: BasePart,
	Head: BasePart?,
	Humanoid: Humanoid,
	EggModel: Model,
	CarryScale: number,
	Rig: { Instance }
)
	const VisualPart = assert(EggModel:FindFirstChildWhichIsA("BasePart", true), "Carried egg has no visual part")

	VisualPart.PivotOffset = VisualPart.CFrame:ToObjectSpace(EggModel:GetPivot())
	EggModel.PrimaryPart = VisualPart
	EggModel:ScaleTo(EggModel:GetScale() * CarryScale)

	const Bounds: CFrame, Size: Vector3 = EggModel:GetBoundingBox()
	const BottomOffset = EggModel:GetPivot().Position.Y - (Bounds.Position.Y - Size.Y / 2)
	const BottomY = (if Head then Head.Position.Y else Root.Position.Y + 2) + 0.7
	EggModel:PivotTo(CFrame.new(Root.Position.X, BottomY + BottomOffset, Root.Position.Z) * EggModel:GetPivot().Rotation)

	for _, Descendant: Instance in ipairs(EggModel:GetDescendants()) do
		if not Descendant:IsA("BasePart") then
			continue
		end
		Descendant.Anchored, Descendant.Massless = false, true
		Descendant.CanCollide, Descendant.CanTouch, Descendant.CanQuery = false, false, false
		const Weld = Instance.new("WeldConstraint")
		Weld.Name, Weld.Part0, Weld.Part1, Weld.Parent = "EggCarryWeld", Root, Descendant, Descendant
	end

	EggModel.Name = "CarriedEgg"
	AnimationApplier.ApplyCarryArms(Character, Root, Humanoid, Size.X, BottomY, Rig)
	EggModel.Parent = Character
end

-- ============================================================================
-- 2. CHARACTER MOTION, WATER SNAP & CELEBRATION ANIMATION
-- ============================================================================

--[=[
	Unanchors the character root, zeroes residual linear/angular velocity, and restores automatic network ownership.
	@param Character Model -- Target character model.
]=]
function AnimationApplier.ReleaseCharacterMotion(Character: Model)
	const Humanoid = Character:FindFirstChildOfClass("Humanoid")
	if Humanoid then
		Humanoid.Jump = false
	end
	const Root = Character:FindFirstChild("HumanoidRootPart")
	if Root and Root:IsA("BasePart") and Root:IsDescendantOf(Workspace) then
		Root.Anchored = false
		Root.AssemblyLinearVelocity, Root.AssemblyAngularVelocity = Vector3.zero, Vector3.zero
		Root:SetNetworkOwnershipAuto()
	end
end

--[=[
	Snaps a walking character onto the water surface elevation and switches their Humanoid to Running.
	@param Character Model -- Walking character model.
	@param Root BasePart -- Character HumanoidRootPart.
	@param Humanoid Humanoid -- Character Humanoid.
	@param SurfaceY number -- Water surface world Y coordinate.
]=]
function AnimationApplier.SnapToWaterSurface(Character: Model, Root: BasePart, Humanoid: Humanoid, SurfaceY: number)
	const Forward = Vector3.new(Root.CFrame.LookVector.X, 0, Root.CFrame.LookVector.Z)
	const StandPos = Vector3.new(
		Root.Position.X,
		SurfaceY + LandingGround.standHeight(Character, Root, Humanoid),
		Root.Position.Z
	)
	const LookDir = if Forward.Magnitude > 0.001 then Forward.Unit else Vector3.zAxis
	Root.CFrame = CFrame.lookAt(StandPos, StandPos + LookDir)
	Root.AssemblyLinearVelocity = Vector3.new(Root.AssemblyLinearVelocity.X, 0, Root.AssemblyLinearVelocity.Z)
	Root.AssemblyAngularVelocity = Vector3.zero
	Humanoid:ChangeState(Enum.HumanoidStateType.Running)
end

--[=[
	Commands the walking character's Humanoid to move toward `Target`.
	@param Humanoid Humanoid -- Character Humanoid.
	@param Target Vector3 -- World destination position.
]=]
function AnimationApplier.StepWalk(Humanoid: Humanoid, Target: Vector3)
	Humanoid:MoveTo(Target)
end

--[=[
	Triggers a single step-up jump impulse on `Humanoid`.
	@param Humanoid Humanoid -- Character Humanoid.
]=]
function AnimationApplier.TriggerJump(Humanoid: Humanoid)
	Humanoid.Jump = true
	Humanoid:ChangeState(Enum.HumanoidStateType.Jumping)
end

--[=[
	Loads and plays the character's cheer animation track at Action priority.
	@param Character Model -- Celebrating character model.
	@param Humanoid Humanoid -- Character Humanoid.
	@param Looped boolean -- Whether the track should loop.
	@return AnimationTrack? -- Playing cheer track, or nil if unavailable.
]=]
function AnimationApplier.PlayCheerAnimation(Character: Model, Humanoid: Humanoid, Looped: boolean): AnimationTrack?
	const Animate = Character:FindFirstChild("Animate")
	const CheerFolder = if Animate then Animate:FindFirstChild("cheer") else nil
	const CheerAnim = if CheerFolder then CheerFolder:FindFirstChildOfClass("Animation") else nil
	const Animator = Humanoid:FindFirstChildOfClass("Animator")
	if not CheerAnim or not Animator then
		return nil
	end
	const Ok: boolean, LoadedTrack: any = pcall(Animator.LoadAnimation, Animator, CheerAnim)
	if not Ok then
		return nil
	end
	const Track = LoadedTrack :: AnimationTrack
	Track.Priority, Track.Looped = Enum.AnimationPriority.Action, Looped
	Track:Play(0.1)
	return Track
end

return table.freeze(AnimationApplier)
