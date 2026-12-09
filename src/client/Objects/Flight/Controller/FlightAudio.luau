--!strict
--!native
--!optimize 2

-- Services --
const ContentProvider = game:GetService("ContentProvider") :: ContentProvider
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Libraries --
const BoosterCatalog = require(ReplicatedStorage.Shared.Utilities.Flight.Core.BoosterCatalog)
const FlightAudioHelper = require(script.Parent.FlightAudioHelper)

-- Configs --
const STARTUP_CROSSFADE = 0.3
const FAST_WIND_SPEED = 400
const WIND_BLEND_TIME = 0.3

export type Controller = {
	reset: () -> (),
	update: (dt: number, root: BasePart?, sled: BasePart?, session: Folder?, speed: number) -> (),
	destroy: () -> (),
}

-- Tables --
const FlightAudio = {}

-- Functions --
-- ============================================================================
-- 1. FLIGHT AUDIO CONTROLLER
-- ============================================================================

--[=[
	Mounts the client flight and slide audio controller under SoundService.
	@return Controller -- Mounted audio controller with reset, update, and destroy methods.
]=]
function FlightAudio.mount(): Controller
	const Cues, Sounds = FlightAudioHelper.CreateCues()
	local Alive = true
	const PreloadThread = task.spawn(function()
		const Ok: boolean, Message: any = pcall(function()
			ContentProvider:PreloadAsync(Sounds)
		end)
		if Alive and not Ok then
			warn("Flight audio preload failed", Message)
		end
	end)

	local PreviousRoot: BasePart? = nil
	local PreviousSession: Folder? = nil
	local PreviousBooster: Model? = nil
	local ActiveBooster: FlightAudioHelper.BoosterCue? = nil
	local BoostElapsed = 0
	local ActivationFuel = 0
	local StartupLength = 0
	local WindBlend = 0

	const ControllerObj = {} :: Controller

	function ControllerObj.reset()
		for _, TargetCue: FlightAudioHelper.Cue in Cues do
			FlightAudioHelper.StopCue(TargetCue)
		end
		PreviousRoot = nil
		PreviousSession = nil
		PreviousBooster = nil
		ActiveBooster = nil
		BoostElapsed = 0
		ActivationFuel = 0
		StartupLength = 0
		WindBlend = 0
	end

	function ControllerObj.update(Dt: number, Root: BasePart?, Sled: BasePart?, Session: Folder?, Speed: number)
		if not Alive then
			return
		end
		if not Root then
			if PreviousRoot then
				ControllerObj.reset()
			end
			return
		end
		if PreviousRoot and (PreviousRoot ~= Root or (PreviousSession and Session ~= PreviousSession)) then
			ControllerObj.reset()
		end

		const Gliding = Session ~= nil and Session.Parent == Root
		const Sliding = Sled ~= nil and not Gliding
		if not Gliding and not Sliding then
			if PreviousRoot then
				ControllerObj.reset()
			end
			return
		end

		const ClampedDt = if Dt == Dt and Dt < math.huge then math.max(Dt, 0) else 0
		PreviousRoot = Root
		PreviousSession = Session

		const BoosterInstance = if Gliding and Root.Parent then Root.Parent:FindFirstChild("EquippedBooster") else nil
		const Visual = if BoosterInstance and BoosterInstance:IsA("Model") then BoosterInstance else nil
		const BoosterId = if Visual then Visual:GetAttribute("BoosterId") else nil
		const Definition = if type(BoosterId) == "string" then FlightAudioHelper.BoosterCues[BoosterId] else nil
		const CatalogItem = if type(BoosterId) == "string" then BoosterCatalog.Entries[BoosterId] else nil
		const BoosterSpeed = if Session then Session:GetAttribute("BoosterSpeed") else nil
		const ValidBoostSpeed = type(BoosterSpeed) == "number"
			and BoosterSpeed > 0
			and BoosterSpeed <= BoosterCatalog.MaxBoostSpeed
		const VisualBoosting = Visual ~= nil and Visual:GetAttribute("Boosting") == true
		const Powered = Gliding and Definition ~= nil and CatalogItem ~= nil and (ValidBoostSpeed or VisualBoosting)

		if Visual ~= PreviousBooster or (Powered and ActiveBooster ~= Definition) then
			if ActiveBooster then
				FlightAudioHelper.StopCue(Cues[ActiveBooster.cue])
				FlightAudioHelper.StopCue(Cues.Startup)
			end
			ActiveBooster = nil
		end
		PreviousBooster = Visual

		if Powered and Definition and CatalogItem and not ActiveBooster then
			ActiveBooster = Definition
			BoostElapsed = 0
			const Fraction = if Session then Session:GetAttribute("BoosterFuelFraction") else nil
			const ClampedFraction = if type(Fraction) == "number" then math.clamp(Fraction, 0, 1) else 0
			ActivationFuel = CatalogItem.FuelSeconds * ClampedFraction
			StartupLength = math.min(Cues.Startup.sound.TimeLength, ActivationFuel)
			const SelectedCue = Cues[Definition.cue]
			FlightAudioHelper.StopCue(SelectedCue)
			FlightAudioHelper.StopCue(Cues.Startup)
			SelectedCue.sound.PlaybackSpeed = Definition.pitch or 1
		elseif not Powered then
			ActiveBooster = nil
		end

		local StartupMix = 0
		const BoostCue = if ActiveBooster then Cues[ActiveBooster.cue] else nil
		if ActiveBooster and ActiveBooster.startup then
			StartupMix = math.clamp((StartupLength - BoostElapsed) / STARTUP_CROSSFADE, 0, 1)
		elseif ActiveBooster and ActiveBooster.fitFuel and BoostCue and not BoostCue.requested then
			const Remaining = ActivationFuel - BoostElapsed
			if BoostCue.sound.TimeLength > 0 and Remaining > 0 then
				BoostCue.sound.PlaybackSpeed = BoostCue.sound.TimeLength / Remaining
			end
		end

		const WindGoal = if Speed >= FAST_WIND_SPEED then 1 else 0
		WindBlend += math.clamp(WindGoal - WindBlend, -ClampedDt / WIND_BLEND_TIME, ClampedDt / WIND_BLEND_TIME)

		for Name: string, TargetCue: FlightAudioHelper.Cue in Cues do
			local TargetVolume = 0
			const KeepPlaying = Gliding and (Name == "GlideSlow" or Name == "GlideFast")
			if Gliding and Name == "GlideSlow" then
				TargetVolume = TargetCue.gain * (1 - WindBlend)
			elseif Gliding and Name == "GlideFast" then
				TargetVolume = TargetCue.gain * WindBlend
			elseif Sliding and Name == "Slide" and Sled then
				TargetVolume = FlightAudioHelper.EvaluateSlideTarget(TargetCue, Sled, Speed, ClampedDt)
			elseif ActiveBooster and Name == "Startup" then
				TargetVolume = TargetCue.gain * StartupMix
			elseif TargetCue == BoostCue then
				TargetVolume = TargetCue.gain * (1 - StartupMix)
				const DepletedFit = ActiveBooster ~= nil
					and ActiveBooster.fitFuel == true
					and (TargetCue.sound.TimeLength <= 0 or (not TargetCue.requested and ActivationFuel <= BoostElapsed))
				if DepletedFit then
					TargetVolume = 0
				end
			end
			FlightAudioHelper.StepCueEnvelope(TargetCue, TargetVolume, KeepPlaying, ClampedDt)
		end

		if ActiveBooster then
			BoostElapsed += ClampedDt
		end
	end

	function ControllerObj.destroy()
		if not Alive then
			return
		end
		Alive = false
		ControllerObj.reset()
		if coroutine.status(PreloadThread) ~= "dead" then
			task.cancel(PreloadThread)
		end
		for _, TargetCue: FlightAudioHelper.Cue in Cues do
			TargetCue.sound:Destroy()
		end
	end

	return ControllerObj
end

return FlightAudio
