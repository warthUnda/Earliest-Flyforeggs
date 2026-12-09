--!strict
--!native
--!optimize 2

-- Services --
const RunService = game:GetService("RunService") :: RunService

-- Libraries --
const RampExitRingsGeometryHelper = require(script.Parent:WaitForChild("RampExitRingsGeometryHelper"))

-- Configs --
export type Ring = RampExitRingsGeometryHelper.Ring
type Visual = RampExitRingsGeometryHelper.Visual
type Entry = RampExitRingsGeometryHelper.Entry

-- Variables --
local IsStarted = false

-- Tables --
const EntriesByRamp = {} :: { [Instance]: Entry }
const RampExitRings = {
	exitFrame = RampExitRingsGeometryHelper.exitFrame,
}

-- Functions --
-- ============================================================================
-- 1. EXIT RING PLACEMENT, SPRING STEPPING & SNAPSHOTS
-- ============================================================================

const function UpdateEntry(RampInstance: Instance, TargetEntry: Entry, DeltaTime: number?)
	if TargetEntry.count == 0 then
		RampExitRingsGeometryHelper.clearEntry(TargetEntry)
		TargetEntry.frame = nil
		TargetEntry.smoothing = false
		TargetEntry.dirty = false
		return
	end

	local ExitFrame = if TargetEntry.dirty or TargetEntry.smoothing
		then RampExitRingsGeometryHelper.exitFrame(RampInstance)
		else TargetEntry.frame
	if not ExitFrame then
		return
	end

	if TargetEntry.smoothing and TargetEntry.frame then
		const PreviousFrame = TargetEntry.frame
		const PosGap = (PreviousFrame.Position - ExitFrame.Position).Magnitude
		if PosGap < 0.001 and PreviousFrame.RightVector:Dot(ExitFrame.RightVector) > 0.999999 then
			TargetEntry.smoothing = false
		else
			const ClampedDt = math.min(DeltaTime or 0, 1 / 60)
			const Alpha = math.min(1 - math.exp(-8 * ClampedDt), 60 * ClampedDt / math.max(PosGap, 0.001))
			ExitFrame = PreviousFrame:Lerp(ExitFrame, Alpha)
		end
	end

	local RingsFolder = TargetEntry.folder
	if not RingsFolder then
		const CreatedFolder = Instance.new("Folder")
		CreatedFolder.Name = "ExitRings"
		CreatedFolder.Parent = RampInstance
		RingsFolder = CreatedFolder
		TargetEntry.folder = CreatedFolder
	end

	const VerticalBias = math.clamp(math.asin(ExitFrame.RightVector.Y), -math.rad(25), math.rad(25))
	const FirstRingFrame = ExitFrame * CFrame.new(5, 0, 0) * CFrame.Angles(0, 0, -VerticalBias)
	TargetEntry.rising = false

	for RingIndex = 1, 3 do
		local RingVisual = TargetEntry.rings[RingIndex]
		if RingIndex <= TargetEntry.count then
			const PlacementOffset = if RingIndex == 3
				then ExitFrame.RightVector * 16
				else FirstRingFrame.RightVector * ((RingIndex - 1) * 8)
			const RingTargetFrame = FirstRingFrame + PlacementOffset
			const WasAdded = not RingVisual or RingVisual.model.Parent ~= RingsFolder
			if WasAdded then
				if RingVisual and RingVisual.spring then
					RingVisual.spring:destroy()
				end
				const BasePart = RampInstance:FindFirstChild("base", true)
				assert(BasePart and BasePart:IsA("BasePart"), "Ramp ring needs the authored base")
				RingVisual = RampExitRingsGeometryHelper.cloneRing(
					RingIndex,
					RingTargetFrame,
					BasePart.Position.Y - BasePart.Size.Y * 0.5
				)
				TargetEntry.rings[RingIndex] = RingVisual
				RingVisual.model.Parent = RingsFolder
			end

			assert(RingVisual, "Earned exit ring was not created")
			RingVisual.target = RingTargetFrame

			local VerticalOffset = 0
			const ActiveSpring = RingVisual.spring
			if ActiveSpring then
				const Progress = if WasAdded then ActiveSpring:getPosition() else ActiveSpring:step(DeltaTime or 0)
				VerticalOffset = -RingVisual.riseDistance * (1 - Progress)
				if ActiveSpring:idle() then
					ActiveSpring:destroy()
					RingVisual.spring = nil
				else
					TargetEntry.rising = true
				end
			end

			if ActiveSpring or TargetEntry.frame ~= ExitFrame then
				const OffsetFrame = RingTargetFrame + Vector3.new(0, VerticalOffset, 0)
				RingVisual.model:PivotTo(OffsetFrame * RingVisual.pivotOffset)
			end
		elseif RingVisual then
			if RingVisual.spring then
				RingVisual.spring:destroy()
			end
			RingVisual.model:Destroy()
			TargetEntry.rings[RingIndex] = nil
		end
	end

	TargetEntry.frame = ExitFrame
	TargetEntry.dirty = false
end

--[=[
	Marks a ramp's cached exit ring geometry dirty after lip collider updates.
	@param RampInstance Instance -- Mega-ramp instance whose lip geometry changed.
]=]
function RampExitRings.invalidate(RampInstance: Instance)
	const ExistingEntry = EntriesByRamp[RampInstance]
	if ExistingEntry then
		ExistingEntry.dirty = true
	end
end

--[=[
	Updates the number of earned exit rings (`clamp(DashCount - 3, 0, 3)`) on a ramp and refreshes visuals.
	@param RampInstance Instance -- Mega-ramp instance to update.
	@param DashUpgradeCount number -- Total dash track upgrades earned (`0..6`).
]=]
function RampExitRings.refresh(RampInstance: Instance, DashUpgradeCount: number)
	local TargetEntry = EntriesByRamp[RampInstance]
	if not TargetEntry then
		TargetEntry = { count = 0, folder = nil, frame = nil, smoothing = false, dirty = true, rings = {}, rising = false }
		EntriesByRamp[RampInstance] = TargetEntry
	end
	TargetEntry.count = math.clamp(DashUpgradeCount - 3, 0, 3)
	TargetEntry.dirty = true
	UpdateEntry(RampInstance, TargetEntry)
end

--[=[
	Enables smooth frame interpolation for exit rings when a height stage morph begins.
	@param RampInstance Instance -- Mega-ramp entering a height morph.
]=]
function RampExitRings.beginHeight(RampInstance: Instance)
	const ExistingEntry = EntriesByRamp[RampInstance]
	if ExistingEntry then
		ExistingEntry.smoothing = true
		ExistingEntry.dirty = true
	end
end

--[=[
	Completes height-morph exit ring synchronization once new ramp colliders are active.
	@param RampInstance Instance -- Mega-ramp finishing a height morph.
]=]
function RampExitRings.finishHeight(RampInstance: Instance)
	const ExistingEntry = EntriesByRamp[RampInstance]
	if ExistingEntry then
		ExistingEntry.smoothing = true
		ExistingEntry.dirty = true
		UpdateEntry(RampInstance, ExistingEntry)
	end
end

--[=[
	Captures an immutable boarding snapshot of active exit ring targets and roll counts for `Ride`.
	@param RampInstance Instance -- Mega-ramp being boarded.
	@param DashUpgradeCount number -- Total dash track upgrades earned (`0..6`).
	@return { Ring } -- Ordered list of active exit ring descriptors.
]=]
function RampExitRings.snapshot(RampInstance: Instance, DashUpgradeCount: number): { Ring }
	RampExitRings.refresh(RampInstance, DashUpgradeCount)
	const ExistingEntry = EntriesByRamp[RampInstance]
	const SnapshotRings = {} :: { Ring }
	if ExistingEntry and ExistingEntry.folder then
		for RingIndex = 1, ExistingEntry.count do
			const RingVisual = ExistingEntry.rings[RingIndex]
			if RingVisual then
				table.insert(SnapshotRings, {
					id = `ramp:{RampInstance.Name}:{RingIndex}`,
					frame = RingVisual.target,
					size = RingVisual.yellow.Size,
					rolls = if RingIndex == 3 then 3 else 1,
				})
			end
		end
	end
	return SnapshotRings
end

--[=[
	Starts the per-frame Heartbeat loop advancing exit ring rise springs and height-morph smoothing.
]=]
function RampExitRings.start()
	if IsStarted then
		return
	end
	IsStarted = true

	RunService.Heartbeat:Connect(function(DeltaTime: number)
		for RampInstance: Instance, TargetEntry: Entry in pairs(EntriesByRamp) do
			if not RampInstance.Parent then
				RampExitRingsGeometryHelper.clearEntry(TargetEntry)
				EntriesByRamp[RampInstance] = nil
			elseif TargetEntry.count > 0 and (TargetEntry.dirty or TargetEntry.smoothing or TargetEntry.rising) then
				UpdateEntry(RampInstance, TargetEntry, DeltaTime)
			end
		end
	end)
end

return table.freeze(RampExitRings)
