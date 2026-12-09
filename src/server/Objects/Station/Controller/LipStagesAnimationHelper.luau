--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const PackagesFolder = ReplicatedStorage:WaitForChild("Packages") :: Folder
const CoreFolder = script.Parent.Parent:WaitForChild("Core") :: Folder

-- Libraries --
const Ripple = require(PackagesFolder:WaitForChild("Ripple"))
const LipMath = require(CoreFolder:WaitForChild("LipMath"))
const RampExitRings = require(script.Parent:WaitForChild("RampExitRings"))
const LipStagesColliderHelper = require(script.Parent:WaitForChild("LipStagesColliderHelper"))

-- Configs --
const LIP_DAMPING_RATIO = 0.6
const LIP_FREQUENCY = 1.35

export type LipShape = LipStagesColliderHelper.LipShape
export type HeightLipState = LipStagesColliderHelper.HeightLipState

export type Store = {
	bases: { [Instance]: LipShape },
	animations: { [Instance]: () -> () },
	heightRungs: { [Instance]: number },
	heightLipStates: { [Instance]: HeightLipState },
	heightLipRetargeters: { [Instance]: (number) -> () },
	pendingHeightLip: { [Instance]: BasePart },
}

-- Tables --
const LipStagesAnimationHelper = {}

-- Functions --
-- ============================================================================
-- 1. LIP SPRING ANIMATIONS & HEIGHT-MORPH ADDITIVE BLENDING
-- ============================================================================

--[=[
	Stops any active lip spring animation currently running on a ramp.
	@param StateStore Store -- Shared LipStages state store.
	@param RampInstance Instance -- Mega-ramp instance.
]=]
function LipStagesAnimationHelper.stopAnimation(StateStore: Store, RampInstance: Instance)
	const StopCallback = StateStore.animations[RampInstance]
	if StopCallback then
		StopCallback()
	end
end

--[=[
	Writes combined height-base size plus additive length offset onto a lip undergoing height morphing.
	@param StateStore Store -- Shared LipStages state store.
	@param RampInstance Instance -- Mega-ramp instance.
	@param HeightState HeightLipState -- Active height-morph lip state.
]=]
function LipStagesAnimationHelper.writeHeightLip(
	StateStore: Store,
	RampInstance: Instance,
	HeightState: HeightLipState
)
	if not HeightState.part.Parent then
		return
	end
	const CombinedSize = HeightState.baseSize + Vector3.new(0, 0, HeightState.offset)
	HeightState.part.Size = CombinedSize
	const BaseShape = StateStore.bases[RampInstance]
	if not HeightState.morphing and BaseShape then
		LipStagesColliderHelper.scaleColliders(
			HeightState.part,
			BaseShape,
			CombinedSize.Z,
			HeightState.restoreCollision ~= nil
		)
	end
	RampExitRings.invalidate(RampInstance)
end

--[=[
	Animates an additive lip Z-length delta concurrently while a ramp height morph is in flight.
	@param StateStore Store -- Shared LipStages state store.
	@param RampInstance Instance -- Mega-ramp instance.
	@param LipPart BasePart -- Active lip BasePart.
	@param PlatePart BasePart -- Station plate carrying `LipMorphing`.
	@param RecordedRung number -- Target lip upgrade rung (`0..11`).
	@param OnSettled (Instance) -> () -- Exact refresh callback invoked once settled.
]=]
function LipStagesAnimationHelper.animateHeightLipTo(
	StateStore: Store,
	RampInstance: Instance,
	LipPart: BasePart,
	PlatePart: BasePart,
	RecordedRung: number,
	OnSettled: (Instance) -> ()
)
	const HeightState = StateStore.heightLipStates[RampInstance]
	const BaseShape = StateStore.bases[RampInstance]
	const HeightRung = StateStore.heightRungs[RampInstance]
	if not HeightState or HeightState.part ~= LipPart or not BaseShape or HeightRung == nil then
		return
	end

	const HeightGoalSize = LipMath.goalSize(BaseShape.size, BaseShape.position, HeightRung)
	const LipGoalSize = LipMath.goalSize(BaseShape.size, BaseShape.position, RecordedRung)
	local TargetOffset = LipGoalSize.z - HeightGoalSize.z

	const ExistingRetargeter = StateStore.heightLipRetargeters[RampInstance]
	if ExistingRetargeter then
		ExistingRetargeter(TargetOffset)
		return
	end
	if math.abs(TargetOffset - HeightState.offset) < 1e-3 then
		HeightState.offset = TargetOffset
		LipStagesAnimationHelper.writeHeightLip(StateStore, RampInstance, HeightState)
		return
	end

	const OffsetSpring = Ripple.createSpring(HeightState.offset, {
		dampingRatio = LIP_DAMPING_RATIO,
		frequency = LIP_FREQUENCY,
	})
	PlatePart:SetAttribute("LipMorphing", true)

	local IsActive = true
	local DisconnectChange: (() -> ())? = nil
	local DisconnectComplete: (() -> ())? = nil

	const function Stop()
		if not IsActive then
			return
		end
		IsActive = false
		StateStore.animations[RampInstance] = nil
		StateStore.heightLipRetargeters[RampInstance] = nil
		if DisconnectChange then
			DisconnectChange()
		end
		if DisconnectComplete then
			DisconnectComplete()
		end
		OffsetSpring:destroy()
		const RestoreColliders = HeightState.restoreCollision
		HeightState.restoreCollision = nil
		if RestoreColliders then
			RestoreColliders()
		end
		PlatePart:SetAttribute("LipMorphing", nil)
	end

	StateStore.animations[RampInstance] = Stop
	StateStore.heightLipRetargeters[RampInstance] = function(NewOffset: number)
		TargetOffset = NewOffset
		OffsetSpring:setGoal(NewOffset)
	end

	DisconnectChange = OffsetSpring:onChange(function(Value: any)
		if IsActive then
			HeightState.offset = Value :: number
			LipStagesAnimationHelper.writeHeightLip(StateStore, RampInstance, HeightState)
		end
	end)
	DisconnectComplete = OffsetSpring:onComplete(function()
		HeightState.offset = TargetOffset
		LipStagesAnimationHelper.writeHeightLip(StateStore, RampInstance, HeightState)
		if not HeightState.morphing then
			StateStore.heightLipStates[RampInstance] = nil
			OnSettled(RampInstance)
		end
		Stop()
	end)

	OffsetSpring:setGoal(TargetOffset)
	OffsetSpring:start()
end

--[=[
	Animates a standalone lip Z-length stretch toward `RecordedRung` while suspending collider slabs.
	@param StateStore Store -- Shared LipStages state store.
	@param RampInstance Instance -- Mega-ramp instance.
	@param LipPart BasePart -- Active lip BasePart.
	@param PlatePart BasePart -- Station plate carrying `LipMorphing`.
	@param RecordedRung number -- Target lip upgrade rung (`0..11`).
	@param OnSettled (Instance) -> () -- Exact refresh callback invoked once settled.
]=]
function LipStagesAnimationHelper.animateLipTo(
	StateStore: Store,
	RampInstance: Instance,
	LipPart: BasePart,
	PlatePart: BasePart,
	RecordedRung: number,
	OnSettled: (Instance) -> ()
)
	LipStagesAnimationHelper.stopAnimation(StateStore, RampInstance)
	const BaseShape = StateStore.bases[RampInstance]
	if not BaseShape then
		return
	end

	const GoalPoint = LipMath.goalSize(BaseShape.size, BaseShape.position, RecordedRung)
	const FromSize = LipPart.Size
	const ToSize = Vector3.new(GoalPoint.x, GoalPoint.y, GoalPoint.z)
	if (ToSize - FromSize).Magnitude < 1e-3 then
		OnSettled(RampInstance)
		return
	end

	const SizeSpring = Ripple.createSpring(0, {
		dampingRatio = LIP_DAMPING_RATIO,
		frequency = LIP_FREQUENCY,
	})
	PlatePart:SetAttribute("LipMorphing", true)
	const RestoreColliders = LipStagesColliderHelper.suspendColliders(LipPart)

	local IsActive = true
	local DisconnectChange: (() -> ())? = nil
	local DisconnectComplete: (() -> ())? = nil

	const function Stop()
		if not IsActive then
			return
		end
		IsActive = false
		StateStore.animations[RampInstance] = nil
		if DisconnectChange then
			DisconnectChange()
		end
		if DisconnectComplete then
			DisconnectComplete()
		end
		SizeSpring:destroy()
		RestoreColliders()
		PlatePart:SetAttribute("LipMorphing", nil)
	end

	StateStore.animations[RampInstance] = Stop
	DisconnectChange = SizeSpring:onChange(function(Value: any)
		const Progress = Value :: number
		if IsActive and LipPart.Parent then
			const CurrentSize = FromSize + (ToSize - FromSize) * Progress
			LipPart.Size = CurrentSize
			LipStagesColliderHelper.scaleColliders(LipPart, BaseShape, CurrentSize.Z, ToSize.Z > FromSize.Z)
			RampExitRings.invalidate(RampInstance)
		end
	end)
	DisconnectComplete = SizeSpring:onComplete(function()
		OnSettled(RampInstance)
		Stop()
	end)

	SizeSpring:setGoal(1)
	SizeSpring:start()
end

return table.freeze(LipStagesAnimationHelper)
