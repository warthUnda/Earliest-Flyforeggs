--!strict
--!native
--!optimize 2

-- Static References --
const CoreFolder = script.Parent.Parent :: Folder

-- Libraries --
const PlacementValidator = require(script.Parent:WaitForChild("PlacementValidator"))
const EggPetIncomeHelper = require(CoreFolder:WaitForChild("Rewards"):WaitForChild("EggPetIncomeHelper"))
const EggPetPools = require(CoreFolder:WaitForChild("info"):WaitForChild("EggPetPools"))
const Events = require(script.Parent:WaitForChild("Events"))

-- Configs --
type EggRarity = EggPetPools.EggRarity
type PlacementValidatedPayload = Events.PlacementValidatedPayload
type PlacementMathPayload = Events.PlacementMathPayload

-- Variables --
local Mounted = false :: boolean

-- Tables --
const PlacementPipeline = {}

-- Local Functions --
const function HandleValidatedPlacement(Payload: PlacementValidatedPayload)
	const Request = Payload.request
	const ScaledSize = Payload.size * Payload.ratio
	local GroundInset = 0
	if type(Request.rarity) == "string" and type(Request.zone) == "number" then
		GroundInset = EggPetIncomeHelper.eggGroundInset(Request.rarity :: EggRarity, Request.zone, ScaledSize.Y)
	end

	const LocalPose = PlacementValidator.pose(
		Payload.patch.CFrame,
		Payload.patch.Size,
		Payload.point,
		Payload.bounds,
		Payload.size,
		Payload.ratio,
		GroundInset
	)
	const WorldPose = Payload.patch.CFrame * LocalPose
	const Center, Extent = PlacementValidator.footprint(LocalPose * Payload.bounds, ScaledSize)

	Events.PlacementMathResolved:Fire({
		request = Request,
		patch = Payload.patch,
		point = Payload.point,
		localPose = LocalPose,
		worldPose = WorldPose,
		footprintCenter = Center,
		footprintExtent = Extent,
		groundInset = GroundInset,
	})
end

const function HandleResolvedMath(MathPayload: PlacementMathPayload)
	const Request = MathPayload.request
	Events.PlacementEffectsTriggered:Fire({
		player = Request.player,
		carriedEgg = Request.carriedEgg,
		point = MathPayload.point,
		localPose = MathPayload.localPose,
		worldPose = MathPayload.worldPose,
		rarity = Request.rarity,
		zone = Request.zone,
		mutation = Request.mutation,
	})
end

-- Functions --

-- ============================================================================
-- 1. EVENT-DRIVEN MATH -> EFFECTS PIPELINE WIRING
-- ============================================================================

--[=[
	Idempotently wires the event-driven placement pipeline:
	`PlacementValidated` -> placement math (`PlacementMathResolved`) -> effects (`PlacementEffectsTriggered`).
]=]
function PlacementPipeline.Mount()
	if Mounted then
		return
	end
	Mounted = true
	Events.PlacementValidated:Connect(HandleValidatedPlacement)
	Events.PlacementMathResolved:Connect(HandleResolvedMath)
end

return table.freeze(PlacementPipeline)
