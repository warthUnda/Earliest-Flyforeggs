--!strict
--!native
--!optimize 2

-- Configs --
const MINIMUM_SPACING_SQUARED = 120 * 120

export type Center = { x: number, y: number, z: number }

export type Occupancy = {
	canClaim: (self: Occupancy, center: Center) -> boolean,
	claim: (self: Occupancy, center: Center) -> boolean,
	extend: (self: Occupancy, center: Center, additions: { Center }) -> boolean,
	release: (self: Occupancy, center: Center) -> boolean,
}

-- Tables --
const SpawnOccupancy = {}

-- Functions --
-- ============================================================================
-- 1. COURSE PROP MINIMUM-SEPARATION REGISTRY
-- ============================================================================

--[=[
	Creates an authoritative 3D minimum-spacing occupancy tracker shared by course springs and rings.
	@return Occupancy -- Stateful occupancy claim/extend/release registry.
]=]
function SpawnOccupancy.new(): Occupancy
	const ClaimedCenters = {} :: { Center }

	const function CanClaim(_Self: Occupancy, Candidate: Center): boolean
		for _, Occupied: Center in ipairs(ClaimedCenters) do
			const Dx = Candidate.x - Occupied.x
			const Dy = Candidate.y - Occupied.y
			const Dz = Candidate.z - Occupied.z
			if Dx * Dx + Dy * Dy + Dz * Dz < MINIMUM_SPACING_SQUARED then
				return false
			end
		end
		return true
	end

	const function Claim(Self: Occupancy, Candidate: Center): boolean
		if not CanClaim(Self, Candidate) then
			return false
		end
		table.insert(ClaimedCenters, { x = Candidate.x, y = Candidate.y, z = Candidate.z })
		return true
	end

	const function Release(_Self: Occupancy, TargetCenter: Center): boolean
		for Index: number, Occupied: Center in ipairs(ClaimedCenters) do
			if Occupied.x == TargetCenter.x and Occupied.y == TargetCenter.y and Occupied.z == TargetCenter.z then
				table.remove(ClaimedCenters, Index)
				return true
			end
		end
		return false
	end

	const function Extend(_Self: Occupancy, AnchorCenter: Center, Additions: { Center }): boolean
		local FoundAnchor: Center? = nil
		for _, Occupied: Center in ipairs(ClaimedCenters) do
			if Occupied.x == AnchorCenter.x and Occupied.y == AnchorCenter.y and Occupied.z == AnchorCenter.z then
				FoundAnchor = Occupied
			end
		end
		if not FoundAnchor then
			return false
		end

		for _, Point: Center in ipairs(Additions) do
			for _, Occupied: Center in ipairs(ClaimedCenters) do
				if Occupied ~= FoundAnchor then
					const Dx = Point.x - Occupied.x
					const Dy = Point.y - Occupied.y
					const Dz = Point.z - Occupied.z
					if Dx * Dx + Dy * Dy + Dz * Dz < MINIMUM_SPACING_SQUARED then
						return false
					end
				end
			end
		end

		for _, Point: Center in ipairs(Additions) do
			table.insert(ClaimedCenters, { x = Point.x, y = Point.y, z = Point.z })
		end
		return true
	end

	return {
		canClaim = CanClaim,
		claim = Claim,
		extend = Extend,
		release = Release,
	}
end

return table.freeze(SpawnOccupancy)
