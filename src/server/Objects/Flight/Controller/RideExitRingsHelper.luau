--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UtilitiesFolder = SharedFolder:WaitForChild("Utilities") :: Folder
const ObjectsFolder = script.Parent.Parent.Parent :: Folder
const StationControllerFolder = ObjectsFolder:WaitForChild("Station"):WaitForChild("Controller") :: Folder

-- Libraries --
const RingCrossingMath = require(UtilitiesFolder.Flight.Core.RingCrossingMath)
const RunTrace = require(UtilitiesFolder.Flight.Core.RunTrace)
const DashPanels = require(StationControllerFolder:WaitForChild("DashPanels"))
const RampExitRings = require(StationControllerFolder:WaitForChild("RampExitRings"))
const GlideSession = require(script.Parent:WaitForChild("GlideSession"))
const RideStoreHelper = require(script.Parent:WaitForChild("RideStoreHelper"))

-- Configs --
export type BoostTrackState = {
	dashCount: number,
	boosterCount: number,
	boosterFired: boolean,
	boosterPrev: Vector3,
	boostCount: number,
	firedZones: { boolean },
	exitRings: { RampExitRings.Ring },
	exitCrossings: { RingCrossingMath.State },
	exitAwarded: { [number]: boolean },
	exitBodyMargin: number,
	exitSeedPending: boolean,
}

-- Tables --
const RideExitRingsHelper = {}

-- Functions --
-- ============================================================================
-- 1. RAMP EXIT RING SNAPSHOTS, SWEPT CROSSINGS & BOOST AWARDS
-- ============================================================================

--[=[
	Snapshots earned dash panels and exit rings at slide launch and arms initial crossing states.
	@param TargetPlayer Player -- Launching player.
	@param RampModel Model -- Active mega-ramp model.
	@param SledPart BasePart -- Launching sled root part.
	@return BoostTrackState -- Armed boost and exit-ring tracking state.
]=]
function RideExitRingsHelper.createState(TargetPlayer: Player, RampModel: Model, SledPart: BasePart): BoostTrackState
	const DashCount = DashPanels.countOf(RampModel)
	const ExitRings = RampExitRings.snapshot(RampModel, DashCount)
	const ExitCrossings = {} :: { RingCrossingMath.State }
	const LaunchChar = TargetPlayer.Character
	const LaunchRoot = if LaunchChar then LaunchChar:FindFirstChild("HumanoidRootPart") else nil
	const BodyMargin = if LaunchRoot and LaunchRoot:IsA("BasePart") then LaunchRoot.Size.Magnitude * 0.5 else 0

	for Index: number, RingItem: RampExitRings.Ring in ipairs(ExitRings) do
		const Crossing = RingCrossingMath.newState()
		ExitCrossings[Index] = Crossing
		if LaunchRoot and LaunchRoot:IsA("BasePart") then
			const LocalPos = RingItem.frame:PointToObjectSpace(LaunchRoot.Position)
			const OpenRad = RingCrossingMath.openingRadius(RingItem.size, BodyMargin)
			RingCrossingMath.advance(Crossing, LocalPos, RingItem.size.X * 0.5, BodyMargin, OpenRad, true)
		end
		if RunTrace.enabled() then
			RunTrace.write(TargetPlayer, "ride.exit_ring.armed", {
				ringId = RingItem.id,
				frame = RingItem.frame,
				size = RingItem.size,
				speed = RingCrossingMath.RAMP_BOOST_SPEED,
			})
		end
	end

	return {
		dashCount = DashCount,
		boosterCount = math.min(DashCount, 3),
		boosterFired = false,
		boosterPrev = SledPart.Position,
		boostCount = 0,
		firedZones = { false, false, false, false, false },
		exitRings = ExitRings,
		exitCrossings = ExitCrossings,
		exitAwarded = {},
		exitBodyMargin = BodyMargin,
		exitSeedPending = false,
	}
end

--[=[
	Advances swept exit-ring crossing trackers for the rider's current `HumanoidRootPart`.
	@param TargetPlayer Player -- Active rider.
	@param TrackState BoostTrackState -- Boost and exit-ring tracker state.
	@param IsReleased boolean -- True after sled detachment.
	@param IsLatched boolean -- True after takeoff latch.
	@return BasePart? -- Verified `HumanoidRootPart` if present.
]=]
function RideExitRingsHelper.advanceExitRings(
	TargetPlayer: Player,
	TrackState: BoostTrackState,
	IsReleased: boolean,
	IsLatched: boolean
): BasePart?
	const Character = TargetPlayer.Character
	const RootCandidate = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
	if not RootCandidate or not RootCandidate:IsA("BasePart") then
		return nil
	end

	const MarginArg = if IsReleased then nil else TrackState.exitBodyMargin
	for Index: number, RingItem: RampExitRings.Ring in ipairs(TrackState.exitRings) do
		const LocalPos = RingItem.frame:PointToObjectSpace(RootCandidate.Position)
		const OpenRad = RingCrossingMath.openingRadius(RingItem.size, MarginArg)
		const DidCross = RingCrossingMath.advance(
			TrackState.exitCrossings[Index],
			LocalPos,
			RingItem.size.X * 0.5,
			TrackState.exitBodyMargin,
			OpenRad,
			true
		)
		if DidCross and RunTrace.enabled() then
			RunTrace.write(TargetPlayer, "ride.exit_ring.crossed", {
				ringId = RingItem.id,
				latched = IsLatched,
				released = IsReleased,
				position = RootCandidate.Position,
			})
		end
	end
	return RootCandidate
end

--[=[
	Awards speed boosts for crossed ramp exit rings during both pre-release and released gliding phases.
	@param TargetPlayer Player -- Gliding player.
	@param SledPart BasePart -- Active or recently detached sled part.
	@param RingRoot BasePart? -- Current character `HumanoidRootPart`.
	@param TrackState BoostTrackState -- Boost and exit-ring tracking state.
	@param IsReleased boolean -- True once rider has detached into `GlideSession`.
]=]
function RideExitRingsHelper.stepExitRingAwards(
	TargetPlayer: Player,
	SledPart: BasePart,
	RingRoot: BasePart?,
	TrackState: BoostTrackState,
	IsReleased: boolean
)
	if not RingRoot or RideStoreHelper.RunsAtom()[TargetPlayer] ~= "gliding" then
		return
	end
	for Index: number, RingItem: RampExitRings.Ring in ipairs(TrackState.exitRings) do
		const Crossing = TrackState.exitCrossings[Index]
		const FarFaceX = RingItem.size.X * 0.5 + TrackState.exitBodyMargin
		const LocalPos = RingItem.frame:PointToObjectSpace(RingRoot.Position)
		const ActiveVel = if IsReleased then RingRoot.AssemblyLinearVelocity else SledPart.AssemblyLinearVelocity
		if Crossing.passed and not TrackState.exitAwarded[Index] and LocalPos.X >= FarFaceX and ActiveVel:Dot(RingItem.frame.RightVector) > 0 then
			local WasAwarded = false
			const SpeedBefore = ActiveVel.Magnitude
			if IsReleased then
				WasAwarded = GlideSession.boost(
					TargetPlayer,
					RingRoot,
					RingItem.id,
					RingCrossingMath.RAMP_BOOST_SPEED,
					false,
					RingItem.rolls == 3,
					RingItem.rolls
				)
			elseif SpeedBefore > 1e-3 then
				SledPart:ApplyImpulse(ActiveVel.Unit * RingCrossingMath.RAMP_BOOST_SPEED * SledPart.AssemblyMass)
				TrackState.exitSeedPending = true
				WasAwarded = true
			end

			if WasAwarded then
				TrackState.exitAwarded[Index] = true
				if RunTrace.enabled() then
					RunTrace.write(TargetPlayer, "ride.exit_ring.boost", {
						ringId = RingItem.id,
						speed = RingCrossingMath.RAMP_BOOST_SPEED,
						phase = if IsReleased then "released" else "attached",
						before = SpeedBefore,
						seedPending = TrackState.exitSeedPending,
						position = RingRoot.Position,
					})
				end
			end
		end
	end
end

return table.freeze(RideExitRingsHelper)
