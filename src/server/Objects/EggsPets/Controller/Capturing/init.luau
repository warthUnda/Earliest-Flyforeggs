--!strict
--!native
--!optimize 2

-- Libraries --
const WalkHelper = require(script:WaitForChild("NestCaptureWalkHelper"))
const SequenceHelper = require(script:WaitForChild("NestCaptureSequenceHelper"))

-- Configs --
type SequenceContext = SequenceHelper.SequenceContext

-- Tables --
const Capturing = {}

-- Functions --

-- ============================================================================
-- 1. CAPTURE SEQUENCE ACTIVATION CHAIN
-- ============================================================================

--[=[
	Activates the full nest-capture sequence by chaining reservation, automated approach walk,
	arrival celebration, and Cover/Teleport/Reveal station return.

	@param Context SequenceContext -- Shared NestCapture sequence state.
	@param HasPendingRewards boolean -- True when player already holds pendingFusion or pendingApex.
	@param TargetPlayer Player -- Landed player.
	@param LandingPosition Vector3 -- World landing position.
	@param GroundY number -- World landing ground Y.
	@param Teleport (number?) -> boolean -- Ride station teleport callback.
	@return boolean -- True when a nearby nest was reserved and the sequence started.
]=]
function Capturing.ActivateSequence(
	Context: SequenceContext,
	HasPendingRewards: boolean,
	TargetPlayer: Player,
	LandingPosition: Vector3,
	GroundY: number,
	Teleport: (number?) -> boolean
): boolean
	const ActiveCapture, ReservedNest, Character, Root, Humanoid = WalkHelper.ReserveApproach(
		Context,
		HasPendingRewards,
		TargetPlayer,
		LandingPosition,
		GroundY
	)
	if not ActiveCapture or not ReservedNest or not Character or not Root or not Humanoid then
		return false
	end

	task.spawn(function()
		const Arrived: boolean, FallbackReturn: boolean = WalkHelper.RunApproach(
			Context,
			TargetPlayer,
			ActiveCapture,
			ReservedNest,
			Character,
			Root,
			Humanoid,
			LandingPosition,
			GroundY
		)
		if not Arrived then
			Context.cancelPending(TargetPlayer, ActiveCapture)
			if
				FallbackReturn
				and TargetPlayer.Character == Character
				and Humanoid.Health > 0
				and SequenceHelper.Celebrate(Context, TargetPlayer, 2.5, true)
			then
				SequenceHelper.ReturnToStation(Context, TargetPlayer, Teleport)
			end
			return
		end

		if
			not SequenceHelper.Celebrate(Context, TargetPlayer, 2)
			or Context.pending[TargetPlayer] ~= ActiveCapture
			or TargetPlayer.Parent == nil
			or TargetPlayer.Character ~= ActiveCapture.character
			or Humanoid.Health <= 0
		then
			Context.cancelPending(TargetPlayer, ActiveCapture)
			return
		end

		SequenceHelper.ReturnToStation(Context, TargetPlayer, Teleport)
	end)

	return true
end

return table.freeze(Capturing)
