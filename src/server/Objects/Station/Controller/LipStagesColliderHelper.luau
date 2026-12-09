--!strict
--!native
--!optimize 2

-- Static References --
const CoreFolder = script.Parent.Parent:WaitForChild("Core") :: Folder

-- Libraries --
const LipMath = require(CoreFolder:WaitForChild("LipMath"))

-- Configs --
const LIP_PART_NAME = "lip"
const SWAPPING_CHILD_PREFIX = "__RampStagesSwapping_"
const LENGTH_MAX_GAIN = 0.5
const MAX_TIP_LIFT = 16

export type ColliderShape = { name: string, localCF: CFrame, size: Vector3 }
export type LipShape = {
	size: LipMath.Point,
	position: LipMath.Point,
	rotation: CFrame,
	colliders: { ColliderShape }?,
}
export type HeightLipState = {
	part: BasePart,
	baseSize: Vector3,
	offset: number,
	morphing: boolean,
	restoreCollision: (() -> ())?,
}

type StageReleaseCalibration = { baseZ: number, F: number, U: number, off5: number, off11: number }
type ColliderWorkItem = { part: BasePart, rec: ColliderShape, c1: Vector3, c2: Vector3 }

-- Tables --
const StageReleaseTable = {
	{ baseZ = 42.69, F = 115.3, U = 130.4, off5 = 7.00, off11 = 4.10 },
	{ baseZ = 41.56, F = 99.1, U = 142.4, off5 = 6.90, off11 = 6.40 },
	{ baseZ = 118.92, F = 214.9, U = 337.9, off5 = 1.50, off11 = 1.30 },
	{ baseZ = 202.13, F = 297.3, U = 472.5, off5 = 0.00, off11 = 0.00 },
} :: { StageReleaseCalibration }

const LipStagesColliderHelper = { LIP_PART_NAME = LIP_PART_NAME }

-- Functions --
-- ============================================================================
-- 1. LIP DISCOVERY, AUTHORED SNAPSHOT & COLLIDER EXIT-RAY SCALING
-- ============================================================================

const function IsHeldSwapChild(Descendant: Instance, RootInstance: Instance): boolean
	local TopChild: Instance? = Descendant
	while TopChild and TopChild.Parent ~= RootInstance do
		TopChild = TopChild.Parent
	end
	return TopChild ~= nil
		and TopChild.Parent == RootInstance
		and string.sub(TopChild.Name, 1, #SWAPPING_CHILD_PREFIX) == SWAPPING_CHILD_PREFIX
end

--[=[
	Finds the active `lip` BasePart under a ramp or stage clone, skipping outgoing swap-hold children.
	@param RootInstance Instance -- Ramp or clone hierarchy to search.
	@return BasePart? -- Active lip BasePart or nil.
]=]
function LipStagesColliderHelper.findLip(RootInstance: Instance): BasePart?
	for _, Descendant: Instance in ipairs(RootInstance:GetDescendants()) do
		if Descendant.Name == LIP_PART_NAME and Descendant:IsA("BasePart") and not IsHeldSwapChild(Descendant, RootInstance) then
			return Descendant
		end
	end
	return nil
end

--[=[
	Captures the authored rung-0 lip dimensions, transform, and local collider slab shapes.
	@param LipPart BasePart -- Authored lip part to snapshot.
	@return LipShape -- Immutable baseline lip geometry record.
]=]
function LipStagesColliderHelper.snapshotShape(LipPart: BasePart): LipShape
	const LipPos = LipPart.Position
	local SavedColliders: { ColliderShape }? = nil
	const CollidersFolder = LipPart:FindFirstChild("Colliders")
	if CollidersFolder then
		const Records = {} :: { ColliderShape }
		SavedColliders = Records
		for _, ChildPart: Instance in ipairs(CollidersFolder:GetChildren()) do
			if ChildPart:IsA("BasePart") then
				table.insert(Records, {
					name = ChildPart.Name,
					localCF = LipPart.CFrame:ToObjectSpace(ChildPart.CFrame),
					size = ChildPart.Size,
				})
			end
		end
	end
	return {
		size = { x = LipPart.Size.X, y = LipPart.Size.Y, z = LipPart.Size.Z },
		position = { x = LipPos.X, y = LipPos.Y, z = LipPos.Z },
		rotation = LipPart.CFrame - LipPos,
		colliders = SavedColliders,
	}
end

const function ChordTargetFor(BaseZ: number, CurrentZ: number, HorizontalRun: number, VerticalRise: number): number?
	local Calibration: StageReleaseCalibration? = nil
	for _, Candidate: StageReleaseCalibration in ipairs(StageReleaseTable) do
		if math.abs(BaseZ - Candidate.baseZ) < 0.01 then
			Calibration = Candidate
			break
		end
	end
	if not Calibration or HorizontalRun <= 1e-6 then
		return nil
	end

	const EffectiveRung = math.clamp((CurrentZ - BaseZ) / 6, 0, 11)
	const StretchScale = CurrentZ / BaseZ
	const NaturalZeroDeg = math.deg(math.atan2(VerticalRise, HorizontalRun / StretchScale))
	const ZeroOffsetDeg = NaturalZeroDeg - math.deg(math.atan2(Calibration.U, Calibration.F))
	const LagOffsetDeg = if EffectiveRung <= 5
		then ZeroOffsetDeg + (Calibration.off5 - ZeroOffsetDeg) * EffectiveRung / 5
		else Calibration.off5 + (Calibration.off11 - Calibration.off5) * (EffectiveRung - 5) / 6

	const ForwardGoal = Calibration.F * (1 + LENGTH_MAX_GAIN * EffectiveRung / 11)
	return math.deg(math.atan2(Calibration.U, ForwardGoal)) + LagOffsetDeg
end

const function LiftProfile(Fraction: number): number
	if Fraction <= 0.5 then
		return 0
	end
	const Normalized = (Fraction - 0.5) / 0.5
	return Normalized * Normalized
end

--[=[
	Stretches lip collider slabs to match `CurrentZ` while applying exit-ray hold lift to preserve takeoff angle.
	@param LipPart BasePart -- Target lip BasePart.
	@param BaseShape LipShape -- Authored rung-0 lip shape snapshot.
	@param CurrentZ number -- Active lip Z length in studs.
	@param TipOnly boolean? -- When true, updates only the distal tip slab during suspended animations.
]=]
function LipStagesColliderHelper.scaleColliders(
	LipPart: BasePart,
	BaseShape: LipShape,
	CurrentZ: number,
	TipOnly: boolean?
)
	const CollidersFolder = if BaseShape.colliders then LipPart:FindFirstChild("Colliders") else nil
	if not BaseShape.colliders or not CollidersFolder then
		return
	end

	const ScaleZ = CurrentZ / BaseShape.size.z
	const WorkItems = {} :: { ColliderWorkItem }
	local MinZ, MaxZ, TipTopY = math.huge, -math.huge, -math.huge
	local TipItem: ColliderWorkItem? = nil

	for _, Record: ColliderShape in ipairs(BaseShape.colliders) do
		const SlabPart = CollidersFolder:FindFirstChild(Record.name)
		if not SlabPart or not SlabPart:IsA("BasePart") then
			continue
		end
		const RawCorner1 = Record.localCF * Vector3.new(0, Record.size.Y * 0.5, -Record.size.Z * 0.5)
		const RawCorner2 = Record.localCF * Vector3.new(0, Record.size.Y * 0.5, Record.size.Z * 0.5)
		const Corner1 = Vector3.new(RawCorner1.X, RawCorner1.Y, RawCorner1.Z * ScaleZ)
		const Corner2 = Vector3.new(RawCorner2.X, RawCorner2.Y, RawCorner2.Z * ScaleZ)
		const Item: ColliderWorkItem = { part = SlabPart, rec = Record, c1 = Corner1, c2 = Corner2 }
		table.insert(WorkItems, Item)
		MinZ = math.min(MinZ, Corner1.Z, Corner2.Z)
		MaxZ = math.max(MaxZ, Corner1.Z, Corner2.Z)

		const WorldTopY = math.max((LipPart.CFrame * Corner1).Y, (LipPart.CFrame * Corner2).Y)
		if WorldTopY > TipTopY then
			TipTopY, TipItem = WorldTopY, Item
		end
	end
	if not TipItem then
		return
	end

	const UpInLipSpace = LipPart.CFrame:VectorToObjectSpace(Vector3.yAxis)
	const WorldChord = LipPart.CFrame:VectorToWorldSpace(TipItem.c2 - TipItem.c1)
	const HorizontalRun = Vector3.new(WorldChord.X, 0, WorldChord.Z).Magnitude
	const TargetAngleDeg = ChordTargetFor(BaseShape.size.z, CurrentZ, HorizontalRun, WorldChord.Y)
	const SpanZ = MaxZ - MinZ

	local MaxLiftStuds = 0
	if TargetAngleDeg ~= nil and HorizontalRun > 1e-6 then
		const NaturalAngleDeg = math.deg(math.atan2(WorldChord.Y, HorizontalRun))
		if TargetAngleDeg > NaturalAngleDeg then
			const TipStartFrac = if SpanZ > 1e-6 then (TipItem.c1.Z - MinZ) / SpanZ else 1
			const ProfileDiff = LiftProfile(1) - LiftProfile(TipStartFrac)
			if ProfileDiff > 1e-6 then
				const TanDelta = math.tan(math.rad(TargetAngleDeg)) - math.tan(math.rad(NaturalAngleDeg))
				MaxLiftStuds = HorizontalRun * TanDelta / ProfileDiff
				if MaxLiftStuds > MAX_TIP_LIFT then
					warn(`[LipStages] tip lift capped at {MAX_TIP_LIFT}`)
					MaxLiftStuds = MAX_TIP_LIFT
				end
			end
		end
	end

	for _, Item: ColliderWorkItem in ipairs(WorkItems) do
		if TipOnly and Item ~= TipItem then
			continue
		end
		const LiftedC1 = if MaxLiftStuds == 0 or SpanZ <= 1e-6
			then Item.c1
			else Item.c1 + UpInLipSpace * (MaxLiftStuds * LiftProfile((Item.c1.Z - MinZ) / SpanZ))
		const LiftedC2 = if MaxLiftStuds == 0 or SpanZ <= 1e-6
			then Item.c2
			else Item.c2 + UpInLipSpace * (MaxLiftStuds * LiftProfile((Item.c2.Z - MinZ) / SpanZ))

		const Chord = LiftedC2 - LiftedC1
		const BackAxis = Chord.Unit
		const RightAxis = (Item.rec.localCF.RightVector - BackAxis * Item.rec.localCF.RightVector:Dot(BackAxis)).Unit
		const UpAxis = BackAxis:Cross(RightAxis).Unit
		const SlabCenter = (LiftedC1 + LiftedC2) * 0.5 - UpAxis * (Item.rec.size.Y * 0.5)

		Item.part.CFrame = LipPart.CFrame * CFrame.fromMatrix(SlabCenter, RightAxis, UpAxis, BackAxis)
		Item.part.Size = Vector3.new(Item.rec.size.X, Item.rec.size.Y, Chord.Magnitude)
		if Item.part.CFrame.UpVector.Y < 0.1 then
			warn(`[LipStages] {Item.rec.name} rebuilt upside down`)
		end
	end
end

--[=[
	Temporarily disables collision/query/touch on all lip collider slabs and returns an idempotent restore closure.
	@param LipPart BasePart -- Lip part owning a `Colliders` folder.
	@return () -> () -- Restoration callback.
]=]
function LipStagesColliderHelper.suspendColliders(LipPart: BasePart): () -> ()
	type SavedFlags = { part: BasePart, collide: boolean, query: boolean, touch: boolean }
	const SavedStates = {} :: { SavedFlags }
	const CollidersFolder = LipPart:FindFirstChild("Colliders")
	if CollidersFolder then
		for _, SlabPart: Instance in ipairs(CollidersFolder:GetChildren()) do
			if SlabPart:IsA("BasePart") then
				table.insert(SavedStates, {
					part = SlabPart,
					collide = SlabPart.CanCollide,
					query = SlabPart.CanQuery,
					touch = SlabPart.CanTouch,
				})
				SlabPart.CanCollide, SlabPart.CanQuery, SlabPart.CanTouch = false, false, false
			end
		end
	end
	return function()
		for _, State: SavedFlags in ipairs(SavedStates) do
			if State.part.Parent then
				State.part.CanCollide, State.part.CanQuery, State.part.CanTouch = State.collide, State.query, State.touch
			end
		end
		table.clear(SavedStates)
	end
end

--[=[
	Writes exact rung-adjusted size, CFrame, and collider geometry onto a lip part without spring animation.
	@param LipPart BasePart -- Target lip BasePart.
	@param BaseShape LipShape -- Authored rung-0 lip shape snapshot.
	@param Rung number -- Zero-based lip upgrade rung (`0..11`).
]=]
function LipStagesColliderHelper.applyAbsolute(LipPart: BasePart, BaseShape: LipShape, Rung: number)
	const TargetSize: LipMath.Point, TargetPos: LipMath.Point = LipMath.target(BaseShape.size, BaseShape.position, Rung)
	LipPart.Size = Vector3.new(TargetSize.x, TargetSize.y, TargetSize.z)
	LipPart.CFrame = CFrame.new(Vector3.new(TargetPos.x, TargetPos.y, TargetPos.z)) * BaseShape.rotation
	LipStagesColliderHelper.scaleColliders(LipPart, BaseShape, TargetSize.z, false)
end

return table.freeze(LipStagesColliderHelper)
