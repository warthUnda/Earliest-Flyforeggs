--!strict
--!native
--!optimize 2

-- Services --
const Workspace = game:GetService("Workspace") :: Workspace

-- Libraries --
const RideGeometryHelper = require(script.Parent:WaitForChild("RideGeometryHelper"))

-- Configs --
const RUNNER_CLEARANCE = 4
const CONTACT_REACH = 12
const PROBE_LEAD = 6
const SLIDE_DOWNFORCE = 0.75

export type RailParamsBundle = {
	contactParams: RaycastParams,
	clearanceParams: RaycastParams,
	clearanceOverlap: OverlapParams,
	clearanceProbe: RaycastParams,
}

export type RailRig = {
	attachment: Attachment,
	align: AlignOrientation,
	downforceAnchor: Attachment?,
	downforce: VectorForce?,
	releasePlane: () -> (),
	destroyDownforce: () -> (),
}

-- Tables --
const RideContactHelper = {
	RUNNER_CLEARANCE = RUNNER_CLEARANCE,
	CONTACT_REACH = CONTACT_REACH,
	PROBE_LEAD = PROBE_LEAD,
	SLIDE_DOWNFORCE = SLIDE_DOWNFORCE,
}

-- Functions --
-- ============================================================================
-- 1. RAIL ALIGNMENT CONSTRAINTS, RAYCAST FILTERS & RUNNER CONTACT PROBES
-- ============================================================================

--[=[
	Builds contact, clearance, overlap, and single-candidate Blockcast filter parameters for a slide run.
	@param SledPart BasePart -- Active physics sled part.
	@param RampModel Model -- Active mega-ramp model.
	@param SpeedScale number -- Equipped sled speed scale multiplier.
	@return RailParamsBundle -- Configured query parameters bundle.
]=]
function RideContactHelper.buildParamsBundle(
	SledPart: BasePart,
	RampModel: Model,
	SpeedScale: number
): RailParamsBundle
	const GeneratedFolder = RampModel:FindFirstChild("Generated")
	const BaseParams = RideGeometryHelper.groundParams({ SledPart })
	local ContactParams = BaseParams

	if SpeedScale ~= 1 and GeneratedFolder then
		ContactParams = RideGeometryHelper.groundParams({})
		ContactParams.FilterType = Enum.RaycastFilterType.Include
		const Surfaces = { GeneratedFolder } :: { Instance }
		const StartPlatform = RampModel:FindFirstChild(RideGeometryHelper.START_PLATFORM_NAME)
		if StartPlatform then
			table.insert(Surfaces, StartPlatform)
		end
		ContactParams.FilterDescendantsInstances = Surfaces
		if SpeedScale > 1 then
			ContactParams.RespectCanCollide = true
		end
	end

	local ClearanceParams = ContactParams
	if SpeedScale > 1 then
		ClearanceParams = RideGeometryHelper.groundParams({})
		ClearanceParams.FilterType = Enum.RaycastFilterType.Include
		const Surfaces = table.clone(ContactParams.FilterDescendantsInstances)
		table.insert(Surfaces, Workspace.Terrain)
		ClearanceParams.FilterDescendantsInstances = Surfaces
		ClearanceParams.RespectCanCollide = true
	end

	const ClearanceOverlap = OverlapParams.new()
	ClearanceOverlap.FilterType = ClearanceParams.FilterType
	ClearanceOverlap.FilterDescendantsInstances = ClearanceParams.FilterDescendantsInstances
	ClearanceOverlap.CollisionGroup = ClearanceParams.CollisionGroup
	ClearanceOverlap.RespectCanCollide = ClearanceParams.RespectCanCollide

	const ClearanceProbe = RaycastParams.new()
	ClearanceProbe.FilterType = Enum.RaycastFilterType.Include
	ClearanceProbe.CollisionGroup = ClearanceParams.CollisionGroup
	ClearanceProbe.RespectCanCollide = ClearanceParams.RespectCanCollide
	ClearanceProbe.IgnoreWater = ClearanceParams.IgnoreWater

	return {
		contactParams = ContactParams,
		clearanceParams = ClearanceParams,
		clearanceOverlap = ClearanceOverlap,
		clearanceProbe = ClearanceProbe,
	}
end

--[=[
	Creates the sled's `AlignOrientation`, optional `PlaneConstraint`, and optional `SlideDownforce` `VectorForce`.
	@param RideScript Instance -- Authoritative `Ride` ModuleScript for tuning attribute overrides.
	@param RampModel Model -- Active mega-ramp model.
	@param SledPart BasePart -- Active physics sled part.
	@param RunDirection Vector3 -- Horizontal unit slide heading.
	@param SpeedScale number -- Equipped sled speed scale multiplier.
	@param EnergyScale number -- `SpeedScale ^ 2`.
	@param DownforceGain number -- Effective `SlideDownforce` multiplier.
	@return RailRig -- Created rail constraints and cleanup closures.
]=]
function RideContactHelper.createRailRig(
	RideScript: Instance,
	RampModel: Model,
	SledPart: BasePart,
	RunDirection: Vector3,
	SpeedScale: number,
	EnergyScale: number,
	DownforceGain: number
): RailRig
	const RailAttachment = Instance.new("Attachment")
	RailAttachment.Parent = SledPart

	const Align = Instance.new("AlignOrientation")
	Align.Mode = Enum.OrientationAlignmentMode.OneAttachment
	Align.Attachment0 = RailAttachment
	Align.RigidityEnabled = false
	Align.Responsiveness = 200
	Align.MaxTorque = 5000

	if RideScript:GetAttribute("RailRigid") == true then
		Align.RigidityEnabled = true
	end
	const TorqueOverride = RideScript:GetAttribute("RailMaxTorque")
	if type(TorqueOverride) == "number" then
		Align.MaxTorque = TorqueOverride
	end
	const RespOverride = RideScript:GetAttribute("RailResponsiveness")
	if type(RespOverride) == "number" then
		Align.Responsiveness = RespOverride
	end

	if SpeedScale ~= 1 then
		Align.RigidityEnabled = false
		Align.MaxTorque *= EnergyScale
	end
	Align.Responsiveness = math.clamp(Align.Responsiveness * SpeedScale, 5, 200)
	Align.Enabled = false
	Align.Parent = RailAttachment

	local SlidePlane: PlaneConstraint? = nil
	local PlaneAnchor: Attachment? = nil
	if SpeedScale ~= 1 then
		const StartPlatform = RampModel:FindFirstChild(RideGeometryHelper.START_PLATFORM_NAME)
		if StartPlatform and StartPlatform:IsA("BasePart") then
			const Anchor = Instance.new("Attachment")
			Anchor.Name = "SlidePlaneAnchor"
			Anchor.Parent = StartPlatform
			Anchor.WorldPosition = SledPart.AssemblyCenterOfMass
			Anchor.WorldAxis = RunDirection:Cross(Vector3.yAxis)
			RailAttachment.Position = SledPart.CFrame:PointToObjectSpace(SledPart.AssemblyCenterOfMass)

			const Constraint = Instance.new("PlaneConstraint")
			Constraint.Name = "SlidePlane"
			Constraint.Attachment0 = Anchor
			Constraint.Attachment1 = RailAttachment
			Constraint.Parent = SledPart
			SlidePlane = Constraint
			PlaneAnchor = Anchor
		end
	end

	const function ReleasePlane()
		if SlidePlane then
			SlidePlane:Destroy()
			SlidePlane = nil
		end
		if PlaneAnchor then
			PlaneAnchor:Destroy()
			PlaneAnchor = nil
		end
	end

	local DownforceAnchor: Attachment? = nil
	local DownforceVector: VectorForce? = nil
	if SpeedScale <= 1 and (DownforceGain > 0 or SpeedScale ~= 1) then
		const Anchor = Instance.new("Attachment")
		Anchor.Name = "SlideDownforce"
		Anchor.Parent = SledPart

		const Force = Instance.new("VectorForce")
		Force.RelativeTo = Enum.ActuatorRelativeTo.World
		Force.ApplyAtCenterOfMass = SpeedScale < 1
		Force.Force = Vector3.zero
		Force.Attachment0 = Anchor
		Force.Parent = Anchor
		DownforceAnchor = Anchor
		DownforceVector = Force
	end

	const Rig: RailRig = {
		attachment = RailAttachment,
		align = Align,
		downforceAnchor = DownforceAnchor,
		downforce = DownforceVector,
		releasePlane = ReleasePlane,
		destroyDownforce = function() end,
	}
	Rig.destroyDownforce = function()
		if Rig.downforceAnchor then
			Rig.downforceAnchor:Destroy()
			Rig.downforceAnchor = nil
		end
		Rig.downforce = nil
	end
	return Rig
end

--[=[
	Samples front, rear, and optional lead runner ground contacts to compute the sled's surface support normal.
	@param SledPart BasePart -- Active physics sled part.
	@param RunDirection Vector3 -- Horizontal unit slide heading.
	@param SpeedScale number -- Equipped sled speed scale.
	@param ProbeTopY number? -- World-Y top of `StartPlatform`.
	@param LipTipY number? -- World-Y tip of the ramp lip.
	@param ProbeLead number -- Extra lookahead lead distance in studs.
	@param ContactParams RaycastParams -- Ground raycast filter.
	@return (Vector3?, RaycastResult?, RaycastResult?) -- `(SupportNormal, FrontHit, RearHit)`.
]=]
function RideContactHelper.sampleContactNormal(
	SledPart: BasePart,
	RunDirection: Vector3,
	SpeedScale: number,
	ProbeTopY: number?,
	LipTipY: number?,
	ProbeLead: number,
	ContactParams: RaycastParams
): (Vector3?, RaycastResult?, RaycastResult?)
	const SledPos = SledPart.Position
	const HalfLen = RideGeometryHelper.halfExtentAlong(SledPart.Size, SledPart.CFrame, RunDirection)
	local Lift = RideGeometryHelper.halfExtentAlong(SledPart.Size, SledPart.CFrame, Vector3.yAxis) + RUNNER_CLEARANCE
	if SpeedScale > 1 and ProbeTopY then
		const CeilingY = math.max(ProbeTopY, LipTipY or ProbeTopY) + RUNNER_CLEARANCE
		Lift = math.max(Lift, CeilingY - SledPos.Y)
	end

	const Reach = Lift + CONTACT_REACH
	const DownVec = Vector3.new(0, -Reach, 0)
	const AboveVec = Vector3.yAxis * Lift

	local FrontHit = Workspace:Raycast(SledPos + RunDirection * HalfLen + AboveVec, DownVec, ContactParams)
	const RearHit = Workspace:Raycast(SledPos - RunDirection * HalfLen + AboveVec, DownVec, ContactParams)
	if ProbeLead > 0 and SpeedScale <= 1 then
		const LeadHit = Workspace:Raycast(
			SledPos + RunDirection * (HalfLen + ProbeLead) + AboveVec,
			DownVec,
			ContactParams
		)
		if LeadHit and FrontHit and LeadHit.Position.Y > FrontHit.Position.Y then
			FrontHit = LeadHit
		end
	end

	if not (FrontHit and RearHit) then
		return nil, FrontHit, RearHit
	end
	if SpeedScale > 1 and (FrontHit.Normal.Y <= 0 or RearHit.Normal.Y <= 0) then
		return nil, FrontHit, RearHit
	end

	const ChordVec = FrontHit.Position - RearHit.Position
	if ChordVec.Magnitude < 1e-3 then
		return nil, FrontHit, RearHit
	end
	if SpeedScale > 1 and ChordVec:Dot(RunDirection) <= 0 then
		return nil, FrontHit, RearHit
	end

	return RunDirection:Cross(Vector3.yAxis):Cross(ChordVec.Unit), FrontHit, RearHit
end

--[=[
	Computes the inverted-mesh target orientation CFrame holding the sled flat on `TargetNormal` along `RunDirection`.
	@param FallbackFrame CFrame -- Fallback CFrame when heading projection degenerates.
	@param DefaultNormal Vector3 -- Current rail normal when `TargetNormal` is omitted.
	@param RunDirection Vector3 -- Horizontal unit slide heading.
	@param SledPosition Vector3 -- Current sled position.
	@param TargetNormal Vector3? -- Optional explicit surface normal.
	@param TargetPosition Vector3? -- Optional explicit frame origin.
	@return CFrame -- Target orientation CFrame.
]=]
function RideContactHelper.goalCFrame(
	FallbackFrame: CFrame,
	DefaultNormal: Vector3,
	RunDirection: Vector3,
	SledPosition: Vector3,
	TargetNormal: Vector3?,
	TargetPosition: Vector3?
): CFrame
	const UpNormal = TargetNormal or DefaultNormal
	const ProjectedHeading = RunDirection - UpNormal * RunDirection:Dot(UpNormal)
	if ProjectedHeading.Magnitude < 1e-4 then
		return FallbackFrame
	end
	const UnitHeading = ProjectedHeading.Unit
	const InvertedUp = -UpNormal
	return CFrame.fromMatrix(
		TargetPosition or SledPosition,
		InvertedUp:Cross(UnitHeading),
		InvertedUp,
		UnitHeading
	)
end

return table.freeze(RideContactHelper)
