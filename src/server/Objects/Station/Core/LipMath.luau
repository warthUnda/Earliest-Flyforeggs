--!strict
--!native
--!optimize 2

-- Configs --
const LENGTH_PER_RUNG = 6
const SHIFT_PER_RUNG = 0
const MAX_RUNG = 11

export type Point = { x: number, y: number, z: number }

-- Tables --
const LipMath = {
	MAX_RUNG = MAX_RUNG,
	LENGTH_PER_RUNG = LENGTH_PER_RUNG,
	SHIFT_PER_RUNG = SHIFT_PER_RUNG,
}

-- Functions --
-- ============================================================================
-- 1. LIP LENGTH-TRACK PROGRESSION MATH
-- ============================================================================

--[=[
	Computes the target lip dimensions and local position offset for a given upgrade rung.
	@param BaseSize Point -- Authored rung-0 lip dimensions.
	@param BasePosition Point -- Authored rung-0 lip position.
	@param Rung number -- Zero-based lip upgrade rung (`0..MAX_RUNG`).
	@return (Point, Point) -- Target size and target position.
]=]
function LipMath.target(BaseSize: Point, BasePosition: Point, Rung: number): (Point, Point)
	const NextSize: Point = {
		x = BaseSize.x,
		y = BaseSize.y,
		z = BaseSize.z + LENGTH_PER_RUNG * Rung,
	}
	const NextPosition: Point = {
		x = BasePosition.x + SHIFT_PER_RUNG * Rung,
		y = BasePosition.y,
		z = BasePosition.z,
	}
	return NextSize, NextPosition
end

--[=[
	Checks whether a lip upgrade rung can advance further.
	@param Rung number -- Current zero-based lip rung.
	@return boolean -- True when `Rung < MAX_RUNG`.
]=]
function LipMath.canAdvance(Rung: number): boolean
	return Rung < MAX_RUNG
end

--[=[
	Returns only the size component of `LipMath.target` for size-only tweens.
	@param BaseSize Point -- Authored rung-0 lip dimensions.
	@param BasePosition Point -- Authored rung-0 lip position.
	@param Rung number -- Zero-based lip upgrade rung.
	@return Point -- Target size for the requested rung.
]=]
function LipMath.goalSize(BaseSize: Point, BasePosition: Point, Rung: number): Point
	const NextSize = LipMath.target(BaseSize, BasePosition, Rung)
	return NextSize
end

return table.freeze(LipMath)
