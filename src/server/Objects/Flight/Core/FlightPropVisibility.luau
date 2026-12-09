--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players

-- Configs --
export type Point = { x: number, y: number, z: number }
export type PlayerPositions = { [Player]: Vector3 }
export type Bounds = {
	spawnAhead: number,
	spawnBehind: number,
	spawnSideways: number,
	despawnAhead: number,
	despawnBehind: number,
	despawnSideways: number,
}

-- Tables --
const FlightPropVisibility = {}

-- Functions --
-- ============================================================================
-- 1. HYSTERESIS STREAMING WINDOWS & PERSISTENT PLAYER SYNC
-- ============================================================================

const function IsNearPosition(
	PropPoint: Point,
	ObserverPos: Vector3,
	AheadLimit: number,
	BehindLimit: number,
	SidewaysLimit: number
): boolean
	const DeltaX = PropPoint.x - ObserverPos.X
	return DeltaX >= -AheadLimit and DeltaX <= BehindLimit and math.abs(PropPoint.z - ObserverPos.Z) <= SidewaysLimit
end

--[=[
	Tests whether a course prop coordinate lies within the directional streaming box of any supplied observer position.
	@param PropPoint Point -- World-space prop center `{ x, y, z }`.
	@param ObserverPositions { Vector3 } -- List of active player positions.
	@param AheadLimit number -- Course-forward (`-X`) range in studs.
	@param BehindLimit number -- Course-behind (`+X`) range in studs.
	@param SidewaysLimit number -- Lateral (`|Z|`) half-width in studs.
	@return boolean -- True when at least one observer lies within range.
]=]
function FlightPropVisibility.near(
	PropPoint: Point,
	ObserverPositions: { Vector3 },
	AheadLimit: number,
	BehindLimit: number,
	SidewaysLimit: number
): boolean
	for _, ObserverPos: Vector3 in ipairs(ObserverPositions) do
		if IsNearPosition(PropPoint, ObserverPos, AheadLimit, BehindLimit, SidewaysLimit) then
			return true
		end
	end
	return false
end

--[=[
	Collects a map of live `HumanoidRootPart` world positions for all connected players.
	@return PlayerPositions -- Map from connected `Player` to root `Vector3`.
]=]
function FlightPropVisibility.playerPositions(): PlayerPositions
	const Positions = {} :: PlayerPositions
	for _, TargetPlayer: Player in ipairs(Players:GetPlayers()) do
		const Character = TargetPlayer.Character
		const RootPart = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
		if RootPart and RootPart:IsA("BasePart") then
			Positions[TargetPlayer] = RootPart.Position
		end
	end
	return Positions
end

--[=[
	Synchronizes `PersistentPerPlayer` membership on a streamed prop model with spawn/despawn hysteresis.
	@param PropModel Model -- Streamed course prop model.
	@param PropPoint Point -- World-space prop coordinates.
	@param HysteresisBounds Bounds -- Spawn and despawn directional distance thresholds.
	@param ProvidedPositions PlayerPositions? -- Optional pre-sampled player position map.
]=]
function FlightPropVisibility.sync(
	PropModel: Model,
	PropPoint: Point,
	HysteresisBounds: Bounds,
	ProvidedPositions: PlayerPositions?
)
	const CurrentPositions = ProvidedPositions or FlightPropVisibility.playerPositions()
	const PersistentMembers = PropModel:GetPersistentPlayers()

	for _, MemberInstance in ipairs(PersistentMembers) do
		assert(MemberInstance:IsA("Player"), "Persistent member is not a player")
		if MemberInstance.Parent == Players and not CurrentPositions[MemberInstance] then
			PropModel:RemovePersistentPlayer(MemberInstance)
		end
	end

	for TargetPlayer: Player, PlayerPos: Vector3 in pairs(CurrentPositions) do
		if TargetPlayer.Parent ~= Players then
			continue
		end
		const IsRetained = table.find(PersistentMembers, TargetPlayer) ~= nil
		const IsWanted = IsNearPosition(
			PropPoint,
			PlayerPos,
			if IsRetained then HysteresisBounds.despawnAhead else HysteresisBounds.spawnAhead,
			if IsRetained then HysteresisBounds.despawnBehind else HysteresisBounds.spawnBehind,
			if IsRetained then HysteresisBounds.despawnSideways else HysteresisBounds.spawnSideways
		)
		if IsWanted and not IsRetained then
			PropModel:AddPersistentPlayer(TargetPlayer)
		elseif IsRetained and not IsWanted then
			PropModel:RemovePersistentPlayer(TargetPlayer)
		end
	end
end

return table.freeze(FlightPropVisibility)
