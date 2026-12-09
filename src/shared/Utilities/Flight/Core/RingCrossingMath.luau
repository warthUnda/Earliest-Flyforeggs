--!strict
--!native
--!optimize 2

-- Configs --
const BOOST_SPEED = 350
const RAMP_BOOST_SPEED = 312.5
const BOOST_QUANTUM = 12.5
const GLIDER_CLEARANCE = 5
const OPENING_RATIO = 0.375

export type State = {
	previous: Vector3?,
	entryDirection: number?,
	passed: boolean,
	entered: boolean,
	vesselPrevious: CFrame?,
}

-- Tables --
const RingCrossingMath = {
	BOOST_SPEED = BOOST_SPEED,
	RAMP_BOOST_SPEED = RAMP_BOOST_SPEED,
	BOOST_QUANTUM = BOOST_QUANTUM,
	GLIDER_CLEARANCE = GLIDER_CLEARANCE,
}

-- Local Functions --
const function IsInsideOpening(Position: Vector3, Radius: number): boolean
	return Position.Y * Position.Y + Position.Z * Position.Z <= Radius * Radius
end

const function DirectionFromOutside(LocalX: number, ExitDistance: number): number?
	if LocalX < -ExitDistance then
		return 1
	end
	if LocalX > ExitDistance then
		return -1
	end
	return nil
end

const function AdvanceFullForwardPass(
	StateRecord: State,
	PreviousPos: Vector3,
	CurrentPos: Vector3,
	ExitDistance: number,
	ClearanceRadius: number,
	EntryOnly: boolean?
): boolean
	if StateRecord.entryDirection ~= 1 then
		StateRecord.entryDirection = DirectionFromOutside(CurrentPos.X, ExitDistance)
		return false
	end
	if CurrentPos.X < -ExitDistance then
		StateRecord.entered = false
	end
	if CurrentPos.X < PreviousPos.X then
		StateRecord.entered = false
		return false
	end
	if PreviousPos.X < -ExitDistance and CurrentPos.X >= -ExitDistance then
		const EntryFraction = (-ExitDistance - PreviousPos.X) / (CurrentPos.X - PreviousPos.X)
		StateRecord.entered = IsInsideOpening(PreviousPos:Lerp(CurrentPos, EntryFraction), ClearanceRadius)
	end

	const EndFraction = if CurrentPos.X > ExitDistance and CurrentPos.X > PreviousPos.X
		then math.clamp((ExitDistance - PreviousPos.X) / (CurrentPos.X - PreviousPos.X), 0, 1)
		else 1
	if not IsInsideOpening(PreviousPos:Lerp(CurrentPos, EndFraction), ClearanceRadius) then
		StateRecord.entered = false
	end
	if EntryOnly and StateRecord.entered then
		StateRecord.passed = true
		return true
	end
	if StateRecord.entered and PreviousPos.X < ExitDistance and CurrentPos.X >= ExitDistance then
		StateRecord.passed = true
		return true
	end
	return false
end

-- Functions --

-- ============================================================================
-- 1. RING STATE & SWEPT SLAB CROSSING
-- ============================================================================

--[=[
	Creates a fresh per-ring crossing tracker state.
	@return State -- Initialized ring crossing state.
]=]
function RingCrossingMath.newState(): State
	return {
		previous = nil,
		entryDirection = nil,
		passed = false,
		entered = false,
	}
end

--[=[
	Resets transient streaming tracking fields while preserving `passed` to prevent duplicate awards.
	@param state State -- Mutable crossing state.
]=]
function RingCrossingMath.reset(state: State)
	state.previous = nil
	state.entryDirection = nil
	state.entered = false
	state.vesselPrevious = nil
end

--[=[
	Computes effective inner opening radius for a ring bounding box minus body clearance.
	@param size Vector3 -- Ring model bounding size.
	@param bodyClearance number? -- Optional radial clearance margin (defaults to GLIDER_CLEARANCE).
	@return number -- Non-negative opening radius in studs.
]=]
function RingCrossingMath.openingRadius(size: Vector3, bodyClearance: number?): number
	const Clearance = bodyClearance or GLIDER_CLEARANCE
	return math.max(0, math.min(size.Y, size.Z) * OPENING_RATIO - Clearance)
end

--[=[
	Advances swept point-through-ring crossing detection in ring-local coordinates.
	@param state State -- Mutable crossing tracker state.
	@param current Vector3 -- Current point position in ring-local space.
	@param halfThickness number -- Half-thickness of the ring along local X.
	@param bodyMargin number -- Additional axial margin along local X.
	@param clearanceRadius number -- Required opening radius in local YZ.
	@param fullForwardPass boolean? -- Require forward +X entry and exit validation.
	@param entryOnly boolean? -- Trigger immediately on valid forward entry face crossing.
	@return boolean -- True on the frame the ring pass completes.
]=]
function RingCrossingMath.advance(
	state: State,
	current: Vector3,
	halfThickness: number,
	bodyMargin: number,
	clearanceRadius: number,
	fullForwardPass: boolean?,
	entryOnly: boolean?
): boolean
	if state.passed then
		return false
	end

	const ExitDistance = halfThickness + bodyMargin
	const Previous = state.previous
	state.previous = current
	if not Previous then
		state.entryDirection = DirectionFromOutside(current.X, ExitDistance)
		return false
	end

	if fullForwardPass then
		return AdvanceFullForwardPass(state, Previous, current, ExitDistance, clearanceRadius, entryOnly)
	end

	const Direction = state.entryDirection
	if not Direction then
		state.entryDirection = DirectionFromOutside(current.X, ExitDistance)
		return false
	end

	const PreviousDistance = Previous.X * Direction
	const CurrentDistance = current.X * Direction
	if PreviousDistance >= -ExitDistance or CurrentDistance < -ExitDistance then
		return false
	end

	const Span = CurrentDistance - PreviousDistance
	const NearFraction = (-ExitDistance - PreviousDistance) / Span
	const NearFace = Previous:Lerp(current, NearFraction)
	const EndFraction = math.min(1, (ExitDistance - PreviousDistance) / Span)
	const SlabEnd = Previous:Lerp(current, EndFraction)
	if IsInsideOpening(NearFace, clearanceRadius) and IsInsideOpening(SlabEnd, clearanceRadius) then
		state.previous = nil
		state.passed = true
		return true
	end

	state.entryDirection = DirectionFromOutside(current.X, ExitDistance)
	return false
end

return table.freeze(RingCrossingMath)
