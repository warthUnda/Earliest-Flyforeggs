--!strict
--!native
--!optimize 2

-- Configs --
export type Phase = "readied" | "sliding" | "gliding" | "landed"

export type Flight = {
	id: number,
	phase: "gliding",
	root: BasePart,
	sled: BasePart?,
	startedAt: number,
	startPosition: Vector3,
	startSpeed: number,
}

export type Api = {
	phaseOf: (Player) -> Phase?,
	flightOf: (Player) -> Flight?,
	cancel: (Player) -> (),
}

-- Variables --
local CurrentApi: Api? = nil

-- Tables --
const RideState = {}

-- Functions --
-- ============================================================================
-- 1. DECOUPLED RIDE PHASE & FLIGHT STATE REGISTRY
-- ============================================================================

--[=[
	Binds the authoritative Ride controller API once at startup so Station, EggsPets, and ApexBirds decouple without cycles.
	@param BoundApi Api -- Authoritative Ride phase/flight/cancel table.
]=]
function RideState.bind(BoundApi: Api)
	assert(not CurrentApi, "Ride state already bound")
	CurrentApi = BoundApi
end

--[=[
	Returns the bound authoritative Ride state API, asserting if called before `Ride` initialization.
	@return Api -- Bound Ride API table.
]=]
function RideState.get(): Api
	assert(CurrentApi ~= nil, "Ride state is not initialized")
	return CurrentApi :: Api
end

--[=[
	Direct convenience query returning the active run phase of a player, or nil when idle.
	@param TargetPlayer Player -- Player to query.
	@return Phase? -- Active run phase or nil.
]=]
function RideState.phaseOf(TargetPlayer: Player): Phase?
	return RideState.get().phaseOf(TargetPlayer)
end

--[=[
	Direct convenience query returning the active glide flight descriptor of a player, or nil.
	@param TargetPlayer Player -- Player to query.
	@return Flight? -- Active flight descriptor or nil.
]=]
function RideState.flightOf(TargetPlayer: Player): Flight?
	return RideState.get().flightOf(TargetPlayer)
end

--[=[
	Direct convenience action cancelling any active ride or glide session for a player.
	@param TargetPlayer Player -- Player whose run should be cancelled.
]=]
function RideState.cancel(TargetPlayer: Player)
	RideState.get().cancel(TargetPlayer)
end

return table.freeze(RideState)
