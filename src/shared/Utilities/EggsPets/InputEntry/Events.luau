--!strict
--!native
--!optimize 2

-- Configs --
export type Disconnect = () -> ()

export type Signal<T> = {
	Connect: (self: Signal<T>, callback: (T) -> ()) -> Disconnect,
	Once: (self: Signal<T>, callback: (T) -> ()) -> Disconnect,
	Fire: (self: Signal<T>, payload: T) -> (),
	Clear: (self: Signal<T>) -> (),
}

export type FootprintBox = {
	center: Vector2,
	extent: Vector2,
}

export type PlacementRequest = {
	player: Player,
	carriedEgg: Model?,
	isCarrying: boolean,
	patch: BasePart?,
	point: Vector3?,
	bounds: CFrame?,
	size: Vector3?,
	ratio: number?,
	rarity: string?,
	zone: number?,
	mutation: string?,
	existingFootprints: { FootprintBox }?,
	customCheck: (() -> (boolean, string?))?,
}

export type PlacementValidatedPayload = {
	request: PlacementRequest,
	patch: BasePart,
	point: Vector3,
	bounds: CFrame,
	size: Vector3,
	ratio: number,
}

export type PlacementRejectedPayload = {
	request: PlacementRequest,
	reason: string,
}

export type PlacementMathPayload = {
	request: PlacementRequest,
	patch: BasePart,
	point: Vector3,
	localPose: CFrame,
	worldPose: CFrame,
	footprintCenter: Vector2,
	footprintExtent: Vector2,
	groundInset: number,
}

export type PlacementEffectPayload = {
	player: Player,
	carriedEgg: Model?,
	point: Vector3,
	localPose: CFrame,
	worldPose: CFrame,
	rarity: string?,
	zone: number?,
	mutation: string?,
}

-- Local Functions --
const function CreateSignal<T>(): Signal<T>
	const Listeners = {} :: { (T) -> () }

	const SignalObj = {} :: any

	function SignalObj:Connect(callback: (T) -> ()): Disconnect
		table.insert(Listeners, callback)
		local Active = true
		return function()
			if not Active then
				return
			end
			Active = false
			const Index = table.find(Listeners, callback)
			if Index then
				table.remove(Listeners, Index)
			end
		end
	end

	function SignalObj:Once(callback: (T) -> ()): Disconnect
		local Unbind: Disconnect? = nil
		Unbind = SignalObj:Connect(function(payload: T)
			if Unbind then
				Unbind()
				Unbind = nil
			end
			callback(payload)
		end)
		return Unbind :: Disconnect
	end

	function SignalObj:Fire(payload: T)
		const Snapshot = table.clone(Listeners)
		for _, Listener: (T) -> () in ipairs(Snapshot) do
			Listener(payload)
		end
	end

	function SignalObj:Clear()
		table.clear(Listeners)
	end

	return SignalObj :: Signal<T>
end

-- Tables --
const Events = table.freeze({
	CreateSignal = CreateSignal,
	PlacementRequested = CreateSignal() :: Signal<PlacementRequest>,
	PlacementValidated = CreateSignal() :: Signal<PlacementValidatedPayload>,
	PlacementRejected = CreateSignal() :: Signal<PlacementRejectedPayload>,
	PlacementMathResolved = CreateSignal() :: Signal<PlacementMathPayload>,
	PlacementEffectsTriggered = CreateSignal() :: Signal<PlacementEffectPayload>,
})

return Events
