--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UtilitiesFolder = SharedFolder:WaitForChild("Utilities") :: Folder
const CoreFolder = script.Parent.Parent:WaitForChild("Core") :: Folder
const ObjectsFolder = script.Parent.Parent.Parent :: Folder
const ProgressionControllerFolder = ObjectsFolder:WaitForChild("Progression"):WaitForChild("Controller") :: Folder

-- Libraries --
const BoosterCatalog = require(UtilitiesFolder.Flight.Core.BoosterCatalog)
const RunTrace = require(UtilitiesFolder.Flight.Core.RunTrace)
const FlightEnvelope = require(CoreFolder:WaitForChild("FlightEnvelope"))
const Boosters = require(script.Parent:WaitForChild("Boosters"))
const GlideSessionMetricsHelper = require(script.Parent:WaitForChild("GlideSessionMetricsHelper"))
const BossProgress = require(ProgressionControllerFolder:WaitForChild("BossProgress"))

-- Configs --
const BOOSTER_MIN_BURN = 0.1
const FUEL_PUBLISH_INTERVAL = 0.1

type Session = GlideSessionMetricsHelper.Session

-- Tables --
const GlideSessionBoosterHelper = {}

-- Functions --
-- ============================================================================
-- 1. SERVER BOOSTER FUEL ACCOUNTING & FLIGHT HEARTBEAT LOOP
-- ============================================================================

--[=[
	Binds `BoosterUse` input validation, fuel burn envelope accounting, and the per-frame flight sampling Heartbeat.
	@param TargetPlayer Player -- Gliding player.
	@param Character Model -- Active character model.
	@param TargetSession Session -- Active glide session.
	@param SessionsByPlayer { [Player]: Session } -- Authoritative session map.
	@param BoosterUseRemote RemoteEvent -- Session-owned `BoosterUse` RemoteEvent.
	@param BoosterItem BoosterCatalog.Entry? -- Optional equipped booster catalog entry.
	@param OnStopSession (Player, string?) -> () -- Callback terminating the glide session.
	@param OnSampleFlight (Player, Session) -> () -- Callback sampling flight telemetry and swept springs.
]=]
function GlideSessionBoosterHelper.bindBoosterAndHeartbeat(
	TargetPlayer: Player,
	Character: Model,
	TargetSession: Session,
	SessionsByPlayer: { [Player]: Session },
	BoosterUseRemote: RemoteEvent,
	BoosterItem: BoosterCatalog.Entry?,
	OnStopSession: (Player, string?) -> (),
	OnSampleFlight: (Player, Session) -> ()
)
	const SessionFolder = TargetSession.folder
	const RootPart = TargetSession.root
	const Humanoid = TargetSession.humanoid
	const BoosterVisual = TargetSession.boosterVisual
	const BoosterGroup = if BoosterItem then BoosterItem.Group else nil
	const MaxFuelSeconds = if BoosterItem then BoosterItem.FuelSeconds else 0

	local IsHeld = false
	local RemainingFuel = MaxFuelSeconds
	local OneshotFired = false
	local LastFuelPublish = -math.huge
	local LastTransitionTime = -math.huge
	local IsActive = false
	local ActivationSerial = 0
	local FuelAtActivation = MaxFuelSeconds
	local CreditedBonusSpeed = 0
	local LatencyReserved = false

	const function SpendFuel(RequestedSeconds: number)
		const BurnedSeconds = math.min(RemainingFuel, math.max(0, RequestedSeconds))
		RemainingFuel -= BurnedSeconds
		FlightEnvelope.fuel(TargetSession.envelope, TargetSession.boosterMaxSpeed, BurnedSeconds)
		FlightEnvelope.advance(TargetSession.envelope, os.clock())
		CreditedBonusSpeed = FlightEnvelope.boosterSpool(
			TargetSession.envelope,
			TargetSession.boosterMaxSpeed,
			FuelAtActivation - RemainingFuel,
			CreditedBonusSpeed
		)
	end

	const function SetBoosterActive(NextActive: boolean)
		if IsActive == NextActive then
			return
		end
		if NextActive then
			FlightEnvelope.advance(TargetSession.envelope, os.clock())
			if not LatencyReserved then
				FlightEnvelope.fuel(TargetSession.envelope, TargetSession.boosterMaxSpeed, 1)
				LatencyReserved = true
			end
			CreditedBonusSpeed = 0
			FuelAtActivation = RemainingFuel
			ActivationSerial += 1
			SessionFolder:SetAttribute("BoosterActivation", ActivationSerial)
		else
			SpendFuel(math.max(0, BOOSTER_MIN_BURN - (FuelAtActivation - RemainingFuel)))
		end

		IsActive = NextActive
		SessionFolder:SetAttribute("BoosterSpeed", if NextActive and BoosterItem then BoosterItem.BoostSpeed else 0)
		if NextActive then
			BossProgress.onboardingEvent(TargetPlayer, "BoosterActivated")
		end
		SessionFolder:SetAttribute(
			"BoosterFuelFraction",
			if MaxFuelSeconds > 0 then RemainingFuel / MaxFuelSeconds else 0
		)
		LastFuelPublish = os.clock()
		if BoosterVisual and BoosterVisual.Parent then
			Boosters.setActive(BoosterVisual, NextActive)
		end
		if RunTrace.enabled() then
			RunTrace.write(
				TargetPlayer,
				"glide.booster.active",
				{ active = NextActive, group = BoosterGroup, fuelSeconds = RemainingFuel }
			)
		end
	end

	const function IsBoosterValid(): boolean
		return SessionsByPlayer[TargetPlayer] == TargetSession
			and TargetPlayer.Parent == Players
			and TargetPlayer.Character == Character
			and Humanoid.Health > 0
			and TargetSession.metrics ~= nil
			and not TargetSession.metrics.invalid
			and not TargetSession.metrics.finished
			and SessionFolder.Parent == RootPart
			and RootPart.Parent == Character
			and RootPart:FindFirstChild("SledRiderWeld") == nil
			and BoosterVisual ~= nil
			and BoosterVisual.Parent == Character
			and BoosterItem ~= nil
	end

	TargetSession.cleanup:Add(BoosterUseRemote.OnServerEvent:Connect(function(Sender: Player, RawPressed: any)
		if Sender ~= TargetPlayer or type(RawPressed) ~= "boolean" or not IsBoosterValid() then
			if RunTrace.enabled() then
				RunTrace.write(
					TargetPlayer,
					"glide.booster.rejected",
					{ sender = Sender.UserId, value = RawPressed, reason = "invalid owner, input or booster state" }
				)
			end
			return
		end
		if RunTrace.enabled() then
			RunTrace.write(
				TargetPlayer,
				"glide.booster.input",
				{ pressed = RawPressed, fuelSeconds = RemainingFuel, group = BoosterGroup }
			)
		end
		if not RawPressed then
			IsHeld = false
			if BoosterGroup == "Regular" then
				SetBoosterActive(false)
			end
			return
		end

		const Now = os.clock()
		if RemainingFuel <= 0 or IsHeld or (BoosterGroup == "Oneshot" and OneshotFired) then
			if RunTrace.enabled() then
				RunTrace.write(
					TargetPlayer,
					"glide.booster.rejected",
					{ reason = "depleted, already held or fired", fuelSeconds = RemainingFuel, held = IsHeld }
				)
			end
			return
		end

		IsHeld = true
		if Now - LastTransitionTime < BOOSTER_MIN_BURN then
			return
		end
		LastTransitionTime = Now
		if BoosterGroup == "Oneshot" then
			OneshotFired = true
		end
		SetBoosterActive(true)
	end))

	TargetSession.cleanup:Add(RunService.Heartbeat:Connect(function(DeltaTime: number)
		if
			Humanoid.Health <= 0
			or TargetPlayer.Character ~= Character
			or RootPart.Parent ~= Character
			or TargetPlayer.Parent ~= Players
		then
			OnStopSession(TargetPlayer, "flight lifetime ended")
			return
		end
		if not IsBoosterValid() then
			IsHeld = false
			SetBoosterActive(false)
			OnSampleFlight(TargetPlayer, TargetSession)
			return
		end

		if IsActive and RemainingFuel > 0 then
			SpendFuel(DeltaTime)
			if RemainingFuel == 0 then
				SetBoosterActive(false)
			elseif os.clock() - LastFuelPublish >= FUEL_PUBLISH_INTERVAL then
				LastFuelPublish = os.clock()
				SessionFolder:SetAttribute("BoosterFuelFraction", RemainingFuel / MaxFuelSeconds)
			end
		end

		OnSampleFlight(TargetPlayer, TargetSession)

		if BoosterGroup == "Regular" and IsHeld and not IsActive and RemainingFuel > 0 and IsBoosterValid() then
			const Now = os.clock()
			if Now - LastTransitionTime >= BOOSTER_MIN_BURN then
				LastTransitionTime = Now
				SetBoosterActive(true)
			end
		end
	end))
end

return table.freeze(GlideSessionBoosterHelper)
