--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UtilitiesFolder = SharedFolder:WaitForChild("Utilities") :: Folder
const ObjectsFolder = script.Parent.Parent.Parent :: Folder
const EggsPetsControllerFolder = ObjectsFolder:WaitForChild("EggsPets"):WaitForChild("Controller") :: Folder
const ProgressionControllerFolder = ObjectsFolder:WaitForChild("Progression"):WaitForChild("Controller") :: Folder

-- Libraries --
const SystemsConfigs = require(SharedFolder:WaitForChild("SystemsConfigs"))
const LandingGround = require(UtilitiesFolder.Flight.Core.LandingGround)
const RunTrace = require(UtilitiesFolder.Flight.Core.RunTrace)
const GlideSession = require(script.Parent:WaitForChild("GlideSession"))
const RideStoreHelper = require(script.Parent:WaitForChild("RideStoreHelper"))
const RideGeometryHelper = require(script.Parent:WaitForChild("RideGeometryHelper"))
const NestCapture = require(EggsPetsControllerFolder:WaitForChild("NestCapture"))
const ApexBirds = require(EggsPetsControllerFolder:WaitForChild("ApexBirds"))
const BossProgress = require(ProgressionControllerFolder:WaitForChild("BossProgress"))

-- Configs --
const COURSE_FINISH = SystemsConfigs.CourseLayout.Finish
const TOUCH_ARM_DISTANCE = 12

export type LandingTracker = {
	controlBack: boolean,
	touchArmed: boolean,
	step: (number) -> (),
	cleanup: () -> (),
}

-- Tables --
const RideLandingHelper = {}

-- Functions --
-- ============================================================================
-- 1. COURSE-END, TOUCH & SWEPT LANDING DETECTION & NEST CAPTURE HANDOFF
-- ============================================================================

--[=[
	Creates a per-ride landing detector managing course-end clamping, touch arming, ground sweeps, and settlement.
	@param TargetPlayer Player -- Gliding player.
	@param TraceId any -- Active `RunTraceId` snapshot.
	@param TraceRunId number? -- Active run ID snapshot.
	@param SledPart BasePart -- Released sled debris part to exclude from landing contacts.
	@param OnReturnToStation (Player, number, number?) -> boolean -- Station return callback handed to `NestCapture`.
	@return LandingTracker -- Stateful landing stepper and cleanup controller.
]=]
function RideLandingHelper.createTracker(
	TargetPlayer: Player,
	TraceId: any,
	TraceRunId: number?,
	SledPart: BasePart,
	OnReturnToStation: (Player, number, number?) -> boolean
): LandingTracker
	local GroundedRoot: BasePart? = nil
	local PreviousRiderPos: Vector3? = nil
	local LandingParts = {} :: { Instance }
	local RiderParams: RaycastParams? = nil
	local SpringFolder: Instance? = nil
	local TouchConnection: RBXScriptConnection? = nil
	local TouchRoot: BasePart? = nil

	const Tracker: LandingTracker = {
		controlBack = false,
		touchArmed = false,
		step = function(_Dt: number) end,
		cleanup = function() end,
	}

	const function DisconnectTouch()
		if TouchConnection then
			TouchConnection:Disconnect()
			TouchConnection = nil
		end
		TouchRoot = nil
	end

	const function ReleaseGroundedRoot()
		const AnchoredRoot = GroundedRoot
		GroundedRoot = nil
		if AnchoredRoot and AnchoredRoot.Parent and AnchoredRoot.Anchored then
			AnchoredRoot.Anchored = false
			if AnchoredRoot:IsDescendantOf(Workspace) then
				AnchoredRoot:SetNetworkOwnershipAuto()
			end
		end
	end

	const function CompleteLanding(GroundY: number, Cause: string, GroundHit: RaycastResult, OverrideLandingPos: Vector3?)
		if RunTrace.enabled() then
			RunTrace.write(TargetPlayer, "ride.landing.detected", {
				groundY = GroundY,
				cause = Cause,
				hit = GroundHit.Instance,
				position = GroundHit.Position,
				normal = GroundHit.Normal,
				alreadyLanded = Tracker.controlBack,
				traceId = TraceId,
				runId = TraceRunId,
				state = RunTrace.snapshot(TargetPlayer),
			})
		end
		if Tracker.controlBack then
			return
		end

		const CurrentChar = TargetPlayer.Character
		const CurrentHumanoid = if CurrentChar then CurrentChar:FindFirstChildOfClass("Humanoid") else nil
		if
			TargetPlayer.Parent ~= Players
			or TraceRunId == nil
			or RideStoreHelper.RunIds[TargetPlayer] ~= TraceRunId
			or RideStoreHelper.RunsAtom()[TargetPlayer] ~= "gliding"
			or not CurrentHumanoid
			or CurrentHumanoid.Health <= 0
		then
			return
		end

		ApexBirds.CheckRangeAndApply()
		Tracker.controlBack = true

		const RunStats, TargetDistance = GlideSession.finish(TargetPlayer, TraceRunId)
		if RunStats and TargetDistance then
			BossProgress.settleRun(TargetPlayer, TraceRunId, RunStats, TargetDistance)
		end

		DisconnectTouch()
		RideStoreHelper.setPhase(TargetPlayer, "landed")

		const Character = TargetPlayer.Character
		const RootPart = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
		const Humanoid = if Character then Character:FindFirstChildOfClass("Humanoid") else nil
		local FacingHeading = Vector3.zAxis

		if RootPart and RootPart:IsA("BasePart") and RootPart:IsDescendantOf(Workspace) then
			const LinearVel = RootPart.AssemblyLinearVelocity
			local FlatDir = Vector3.new(LinearVel.X, 0, LinearVel.Z)
			if FlatDir.Magnitude < 0.01 then
				const UpForward = RootPart.CFrame.UpVector
				FlatDir = Vector3.new(UpForward.X, 0, UpForward.Z)
			end
			if FlatDir.Magnitude > 0.01 then
				FacingHeading = FlatDir.Unit
			end
			RootPart:SetNetworkOwner(nil)
			RootPart.AssemblyLinearVelocity, RootPart.AssemblyAngularVelocity = Vector3.zero, Vector3.zero
		end

		const RestoreControl = RideStoreHelper.Restorers[TargetPlayer]
		if RestoreControl then
			RestoreControl()
		end

		const LandingRunId = RideStoreHelper.RunIds[TargetPlayer]
		if not LandingRunId or not Character or not RootPart or not RootPart:IsA("BasePart") or not Humanoid then
			return
		end

		const DestinationXZ = OverrideLandingPos or RootPart.Position
		const StandingPos = Vector3.new(
			DestinationXZ.X,
			GroundY + LandingGround.standHeight(Character, RootPart, Humanoid),
			DestinationXZ.Z
		)
		RootPart.Anchored = true
		RootPart.CFrame = CFrame.lookAt(StandingPos, StandingPos + FacingHeading)
		GroundedRoot = RootPart
		NestCapture.landed(TargetPlayer)

		const CapturedCharacter = Character
		task.defer(function()
			if RideStoreHelper.RunsAtom()[TargetPlayer] ~= "landed" or RideStoreHelper.RunIds[TargetPlayer] ~= LandingRunId or TargetPlayer.Character ~= CapturedCharacter then
				return
			end
			const function ReturnFromLanding(DestinationBerth: number?): boolean
				if RideStoreHelper.RunsAtom()[TargetPlayer] ~= "landed" or TargetPlayer.Character ~= CapturedCharacter then
					return false
				end
				return OnReturnToStation(TargetPlayer, LandingRunId, DestinationBerth)
			end

			const PlayerData = BossProgress.dataOf(TargetPlayer)
			const HasPendingApex = PlayerData ~= nil and PlayerData.EggPets.pendingApex ~= nil
			const CaptureStarted = RunStats ~= nil
				and TargetDistance ~= nil
				and not HasPendingApex
				and NestCapture.begin(TargetPlayer, StandingPos, GroundY, ReturnFromLanding)
			if CaptureStarted then
				GroundedRoot = nil
			elseif NestCapture.celebrate(TargetPlayer, 2.5, true) then
				NestCapture.returnToStation(TargetPlayer, ReturnFromLanding)
			end
		end)
	end

	Tracker.step = function(DeltaTime: number)
		if Tracker.controlBack then
			return
		end
		const Character = TargetPlayer.Character
		const RootPart = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
		if not Character or not RootPart or not RootPart:IsA("BasePart") then
			return
		end

		SpringFolder = SpringFolder or Workspace:FindFirstChild("SpawnedSprings")
		if RiderParams == nil then
			const ExcludedList: { Instance } = { Character, SledPart }
			if SpringFolder then
				table.insert(ExcludedList, SpringFolder)
			end
			const Params = RideGeometryHelper.groundParams(ExcludedList)
			Params.RespectCanCollide = true
			RiderParams = Params
		end
		const ActiveParams = assert(RiderParams, "Landing raycast parameters were not initialized")

		if RootPart.Position.X <= COURSE_FINISH.X + 48 then
			const ClampedZ = math.clamp(RootPart.Position.Z, COURSE_FINISH.Z - 1384, COURSE_FINISH.Z + 1384)
			const ClampedPos = Vector3.new(COURSE_FINISH.X + 64, RootPart.Position.Y, ClampedZ)
			const EndGround = Workspace:Raycast(
				Vector3.new(ClampedPos.X, math.max(ClampedPos.Y, 64), ClampedPos.Z),
				Vector3.new(0, -math.max(ClampedPos.Y + 1024, 12000), 0),
				ActiveParams
			)
			if EndGround and EndGround.Normal.Y > 0.5 then
				CompleteLanding(EndGround.Position.Y, "course end", EndGround, ClampedPos)
				return
			end
		end

		if TouchRoot ~= RootPart then
			DisconnectTouch()
			TouchRoot, PreviousRiderPos, LandingParts = RootPart, RootPart.Position, Character:GetChildren()
		end
		if not Tracker.touchArmed and (SledPart.Parent == nil or (RootPart.Position - SledPart.Position).Magnitude > TOUCH_ARM_DISTANCE) then
			Tracker.touchArmed = true
		end

		if Tracker.touchArmed and TouchRoot == RootPart and not TouchConnection then
			TouchConnection = RootPart.Touched:Connect(function(HitPart: BasePart)
				const ValidWorldTouch = HitPart.CanCollide
					and HitPart ~= SledPart
					and not HitPart:IsDescendantOf(Character)
					and (not SpringFolder or not HitPart:IsDescendantOf(SpringFolder))
				if ValidWorldTouch then
					const GroundHit = LandingGround.contact(RootPart, PreviousRiderPos or RootPart.Position, LandingParts, 0, ActiveParams)
					if GroundHit then
						CompleteLanding(GroundHit.Position.Y, "touch", GroundHit, nil)
					end
				end
			end)
		end

		const FallSpeed = -RootPart.AssemblyLinearVelocity.Y
		if FallSpeed >= 0 then
			const StepTravel = FallSpeed * math.max(DeltaTime, 0)
			const SweptHit = LandingGround.contact(RootPart, PreviousRiderPos or RootPart.Position, LandingParts, StepTravel, ActiveParams)
			if SweptHit then
				CompleteLanding(SweptHit.Position.Y, "sweep", SweptHit, nil)
			end
		end
		PreviousRiderPos = RootPart.Position
	end

	Tracker.cleanup = function()
		ReleaseGroundedRoot()
		DisconnectTouch()
	end
	return Tracker
end

return table.freeze(RideLandingHelper)
