--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const ServerStorage = game:GetService("ServerStorage") :: ServerStorage

-- Static References --
const PackagesFolder = ReplicatedStorage:WaitForChild("Packages") :: Folder

-- Libraries --
const Ripple = require(PackagesFolder:WaitForChild("Ripple"))

-- Configs --
export type Ring = {
	id: string,
	frame: CFrame,
	size: Vector3,
	rolls: number,
}

export type Visual = {
	model: Model,
	yellow: BasePart,
	pivotOffset: CFrame,
	target: CFrame,
	riseDistance: number,
	spring: typeof(Ripple.createSpring(0))?,
}

export type Entry = {
	count: number,
	folder: Folder?,
	frame: CFrame?,
	smoothing: boolean,
	dirty: boolean,
	rings: { [number]: Visual },
	rising: boolean,
}

-- Tables --
const RampExitRingsGeometryHelper = {}

-- Functions --
-- ============================================================================
-- 1. LIP EXIT FRAME & RING VISUAL CLONING
-- ============================================================================

--[=[
	Computes the world-space exit tangent CFrame at the highest distal collider tip of a ramp's lip.
	@param RampInstance Instance -- Mega-ramp instance containing generated lip colliders.
	@return CFrame? -- Outgoing lip tip frame (`RightVector = tangent`, `UpVector = normal`), or nil.
]=]
function RampExitRingsGeometryHelper.exitFrame(RampInstance: Instance): CFrame?
	const GeneratedFolder = RampInstance:FindFirstChild("Generated")
	const LipPart = if GeneratedFolder then GeneratedFolder:FindFirstChild("lip", true) else nil
	if not LipPart or not LipPart:IsA("BasePart") then
		return nil
	end
	const CollidersFolder = LipPart:FindFirstChild("Colliders")
	if not CollidersFolder then
		return nil
	end

	local FurthestLocalZ = -math.huge
	for _, Slab: Instance in ipairs(CollidersFolder:GetChildren()) do
		if not Slab:IsA("BasePart") then
			continue
		end
		for _, SignZ: number in ipairs({ -1, 1 }) do
			const WorldEndpoint = Slab.CFrame:PointToWorldSpace(
				Vector3.new(0, Slab.Size.Y * 0.5, SignZ * Slab.Size.Z * 0.5)
			)
			FurthestLocalZ = math.max(FurthestLocalZ, LipPart.CFrame:PointToObjectSpace(WorldEndpoint).Z)
		end
	end

	local TipPos: Vector3? = nil
	local TipTangent: Vector3? = nil
	local TipUp: Vector3? = nil
	for _, Slab: Instance in ipairs(CollidersFolder:GetChildren()) do
		if not Slab:IsA("BasePart") then
			continue
		end
		for _, SignZ: number in ipairs({ -1, 1 }) do
			const WorldEndpoint = Slab.CFrame:PointToWorldSpace(
				Vector3.new(0, Slab.Size.Y * 0.5, SignZ * Slab.Size.Z * 0.5)
			)
			const LocalZ = LipPart.CFrame:PointToObjectSpace(WorldEndpoint).Z
			if LocalZ >= FurthestLocalZ - 0.01 and (not TipPos or WorldEndpoint.Y > TipPos.Y) then
				TipPos = WorldEndpoint
				TipTangent = Slab.CFrame:VectorToWorldSpace(Vector3.new(0, 0, SignZ))
				TipUp = Slab.CFrame.UpVector
			end
		end
	end

	if TipPos and TipTangent and TipUp then
		return CFrame.fromMatrix(TipPos, TipTangent, TipUp, TipTangent:Cross(TipUp))
	end
	return nil
end

--[=[
	Clones, scales, buries, and spring-initializes an exit ring visual model from `ServerStorage.Rings.ring`.
	@param RingIndex number -- Exit ring index (`1..3`).
	@param TargetFrame CFrame -- World-space target frame for the ring's `YellowBase`.
	@param GroundY number -- World-Y floor elevation of the ramp deck base.
	@return Visual -- Initialized ring visual state with active rise spring.
]=]
function RampExitRingsGeometryHelper.cloneRing(RingIndex: number, TargetFrame: CFrame, GroundY: number): Visual
	const RingsStorage = ServerStorage:WaitForChild("Rings") :: Folder
	const RingTemplate = RingsStorage:WaitForChild("ring") :: Model
	const RingModel = RingTemplate:Clone()
	RingModel.Name = `ExitRing{RingIndex}`

	for _, Descendant: Instance in ipairs(RingModel:GetDescendants()) do
		if
			Descendant:IsA("LuaSourceContainer")
			or Descendant:IsA("Constraint")
			or Descendant:IsA("JointInstance")
		then
			Descendant:Destroy()
		elseif Descendant:IsA("BasePart") then
			Descendant.Anchored = true
			Descendant.CanCollide = false
			Descendant.CanQuery = false
			Descendant.CanTouch = false
		end
	end

	const IndexScale = if RingIndex == 2 then 0.85 else 1
	RingModel:ScaleTo(RingModel:GetScale() * 0.4 * IndexScale)

	const YellowPart = RingModel:FindFirstChild("YellowBase", true)
	assert(YellowPart and YellowPart:IsA("BasePart"), "Ramp ring needs the authored YellowBase")
	const PivotOffset = YellowPart.CFrame:ToObjectSpace(RingModel:GetPivot())
	RingModel:PivotTo(TargetFrame * PivotOffset)

	const BoundsFrame: CFrame, BoundsSize: Vector3 = RingModel:GetBoundingBox()
	const HalfHeight = (
		math.abs(BoundsFrame.RightVector.Y) * BoundsSize.X
		+ math.abs(BoundsFrame.UpVector.Y) * BoundsSize.Y
		+ math.abs(BoundsFrame.LookVector.Y) * BoundsSize.Z
	) * 0.5
	const RiseDistance = math.max(6, BoundsFrame.Position.Y + HalfHeight - GroundY + 2)
	RingModel:PivotTo((TargetFrame + Vector3.new(0, -RiseDistance, 0)) * PivotOffset)

	const RiseSpring = Ripple.createSpring(0, { dampingRatio = 0.6, frequency = 1.5 })
	RiseSpring:setGoal(1)

	return {
		model = RingModel,
		yellow = YellowPart,
		pivotOffset = PivotOffset,
		target = TargetFrame,
		riseDistance = RiseDistance,
		spring = RiseSpring,
	}
end

--[=[
	Destroys all active springs and visual folder instances belonging to a ramp exit-ring entry.
	@param TargetEntry Entry -- Exit ring state record to clear.
]=]
function RampExitRingsGeometryHelper.clearEntry(TargetEntry: Entry)
	for _, RingVisual: Visual in pairs(TargetEntry.rings) do
		if RingVisual.spring then
			RingVisual.spring:destroy()
		end
	end
	table.clear(TargetEntry.rings)
	if TargetEntry.folder then
		TargetEntry.folder:Destroy()
		TargetEntry.folder = nil
	end
	TargetEntry.rising = false
end

return table.freeze(RampExitRingsGeometryHelper)
