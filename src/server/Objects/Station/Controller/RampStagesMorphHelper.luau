--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService

-- Static References --
const PackagesFolder = ReplicatedStorage:WaitForChild("Packages") :: Folder

-- Libraries --
const Ripple = require(PackagesFolder:WaitForChild("Ripple"))
const RampStagesLadderHelper = require(script.Parent:WaitForChild("RampStagesLadderHelper"))
const LipStages = require(script.Parent:WaitForChild("LipStages"))
const Sleds = require(script.Parent:WaitForChild("Sleds"))

-- Configs --
const MORPH_DAMPING_RATIO = 0.6
const MORPH_FREQUENCY = 1.35
const MORPH_WAVE_DURATION = 0.3
const SWAP_HOLD_SECONDS = 0.15
const SWAPPING_CHILD_PREFIX = "__RampStagesSwapping_"
const COLLIDERS_PER_FRAME = 24

export type PartSnapshot = {
	cframe: CFrame,
	size: Vector3,
}

export type MorphMove = {
	part: BasePart,
	from: CFrame,
	to: CFrame,
	fromSize: Vector3,
	toSize: Vector3,
}

export type SavedCollision = {
	part: BasePart,
	collide: boolean,
	query: boolean,
	touch: boolean,
}

-- Tables --
const RampStagesMorphHelper = {}

-- Functions --
-- ============================================================================
-- 1. PART SEEDING, CHILD OVERLAP SWAP & SPRING WAVE EXECUTION
-- ============================================================================

const function SnapCardinalAxis(Axis: Vector3): Vector3
	const AbsX = math.abs(Axis.X)
	const AbsY = math.abs(Axis.Y)
	const AbsZ = math.abs(Axis.Z)
	if AbsX >= AbsY and AbsX >= AbsZ then
		return Vector3.new(math.sign(Axis.X), 0, 0)
	end
	if AbsY >= AbsZ then
		return Vector3.new(0, math.sign(Axis.Y), 0)
	end
	return Vector3.new(0, 0, math.sign(Axis.Z))
end

const function ReorientSeedTransform(FromFrame: CFrame, FromSize: Vector3, TargetFrame: CFrame): (CFrame, Vector3)
	if math.abs(FromFrame.UpVector:Dot(TargetFrame.UpVector)) >= 0.99 then
		return FromFrame, FromSize
	end
	const SeedFrame = CFrame.new(FromFrame.Position) * TargetFrame.Rotation
	const NewAxes = {
		SnapCardinalAxis(SeedFrame.RightVector),
		SnapCardinalAxis(SeedFrame.UpVector),
		SnapCardinalAxis(SeedFrame.LookVector),
	}
	const OldAxes = {
		SnapCardinalAxis(FromFrame.RightVector),
		SnapCardinalAxis(FromFrame.UpVector),
		SnapCardinalAxis(FromFrame.LookVector),
	}
	const OldComponents = { FromSize.X, FromSize.Y, FromSize.Z }
	const PermutedSize = { FromSize.X, FromSize.Y, FromSize.Z }
	for NewIdx: number, NewAxis: Vector3 in ipairs(NewAxes) do
		for OldIdx: number, OldAxis: Vector3 in ipairs(OldAxes) do
			if math.abs(NewAxis:Dot(OldAxis)) > 0.9 then
				PermutedSize[NewIdx] = OldComponents[OldIdx]
				break
			end
		end
	end
	return SeedFrame, Vector3.new(PermutedSize[1], PermutedSize[2], PermutedSize[3])
end

--[=[
	Captures world-space CFrame and Size snapshots of all BaseParts currently inside a ramp.
	@param LiveRamp Model -- Ramp model prior to surface substitution.
	@return { [string]: PartSnapshot } -- Map from relative part path to transform snapshot.
]=]
function RampStagesMorphHelper.captureOldParts(LiveRamp: Model): { [string]: PartSnapshot }
	const Snapshots = {} :: { [string]: PartSnapshot }
	for _, Descendant: Instance in ipairs(LiveRamp:GetDescendants()) do
		if Descendant:IsA("BasePart") then
			Snapshots[RampStagesLadderHelper.pathBelow(Descendant, LiveRamp)] = {
				cframe = Descendant.CFrame,
				size = Descendant.Size,
			}
		end
	end
	return Snapshots
end

--[=[
	Prepares incoming stage parts for morphing, deferring hidden collider activation and seeding initial transforms.
	@param LiveRamp Model -- Live destination ramp model.
	@param IncomingClone Model -- Aligned incoming stage clone.
	@param RetainedGenerated Instance? -- Optional retained `Generated` container on `LiveRamp`.
	@param OldParts { [string]: PartSnapshot } -- Transform snapshots captured prior to substitution.
	@return ({ MorphMove }, { SavedCollision }) -- Spring move descriptors and deferred collider states.
]=]
function RampStagesMorphHelper.collectMoves(
	LiveRamp: Model,
	IncomingClone: Model,
	RetainedGenerated: Instance?,
	OldParts: { [string]: PartSnapshot }
): ({ MorphMove }, { SavedCollision })
	const Moves = {} :: { MorphMove }
	const DeferredColliders = {} :: { SavedCollision }

	const IncomingParts = IncomingClone:GetDescendants()
	if RetainedGenerated then
		for _, Descendant: Instance in ipairs(RetainedGenerated:GetDescendants()) do
			table.insert(IncomingParts, Descendant)
		end
	end

	for _, Descendant: Instance in ipairs(IncomingParts) do
		if not Descendant:IsA("BasePart") then
			continue
		end
		Descendant.Anchored = true
		const ParentInstance = Descendant.Parent
		if ParentInstance and (ParentInstance.Name == "SlopeCollision" or ParentInstance.Name == "Colliders") then
			table.insert(DeferredColliders, {
				part = Descendant,
				collide = Descendant.CanCollide,
				query = Descendant.CanQuery,
				touch = Descendant.CanTouch,
			})
			Descendant.CanCollide = false
			Descendant.CanQuery = false
			Descendant.CanTouch = false
			continue
		end

		const PathRoot: Instance = if Descendant:IsDescendantOf(IncomingClone) then IncomingClone else LiveRamp
		const PreviousSnapshot = OldParts[RampStagesLadderHelper.pathBelow(Descendant, PathRoot)]
		if not PreviousSnapshot then
			continue
		end

		const SeedFrame: CFrame, SeedSize: Vector3 = ReorientSeedTransform(
			PreviousSnapshot.cframe,
			PreviousSnapshot.size,
			Descendant.CFrame
		)
		table.insert(Moves, {
			part = Descendant,
			from = SeedFrame,
			to = Descendant.CFrame,
			fromSize = SeedSize,
			toSize = LipStages.adjustedSizeFor(LiveRamp, Descendant, Descendant.Size),
		})

		Descendant.CFrame = SeedFrame
		if Descendant.Name == "lip" then
			LipStages.setHeightBaseSize(LiveRamp, Descendant, SeedSize)
		else
			Descendant.Size = SeedSize
		end
	end

	return Moves, DeferredColliders
end

const function DisablePartInteractions(TargetInstance: Instance)
	if TargetInstance:IsA("BasePart") then
		TargetInstance.CanCollide = false
		TargetInstance.CanQuery = false
		TargetInstance.CanTouch = false
	end
end

--[=[
	Swaps cloned stage children into the live ramp with a brief overlap hold so clients experience zero flicker.
	@param LiveRamp Model -- Destination live ramp model.
	@param IncomingClone Model -- Prepared stage clone to consume.
]=]
function RampStagesMorphHelper.swapRampChildren(LiveRamp: Model, IncomingClone: Model)
	const OriginalChildren = LiveRamp:GetChildren()
	const ClonedChildren = IncomingClone:GetChildren()
	const ReplacedNames = {} :: { [string]: boolean }
	for _, ClonedChild: Instance in ipairs(ClonedChildren) do
		ReplacedNames[ClonedChild.Name] = true
	end

	const AlignedPivot = IncomingClone:GetPivot()
	const HeldChildren = {} :: { Instance }
	for _, OriginalChild: Instance in ipairs(OriginalChildren) do
		if ReplacedNames[OriginalChild.Name] and OriginalChild.Parent == LiveRamp then
			OriginalChild.Name = `{SWAPPING_CHILD_PREFIX}{OriginalChild.Name}`
			table.insert(HeldChildren, OriginalChild)
			DisablePartInteractions(OriginalChild)
			for _, Descendant: Instance in ipairs(OriginalChild:GetDescendants()) do
				DisablePartInteractions(Descendant)
			end
		end
	end

	for _, ClonedChild: Instance in ipairs(ClonedChildren) do
		ClonedChild.Parent = LiveRamp
	end
	IncomingClone:Destroy()

	task.delay(SWAP_HOLD_SECONDS, function()
		for _, HeldChild: Instance in ipairs(HeldChildren) do
			if HeldChild.Parent then
				HeldChild:Destroy()
			end
		end
	end)

	Sleds.despawn(LiveRamp)
	LiveRamp.WorldPivot = AlignedPivot
end

--[=[
	Restores deferred collider flags across frames (`COLLIDERS_PER_FRAME` per Heartbeat) to avoid physics spikes.
	@param DeferredColliders { SavedCollision } -- Saved collision flag records.
]=]
function RampStagesMorphHelper.restoreCollidersChunked(DeferredColliders: { SavedCollision })
	const TotalColliders = #DeferredColliders
	for Index: number, State: SavedCollision in ipairs(DeferredColliders) do
		if State.part.Parent then
			State.part.CanCollide = State.collide
			State.part.CanQuery = State.query
			State.part.CanTouch = State.touch
		end
		if Index % COLLIDERS_PER_FRAME == 0 and Index < TotalColliders then
			RunService.Heartbeat:Wait()
		end
	end
end

--[=[
	Runs height-ordered Ripple springs across all morphing ramp parts and invokes `OnComplete` when all settle.
	@param LiveRamp Model -- Morphing ramp model.
	@param StageName string -- Target stage name for completion logging.
	@param Moves { MorphMove } -- Collected part morph descriptors.
	@param OnComplete () -> () -- Callback invoked after the final spring finishes.
]=]
function RampStagesMorphHelper.runWaveSprings(
	LiveRamp: Model,
	StageName: string,
	Moves: { MorphMove },
	OnComplete: () -> ()
)
	if #Moves == 0 then
		task.defer(OnComplete)
		return
	end

	local ActiveSprings = #Moves
	table.sort(Moves, function(Left: MorphMove, Right: MorphMove): boolean
		return Left.to.Position.Y < Right.to.Position.Y
	end)

	const LowestY = Moves[1].to.Position.Y
	const HighestY = Moves[#Moves].to.Position.Y
	const VerticalSpan = math.max(HighestY - LowestY, 1e-3)

	for _, MoveItem: MorphMove in ipairs(Moves) do
		const PartSpring = Ripple.createSpring(0, {
			dampingRatio = MORPH_DAMPING_RATIO,
			frequency = MORPH_FREQUENCY,
		})

		PartSpring:onChange(function(Value: any)
			const Progress = Value :: number
			if MoveItem.part.Parent then
				MoveItem.part.CFrame = MoveItem.from:Lerp(MoveItem.to, Progress)
				const CurrentSize = MoveItem.fromSize + (MoveItem.toSize - MoveItem.fromSize) * Progress
				if MoveItem.part.Name == "lip" then
					LipStages.setHeightBaseSize(LiveRamp, MoveItem.part, CurrentSize)
				else
					MoveItem.part.Size = CurrentSize
				end
			end
		end)

		PartSpring:onComplete(function()
			PartSpring:destroy()
			ActiveSprings -= 1
			if ActiveSprings == 0 then
				OnComplete()
				print(string.format("[RampStages] %s is now %s", LiveRamp.Name, StageName))
			end
		end)

		PartSpring:setGoal(1)
		const WaveDelay = (MoveItem.to.Position.Y - LowestY) / VerticalSpan * MORPH_WAVE_DURATION
		if WaveDelay > 0 then
			task.delay(WaveDelay, function()
				PartSpring:start()
			end)
		else
			PartSpring:start()
		end
	end
end

return table.freeze(RampStagesMorphHelper)
