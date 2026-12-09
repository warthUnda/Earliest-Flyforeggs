--!strict
--!native
--!optimize 2

-- Configs --
export type Link = {
	original: WeldConstraint,
	display: Weld,
}

export type Body = {
	original: Motor6D | AnimationConstraint,
	display: Weld,
	enabled: boolean,
}

export type State = {
	root: BasePart,
	sled: BasePart,
	position: Vector3,
	velocity: Vector3,
	observed: Vector3,
	offset: Vector3,
	links: { Link },
	pending: { [WeldConstraint]: { RBXScriptConnection } },
	pivot: BasePart,
	shift: Weld,
	body: Body?,
	added: RBXScriptConnection,
}

-- Tables --
const SlidePresentationHelper = {}

-- Functions --
-- ============================================================================
-- 1. JOINT & DISPLAY PIVOT MANAGEMENT
-- ============================================================================

--[=[
	Toggles Enabled on either a Motor6D or an AnimationConstraint.
	@param Joint Motor6D | AnimationConstraint -- Avatar root joint.
	@param Enabled boolean -- Desired enabled state.
]=]
function SlidePresentationHelper.SetJointEnabled(Joint: Motor6D | AnimationConstraint, Enabled: boolean)
	if Joint:IsA("Motor6D") then
		Joint.Enabled = Enabled
		return
	end
	Joint.Enabled = Enabled
end

--[=[
	Creates a client-side render pivot and display welds to smooth server-owned sled motion.
	@param Root BasePart -- Rider HumanoidRootPart.
	@param Sled BasePart -- Server-owned physical sled root.
	@return State -- Initialized slide display state.
]=]
function SlidePresentationHelper.Begin(Root: BasePart, Sled: BasePart): State
	const Links = {} :: { Link }
	const Pending = {} :: { [WeldConstraint]: { RBXScriptConnection } }
	local BodyLink: Body? = nil

	const Pivot = Instance.new("Part")
	Pivot.Name = "SlideDisplayPivot"
	Pivot.Size = Vector3.one * 0.05
	Pivot.Transparency = 1
	Pivot.CanCollide = false
	Pivot.CanTouch = false
	Pivot.CanQuery = false
	Pivot.Massless = true
	Pivot.RootPriority = -127
	Pivot.EnableFluidForces = false
	Pivot.CFrame = Sled.CFrame

	const Shift = Instance.new("Weld")
	Shift.Part0 = Sled
	Shift.Part1 = Pivot
	Shift.Parent = Pivot
	Pivot.Parent = Sled

	const function MountBody(Joint: Motor6D | AnimationConstraint, LimbPart: BasePart, C0: CFrame, C1: CFrame)
		const Pose = Joint:GetAttribute("PilotPoseTransform")
		const Transform = if typeof(Pose) == "CFrame" then Pose else Joint.Transform
		const Display = Instance.new("Weld")
		Display.Name = "SlideRiderDisplayWeld"
		Display.Part0 = Pivot
		Display.Part1 = LimbPart
		Display.C0 = Sled.CFrame:ToObjectSpace(Root.CFrame * C0 * Transform * C1:Inverse())
		const WasEnabled = Joint.Enabled
		SlidePresentationHelper.SetJointEnabled(Joint, false)
		Display.Parent = LimbPart
		BodyLink = {
			original = Joint,
			display = Display,
			enabled = WasEnabled,
		}
	end

	local AddDescendant: (Target: Instance) -> ()
	AddDescendant = function(Target: Instance)
		if not Pivot.Parent or not Target.Parent then
			return
		end
		if Target:IsA("WeldConstraint") and Target.Name == "SledVisualWeld" then
			if not Target.Part0 or not Target.Part1 then
				if not Pending[Target] then
					const function Retry()
						AddDescendant(Target)
					end
					Pending[Target] = {
						Target:GetPropertyChangedSignal("Part0"):Connect(Retry),
						Target:GetPropertyChangedSignal("Part1"):Connect(Retry),
					}
				end
				return
			end
			const PendingConnections = Pending[Target]
			if PendingConnections then
				for _, Connection: RBXScriptConnection in PendingConnections do
					Connection:Disconnect()
				end
				Pending[Target] = nil
			end
			if Target.Enabled and Target.Part0 == Sled and Target.Part1 then
				const VisualPart = Target.Part1
				const Display = Instance.new("Weld")
				Display.Name = "SlideDisplayWeld"
				Display.Part0 = Pivot
				Display.Part1 = VisualPart
				Display.C0 = Sled.CFrame:ToObjectSpace(VisualPart.CFrame)
				Target.Enabled = false
				Display.Parent = Target.Parent
				table.insert(Links, { original = Target, display = Display })
			end
			return
		end

		if Target:IsA("Motor6D") and Target.Part0 == Root and Target.Part1 then
			const PartName = Target.Part1.Name
			if PartName == "Torso" or PartName == "LowerTorso" then
				MountBody(Target, Target.Part1, Target.C0, Target.C1)
			end
			return
		end

		if Target:IsA("AnimationConstraint") then
			const Att0 = Target.Attachment0
			const Att1 = Target.Attachment1
			const LimbParent = if Att1 then Att1.Parent else nil
			if not Att0 or not Att1 or Att0.Parent ~= Root or not LimbParent or not LimbParent:IsA("BasePart") then
				return
			end
			if LimbParent.Name == "Torso" or LimbParent.Name == "LowerTorso" then
				MountBody(Target, LimbParent, Att0.CFrame, Att1.CFrame)
			end
		end
	end

	for _, Descendant: Instance in Sled:GetDescendants() do
		AddDescendant(Descendant)
	end
	const CharacterParent = Root.Parent
	if CharacterParent then
		for _, Descendant: Instance in CharacterParent:GetDescendants() do
			AddDescendant(Descendant)
		end
	end

	return {
		root = Root,
		sled = Sled,
		position = Sled.Position,
		velocity = Sled.AssemblyLinearVelocity,
		observed = Sled.Position,
		offset = Vector3.zero,
		links = Links,
		pending = Pending,
		pivot = Pivot,
		shift = Shift,
		body = BodyLink,
		added = Sled.DescendantAdded:Connect(AddDescendant),
	}
end

return SlidePresentationHelper
