--!strict
--!native
--!optimize 2

-- Configs --
export type Occupants<T> = { [number]: T? }

-- Tables --
const BerthRules = {}

-- Functions --
-- ============================================================================
-- 1. PURE BERTH ASSIGNMENT RULES
-- ============================================================================

--[=[
	Finds which berth number a given player currently occupies, derived from the forward map.
	@param OccupantMap Occupants<T> -- Mapping from berth number to occupant.
	@param BerthNumbers { number } -- Ordered list of active berth numbers.
	@param TargetPlayer T -- Player or occupant token to search for.
	@return number? -- Held berth number, or nil when unassigned.
]=]
function BerthRules.berthOf<T>(OccupantMap: Occupants<T>, BerthNumbers: { number }, TargetPlayer: T): number?
	for _, BerthNumber: number in ipairs(BerthNumbers) do
		if OccupantMap[BerthNumber] == TargetPlayer then
			return BerthNumber
		end
	end
	return nil
end

--[=[
	Assigns the lowest free berth to a player if they do not already hold one.
	@param OccupantMap Occupants<T> -- Current berth-to-occupant mapping.
	@param BerthNumbers { number } -- Ordered list of active berth numbers.
	@param TargetPlayer T -- Player requesting a berth.
	@return (Occupants<T>, number?) -- Updated mapping and assigned berth number (or nil if full).
]=]
function BerthRules.claim<T>(
	OccupantMap: Occupants<T>,
	BerthNumbers: { number },
	TargetPlayer: T
): (Occupants<T>, number?)
	const HeldBerth = BerthRules.berthOf(OccupantMap, BerthNumbers, TargetPlayer)
	if HeldBerth then
		return OccupantMap, HeldBerth
	end

	for _, BerthNumber: number in ipairs(BerthNumbers) do
		if OccupantMap[BerthNumber] == nil then
			const NextOccupants = table.clone(OccupantMap)
			NextOccupants[BerthNumber] = TargetPlayer
			return NextOccupants, BerthNumber
		end
	end

	return OccupantMap, nil
end

--[=[
	Releases any berth held by the player, returning the unchanged map when none is held.
	@param OccupantMap Occupants<T> -- Current berth-to-occupant mapping.
	@param BerthNumbers { number } -- Ordered list of active berth numbers.
	@param TargetPlayer T -- Player leaving their berth.
	@return Occupants<T> -- Updated berth-to-occupant mapping.
]=]
function BerthRules.release<T>(OccupantMap: Occupants<T>, BerthNumbers: { number }, TargetPlayer: T): Occupants<T>
	const HeldBerth = BerthRules.berthOf(OccupantMap, BerthNumbers, TargetPlayer)
	if not HeldBerth then
		return OccupantMap
	end

	const NextOccupants = table.clone(OccupantMap)
	NextOccupants[HeldBerth] = nil
	return NextOccupants
end

return table.freeze(BerthRules)
