--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const LocalPlayer = Players.LocalPlayer :: Player

-- Libraries --
const GlideMath = require(ReplicatedStorage.Shared.Utilities.Flight.Core.GlideMath)
const LandingGround = require(ReplicatedStorage.Shared.Utilities.Flight.Core.LandingGround)
const RunTrace = require(ReplicatedStorage.Shared.Utilities.Flight.Core.RunTrace)
const SpringContact = require(ReplicatedStorage.Shared.Utilities.Flight.Core.SpringContact)
const GlideTypesHelper = require(script.Parent.GlideTypesHelper)

-- Configs --
const LANDING_GRACE = GlideMath.Tuning.LandingGrace
const SPRING_COOLDOWN = SpringContact.Cooldown
const SPRING_PREDICTION_TIMEOUT = GlideTypesHelper.SPRING_PREDICTION_TIMEOUT

-- Tables --
const GlideContactHelper = {}

-- Functions --
-- ============================================================================
-- 1. SPRING PREDICTION, RECONCILIATION & LANDING RESOLUTION
-- ============================================================================

--[=[
	Levels pitch, bank, and angular rates upon hitting a spring platform without discarding target heading.
	@param Current GlideTypesHelper.Flight -- Active client flight state.
]=]
function GlideContactHelper.LevelForSpring(Current: GlideTypesHelper.Flight)
	Current.springLastAt = os.clock()
	Current.springImpact = true
	Current.attitude.pitch = 0
	Current.attitude.bank = 0
	Current.attitude.rollRate = 0
	Current.attitude.yawRate = 0
	Current.cameraBank = 0
end

--[=[
	Reconciles replicated SpringBounce attributes and pending spring timeout/ownership in PreSimulation.
	@param Current GlideTypesHelper.Flight -- Active client flight state.
	@param Session Folder -- Replicated GlideSession folder.
]=]
function GlideContactHelper.ReconcileSpringState(Current: GlideTypesHelper.Flight, Session: Folder)
	const SpringBounce = Session:GetAttribute("SpringBounce")
	local Pending = Current.pendingSpring
	const IsBounceVector = typeof(SpringBounce) == "Vector2" or typeof(SpringBounce) == "Vector3"

	if IsBounceVector and (SpringBounce :: Vector3).X > Current.springBounceSerial then
		const BounceVec = SpringBounce :: any
		Current.springBounceSerial = BounceVec.X
		const SpringId = if typeof(SpringBounce) == "Vector3" then SpringBounce.Z else nil
		const WasPredicted = SpringId ~= nil and Current.usedSprings[SpringId] == true
		if SpringId then
			Current.usedSprings[SpringId] = true
		end
		if WasPredicted then
			if Pending and Pending.id == SpringId then
				Current.springVelocity = math.max(Current.springVelocity or 0, Pending.velocity)
				Current.pendingSpring = nil
				Pending = nil
			end
		else
			Current.springVelocity = math.max(Current.springVelocity or 0, BounceVec.Y)
			GlideContactHelper.LevelForSpring(Current)
		end

		if RunTrace.enabled() then
			const EventName = if WasPredicted then "glide.client.spring_confirmed" else "glide.client.spring_applied"
			RunTrace.write(
				LocalPlayer,
				EventName,
				{ serial = BounceVec.X, upwardSpeed = BounceVec.Y, springId = SpringId, predicted = WasPredicted }
			)
		end
	end

	if Pending then
		const Consumer = Pending.sensor:GetAttribute("SpringConsumedBy")
		if Consumer == LocalPlayer.UserId then
			Current.springVelocity = math.max(Current.springVelocity or 0, Pending.velocity)
			Current.pendingSpring = nil
		elseif Consumer ~= nil or os.clock() >= Pending.expiresAt then
			if RunTrace.enabled() then
				RunTrace.write(LocalPlayer, "glide.client.spring_prediction_rejected", {
					springId = Pending.id,
					reason = if Consumer ~= nil then "other player" else "timeout",
				})
			end
			Current.pendingSpring = nil
		end
	end
end

--[=[
	Sweeps the completed post-simulation motion segment for unconsumed spring sensors and predicts upward launch.
	@param Current GlideTypesHelper.Flight -- Active client flight state.
	@param DeltaTime number -- Simulation step delta time in seconds.
]=]
function GlideContactHelper.PredictSpring(Current: GlideTypesHelper.Flight, DeltaTime: number)
	if
		Current.touchingGround
		or not Current.velocity.Enabled
		or os.clock() - Current.springLastAt < SPRING_COOLDOWN
	then
		return
	end

	const Root = Current.root
	const Position = Root.Position
	const Velocity = Root.AssemblyLinearVelocity
	const Intended = Current.velocity.VectorVelocity
	const Diameter = Root.Size.Magnitude
	const Travel = (Position - Current.previousPosition).Magnitude
	if not (Travel <= math.max(Velocity.Magnitude, Intended.Magnitude) * DeltaTime + Diameter) then
		return
	end

	const Sensor, Contact = SpringContact.find(Current.previousPosition, Position, Diameter / 2, Current.usedSprings)
	if not Sensor or not Contact or Sensor:GetAttribute("SpringConsumedBy") ~= nil then
		return
	end

	const ForwardSpeed = Vector3.new(Velocity.X, 0, Velocity.Z).Magnitude
	const Rise = Contact.Y * GlideMath.springHeightMultiplier(ForwardSpeed)
	const UpwardSpeed = GlideMath.springLaunchSpeed(Rise, Workspace.Gravity * Current.stats.Gravity)

	Current.usedSprings[Contact.X] = true
	GlideContactHelper.LevelForSpring(Current)
	Current.pendingSpring = {
		id = Contact.X,
		sensor = Sensor,
		velocity = UpwardSpeed,
		expiresAt = Current.springLastAt + SPRING_PREDICTION_TIMEOUT,
	}

	const Vertical = math.max(Current.springVelocity or 0, UpwardSpeed)
	Root.AssemblyLinearVelocity = Vector3.new(Velocity.X, Vertical, Velocity.Z)
	Current.velocity.VectorVelocity = Vector3.new(Intended.X, Vertical, Intended.Z)

	const HintRemote = Current.session:FindFirstChild("SpringContact")
	if HintRemote and HintRemote:IsA("RemoteEvent") then
		HintRemote:FireServer(Sensor)
	end
	if RunTrace.enabled() then
		RunTrace.write(
			LocalPlayer,
			"glide.client.spring_applied",
			{ springId = Contact.X, upwardSpeed = UpwardSpeed, predicted = true }
		)
	end
end

--[=[
	Probes ground contact in PostSimulation and arrests downward motion cleanly on touchdown.
	@param Current GlideTypesHelper.Flight -- Active client flight state.
]=]
function GlideContactHelper.ResolveLanding(Current: GlideTypesHelper.Flight)
	const Character = Current.character
	const Root = Current.root
	const DebrisValue = Current.debris.Value
	const FallSpeed = math.max(-Root.AssemblyLinearVelocity.Y, -Current.velocity.VectorVelocity.Y)

	if Current.age >= LANDING_GRACE and FallSpeed >= 0 then
		const Parameters = Current.landingRay
		const SpringsFolder = Workspace:FindFirstChild("SpawnedSprings")
		if Current.landingDebris ~= DebrisValue or Current.landingSprings ~= SpringsFolder then
			const Excluded: { Instance } = { Character }
			if DebrisValue then
				table.insert(Excluded, DebrisValue)
			end
			if SpringsFolder then
				table.insert(Excluded, SpringsFolder)
			end
			Parameters.FilterDescendantsInstances = Excluded
			Current.landingDebris = DebrisValue
			Current.landingSprings = SpringsFolder
		end

		const Travel = 0
		const GroundHit, Clearance = LandingGround.contact(
			Root,
			Current.previousPosition,
			Current.landingParts,
			Travel,
			Parameters
		)
		if GroundHit then
			if not Current.touchingGround and RunTrace.enabled() then
				RunTrace.write(LocalPlayer, "glide.client.landing_predicted", {
					traceId = Current.traceId or false,
					runId = Current.runId,
					clearance = Clearance,
					travel = Travel,
					age = Current.age,
					hit = GroundHit.Instance,
					position = GroundHit.Position,
					normal = GroundHit.Normal,
					state = RunTrace.snapshot(LocalPlayer, Root),
				})
			end
			Root.CFrame += Vector3.yAxis * (GroundHit.Position.Y + Clearance - Root.Position.Y)
			Root.AssemblyLinearVelocity = Vector3.zero
			Root.AssemblyAngularVelocity = Vector3.zero
			Current.velocity.VectorVelocity = Vector3.zero
			Current.velocity.Enabled = true
			Current.orientation.Enabled = false
			Current.previousPosition = Root.Position
			Current.touchingGround = true
			return
		end
	end

	Current.touchingGround = false
	Current.previousPosition = Root.Position
end

return GlideContactHelper
