--!strict
--!native
--!optimize 2

-- Configs --
const BOOST_PER_PANEL = 0.25
const MAX_PANELS = 3
const OVERLAP_BELOW = 1

export type Point = { x: number, y: number, z: number }

export type Sweep = {
	prevX: number,
	prevZ: number,
	currX: number,
	currZ: number,
	runX: number,
	runZ: number,
	sledHalfWidth: number,
}

export type Pad = {
	cx: number,
	cz: number,
	ax: number,
	az: number,
	halfA: number,
	bx: number,
	bz: number,
	halfB: number,
	topY: number,
}

-- Tables --
const BoosterMath = {}

-- Functions --
-- ============================================================================
-- 1. DASH PANEL MULTIPLIER & SWEPT SLAB CROSSING
-- ============================================================================

--[=[
	Computes the slide velocity multiplier granted by the ramp's owned dash panel count (`1..3`).
	@param OwnedCount number -- Total dash upgrades owned on the ramp.
	@return number -- Velocity multiplier (`1.0` to `1.75`).
]=]
function BoosterMath.multiplier(OwnedCount: number): number
	const ClampedPanels = math.clamp(math.floor(OwnedCount), 0, MAX_PANELS)
	return 1 + BOOST_PER_PANEL * ClampedPanels
end

const function NarrowSlabInterval(
	DeltaX: number,
	DeltaZ: number,
	StartX: number,
	StartZ: number,
	AxisX: number,
	AxisZ: number,
	HalfExtent: number,
	EnterT: number,
	ExitT: number
): (boolean, number, number)
	const Denominator = DeltaX * AxisX + DeltaZ * AxisZ
	const Numerator = AxisX * StartX + AxisZ * StartZ
	if math.abs(Denominator) < 1e-9 then
		if math.abs(Numerator) > HalfExtent then
			return false, EnterT, ExitT
		end
		return true, EnterT, ExitT
	end

	const T1 = (-HalfExtent - Numerator) / Denominator
	const T2 = (HalfExtent - Numerator) / Denominator
	const NextEnter = math.max(EnterT, math.min(T1, T2))
	const NextExit = math.min(ExitT, math.max(T1, T2))
	return NextEnter <= NextExit, NextEnter, NextExit
end

--[=[
	Tests whether a 2D XZ motion segment intersects an oriented rectangle expanded by sled half-width.
	@param PrevX number -- Segment start X relative to pad center.
	@param PrevZ number -- Segment start Z relative to pad center.
	@param CurrX number -- Segment end X relative to pad center.
	@param CurrZ number -- Segment end Z relative to pad center.
	@param AxisAX number -- First pad unit axis X.
	@param AxisAZ number -- First pad unit axis Z.
	@param HalfA number -- Expanded half-extent along axis A.
	@param AxisBX number -- Second pad unit axis X.
	@param AxisBZ number -- Second pad unit axis Z.
	@param HalfB number -- Expanded half-extent along axis B.
	@return boolean -- True when the segment intersects `[0, 1]` inside both slabs.
]=]
function BoosterMath.segmentCrossesRect(
	PrevX: number,
	PrevZ: number,
	CurrX: number,
	CurrZ: number,
	AxisAX: number,
	AxisAZ: number,
	HalfA: number,
	AxisBX: number,
	AxisBZ: number,
	HalfB: number
): boolean
	const DeltaX = CurrX - PrevX
	const DeltaZ = CurrZ - PrevZ
	const ValidA: boolean, EnterA: number, ExitA: number = NarrowSlabInterval(
		DeltaX,
		DeltaZ,
		PrevX,
		PrevZ,
		AxisAX,
		AxisAZ,
		HalfA,
		0,
		1
	)
	if not ValidA then
		return false
	end
	const ValidB: boolean = NarrowSlabInterval(
		DeltaX,
		DeltaZ,
		PrevX,
		PrevZ,
		AxisBX,
		AxisBZ,
		HalfB,
		EnterA,
		ExitA
	)
	return ValidB
end

--[=[
	Evaluates forward direction, vertical runner clearance, and swept XZ pad crossing for dash boost activation.
	@param MotionSweep Sweep -- Previous/current sled XZ coordinates, run vector, and half-width.
	@param PadShape Pad -- Oriented horizontal dash pad geometry.
	@param SledBottomY number -- World-Y bottom of the sled runners.
	@param MaxGap number -- Maximum vertical air gap above the pad surface.
	@return boolean -- True when the dash boost should fire on this step.
]=]
function BoosterMath.shouldFire(MotionSweep: Sweep, PadShape: Pad, SledBottomY: number, MaxGap: number): boolean
	const DeltaX = MotionSweep.currX - MotionSweep.prevX
	const DeltaZ = MotionSweep.currZ - MotionSweep.prevZ
	if DeltaX * DeltaX + DeltaZ * DeltaZ < 1e-9 then
		return false
	end
	if DeltaX * MotionSweep.runX + DeltaZ * MotionSweep.runZ <= 0 then
		return false
	end
	const VerticalGap = SledBottomY - PadShape.topY
	if VerticalGap < -OVERLAP_BELOW or VerticalGap > MaxGap then
		return false
	end
	return BoosterMath.segmentCrossesRect(
		MotionSweep.prevX - PadShape.cx,
		MotionSweep.prevZ - PadShape.cz,
		MotionSweep.currX - PadShape.cx,
		MotionSweep.currZ - PadShape.cz,
		PadShape.ax,
		PadShape.az,
		PadShape.halfA + MotionSweep.sledHalfWidth,
		PadShape.bx,
		PadShape.bz,
		PadShape.halfB + MotionSweep.sledHalfWidth
	)
end

return table.freeze(BoosterMath)
