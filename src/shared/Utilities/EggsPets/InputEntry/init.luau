--!strict
--!native
--!optimize 2

-- Libraries --
const Events = require(script:WaitForChild("Events"))
const PlacementValidator = require(script:WaitForChild("PlacementValidator"))
const PlacementPipeline = require(script:WaitForChild("PlacementPipeline"))

-- Configs --
export type Disconnect = Events.Disconnect
export type Signal<T> = Events.Signal<T>
export type FootprintBox = Events.FootprintBox
export type PlacementRequest = Events.PlacementRequest
export type PlacementValidatedPayload = Events.PlacementValidatedPayload
export type PlacementRejectedPayload = Events.PlacementRejectedPayload
export type PlacementMathPayload = Events.PlacementMathPayload
export type PlacementEffectPayload = Events.PlacementEffectPayload

-- Tables --
const InputEntry = {
	Events = Events,
	Validator = PlacementValidator,
	Pipeline = PlacementPipeline,
}

-- Functions --

-- ============================================================================
-- 1. EGG PLACEMENT INPUT ENTRYPOINT & SUBSCRIPTIONS
-- ============================================================================

--[=[
	Submits a player egg placement input into the event-driven pipeline.
	Checks whether the player holds an egg and placement is allowed before firing
	`PlacementValidated` -> math (`PlacementMathResolved`) -> effects (`PlacementEffectsTriggered`).
	@param request PlacementRequest -- Input placement request payload.
	@return (boolean, string?) -- True when allowed and dispatched; false and rejection reason otherwise.
]=]
function InputEntry.SubmitEggPlacement(request: PlacementRequest): (boolean, string?)
	PlacementPipeline.Mount()
	Events.PlacementRequested:Fire(request)

	const Allowed: boolean, Reason: string?, ValidatedPayload = PlacementValidator.Check(request)
	if not Allowed or not ValidatedPayload then
		Events.PlacementRejected:Fire({
			request = request,
			reason = Reason or "Rejected",
		})
		return false, Reason or "Rejected"
	end

	Events.PlacementValidated:Fire(ValidatedPayload)
	return true, nil
end

--[=[
	Subscribes a listener invoked when placement math resolves (`PlacementMathResolved`).
	@param callback (PlacementMathPayload) -> () -- Handler receiving computed pose and footprint.
	@return Disconnect -- Unsubscribe callback.
]=]
function InputEntry.OnMathResolved(callback: (PlacementMathPayload) -> ()): Disconnect
	PlacementPipeline.Mount()
	return Events.PlacementMathResolved:Connect(callback)
end

--[=[
	Subscribes a listener invoked after placement math resolves to drive VFX/SFX/world effects.
	@param callback (PlacementEffectPayload) -> () -- Handler receiving resolved effect payload.
	@return Disconnect -- Unsubscribe callback.
]=]
function InputEntry.OnEffectsTriggered(callback: (PlacementEffectPayload) -> ()): Disconnect
	PlacementPipeline.Mount()
	return Events.PlacementEffectsTriggered:Connect(callback)
end

--[=[
	Subscribes a listener invoked when an egg placement attempt is rejected.
	@param callback (PlacementRejectedPayload) -> () -- Handler receiving rejection reason.
	@return Disconnect -- Unsubscribe callback.
]=]
function InputEntry.OnRejected(callback: (PlacementRejectedPayload) -> ()): Disconnect
	return Events.PlacementRejected:Connect(callback)
end

PlacementPipeline.Mount()

return table.freeze(InputEntry)
