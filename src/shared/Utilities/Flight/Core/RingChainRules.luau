--!strict
--!native
--!optimize 2

-- Configs --
const ZONE_1_END_X = -3500
const ZONE_2_END_X = -12500
const ZONE_3_END_X = -39500
const CHAIN_LENGTH = 3
const CHAIN_SPACING = 56
const BOOST_MULTIPLIER = 2.5
const CHAIN_LUCK_TENTHS = 10

export type Window = {
	minX: number,
	maxX: number,
	targetX: number,
}

-- Tables --
const Counts = table.freeze({ 0, 1, 2, 2 })

const RingChainRules = {
	Counts = Counts,
	Length = CHAIN_LENGTH,
	Spacing = CHAIN_SPACING,
	BoostMultiplier = BOOST_MULTIPLIER,
	Luck = CHAIN_LUCK_TENTHS,
}

-- Functions --

-- ============================================================================
-- 1. ZONE WINDOWS & CHAIN PROGRESSION
-- ============================================================================

--[=[
	Resolves the 1-based course zone index (1..4) for a world X coordinate.
	@param x number -- World X position along the course.
	@return number -- Course zone index (1..4).
]=]
function RingChainRules.zone(x: number): number
	return if x > ZONE_1_END_X then 1 elseif x > ZONE_2_END_X then 2 elseif x > ZONE_3_END_X then 3 else 4
end

--[=[
	Computes the world X spawn window for a lucky-ring chain slot inside a zone.
	@param zone number -- Course zone index (2..4).
	@param slot number -- 1-based slot index within the zone.
	@param courseMinX number -- Far course boundary X.
	@param courseMaxX number -- Near course start boundary X.
	@return Window -- Bounds and midpoint target X for the chain slot.
]=]
function RingChainRules.window(zone: number, slot: number, courseMinX: number, courseMaxX: number): Window
	const SlotCount = Counts[zone]
	assert(SlotCount and slot >= 1 and slot <= SlotCount and slot % 1 == 0, "Invalid lucky-ring slot")
	const RawNear = if zone == 2 then ZONE_1_END_X elseif zone == 3 then ZONE_2_END_X else ZONE_3_END_X
	const RawFar = if zone == 2 then ZONE_2_END_X elseif zone == 3 then ZONE_3_END_X else courseMinX
	const NearX = math.min(courseMaxX, RawNear)
	const FarX = math.max(courseMinX, RawFar)
	assert(NearX > FarX, "Lucky-ring zone is outside the course")

	const Span = (NearX - FarX) / SlotCount
	const MaxX = NearX - Span * (slot - 1)
	return {
		minX = MaxX - Span,
		maxX = MaxX,
		targetX = MaxX - Span / 2,
	}
end

--[=[
	Tests whether a world X coordinate lies inside a lucky-ring window `(minX, maxX]`.
	@param window Window -- Chain spawn window.
	@param x number -- World X coordinate.
	@return boolean -- True if inside the window.
]=]
function RingChainRules.contains(window: Window, x: number): boolean
	return x > window.minX and x <= window.maxX
end

--[=[
	Advances sequential lucky-ring chain progress when the next expected ring index is crossed.
	@param progress number -- Current completed ring count in the chain.
	@param index number -- 1-based index of the ring just crossed.
	@return (number, boolean) -- Updated progress count and whether the full chain completed.
]=]
function RingChainRules.advance(progress: number, index: number): (number, boolean)
	if progress >= CHAIN_LENGTH or index ~= progress + 1 then
		return progress, false
	end
	return index, index == CHAIN_LENGTH
end

return table.freeze(RingChainRules)
