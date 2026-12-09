--!strict
--!native
--!optimize 2

-- Configs --
export type Phase = "Landing" | "Walking" | "Celebrating" | "Returning" | "Carrying"

export type Api = {
	phaseOf: (Player) -> Phase?,
	carryFusion: (Player, string, Model) -> boolean,
	carryApex: (Player, string, Model) -> boolean,
}

-- Variables --
local CurrentApi = nil :: Api?

-- Tables --
const DeliveryState = {}

-- Functions --

-- ============================================================================
-- 1. DELIVERY API REGISTRY
-- ============================================================================

--[=[
	Binds the authoritative egg-delivery capture API once at server startup so
	EggPets and NestCapture remain decoupled without circular requires.

	@param ApiToBind Api -- The NestCapture delivery implementation.
]=]
function DeliveryState.bind(ApiToBind: Api)
	assert(not CurrentApi, "Egg delivery already bound")
	CurrentApi = ApiToBind
end

--[=[
	Returns the bound egg-delivery capture API.

	@return Api -- The active NestCapture delivery implementation.
]=]
function DeliveryState.get(): Api
	return assert(CurrentApi, "Egg delivery is not initialized")
end

return DeliveryState
