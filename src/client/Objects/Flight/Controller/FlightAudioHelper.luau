--!strict
--!native
--!optimize 2

-- Services --
const SoundService = game:GetService("SoundService") :: SoundService

-- Configs --
const RELEASE_FADE = 0.12
const ATTACK_FADE = 0.08
const SLIDE_PLAYBACK_SPEED = 0.65

export type CueDefinition = {
	asset: string,
	looped: boolean,
	gain: number,
}

export type Cue = {
	sound: Sound,
	gain: number,
	requested: boolean,
	target: number,
	from: number,
	elapsed: number,
	duration: number,
}

export type BoosterCue = {
	cue: string,
	pitch: number?,
	startup: boolean?,
	fitFuel: boolean?,
}

-- Tables --
const CueDefinitions: { [string]: CueDefinition } = {
	Jet = { asset = "107464490382540", looped = true, gain = 0.14 },
	LowJet = { asset = "105868857203338", looped = true, gain = 0.14 },
	Startup = { asset = "110028594429691", looped = false, gain = 0.16 },
	Firework = { asset = "108875729772405", looped = false, gain = 0.16 },
	Rocket = { asset = "12222095", looped = true, gain = 0.14 },
	Turbine = { asset = "9116926097", looped = true, gain = 0.14 },
	GlideSlow = { asset = "6455667685", looped = true, gain = 0.45 },
	GlideFast = { asset = "82370757123572", looped = true, gain = 0.25 },
	Slide = { asset = "138269837525273", looped = false, gain = 0.22 },
}

const BoosterCues: { [string]: BoosterCue } = {
	WaterJetpack = { cue = "LowJet" },
	ClockworkJetpack = { cue = "LowJet" },
	Jetpack = { cue = "Jet" },
	Model = { cue = "Turbine" },
	NuclearJetpack = { cue = "Jet" },
	AlienPropulsor = { cue = "Jet", startup = true },
	["Oxygen Tank (VEX)"] = { cue = "LowJet" },
	ExtinguisherJetpack = { cue = "LowJet" },
	Firework = { cue = "Firework", fitFuel = true },
	ToyRocket = { cue = "Rocket", pitch = 1.12 },
	Missile = { cue = "Rocket", pitch = 0.88 },
	SpaceshipBooster = { cue = "Jet", startup = true },
}

const FlightAudioHelper = {
	RELEASE_FADE = RELEASE_FADE,
	BoosterCues = BoosterCues,
}

-- Functions --
-- ============================================================================
-- 1. CUE CREATION & ENVELOPE MIXING
-- ============================================================================

--[=[
	Instantiates all flight audio Sound instances under SoundService.
	@return { [string]: Cue } -- Keyed cue state map.
	@return { Instance } -- Flat array of Sound instances for preloading.
]=]
function FlightAudioHelper.CreateCues(): ({ [string]: Cue }, { Instance })
	const Cues = {} :: { [string]: Cue }
	const Sounds = {} :: { Instance }
	for Name: string, Definition: CueDefinition in CueDefinitions do
		const SoundObj = Instance.new("Sound")
		SoundObj.Name = "FlightAudio" .. Name
		SoundObj.SoundId = "rbxassetid://" .. Definition.asset
		SoundObj.Looped = Definition.looped
		SoundObj.Volume = 0
		SoundObj.PlaybackSpeed = if Name == "Slide" then SLIDE_PLAYBACK_SPEED else 1
		SoundObj:SetAttribute("AudioCategory", "SFX")
		SoundObj.Parent = SoundService
		Cues[Name] = {
			sound = SoundObj,
			gain = Definition.gain,
			requested = false,
			target = 0,
			from = 0,
			elapsed = 0,
			duration = RELEASE_FADE,
		}
		table.insert(Sounds, SoundObj)
	end
	return Cues, Sounds
end

--[=[
	Stops a cue immediately and resets its volume envelope state.
	@param TargetCue Cue -- Cue state to silence.
]=]
function FlightAudioHelper.StopCue(TargetCue: Cue)
	TargetCue.sound:Stop()
	TargetCue.sound.Volume = 0
	TargetCue.requested = false
	TargetCue.target = 0
	TargetCue.from = 0
	TargetCue.elapsed = 0
end

--[=[
	Advances a single cue's fade envelope toward its target volume.
	@param TargetCue Cue -- Cue state to advance.
	@param TargetVolume number -- Desired gain target.
	@param KeepPlaying boolean -- Whether the sound should stay playing even at zero volume.
	@param DeltaTime number -- Clamped frame step in seconds.
]=]
function FlightAudioHelper.StepCueEnvelope(
	TargetCue: Cue,
	TargetVolume: number,
	KeepPlaying: boolean,
	DeltaTime: number
)
	if TargetVolume ~= TargetCue.target then
		TargetCue.from = TargetCue.sound.Volume
		TargetCue.target = TargetVolume
		TargetCue.elapsed = 0
		TargetCue.duration = if TargetVolume == 0 then RELEASE_FADE else ATTACK_FADE
	end
	if (TargetVolume > 0 or KeepPlaying) and not TargetCue.requested then
		TargetCue.requested = true
		TargetCue.sound:Play()
	end

	TargetCue.elapsed += DeltaTime
	const Alpha = math.min(TargetCue.elapsed / TargetCue.duration, 1)
	const NextVolume = TargetCue.from + (TargetCue.target - TargetCue.from) * Alpha
	if TargetCue.sound.Volume ~= NextVolume then
		TargetCue.sound.Volume = NextVolume
	end
	if TargetCue.requested and TargetVolume == 0 and Alpha == 1 and not KeepPlaying then
		FlightAudioHelper.StopCue(TargetCue)
	end
end

--[=[
	Updates slide cue playback speed to stretch the remaining clip toward the ramp lip.
	@param SlideCue Cue -- Slide audio cue.
	@param Sled BasePart -- Active sled part.
	@param Speed number -- Current rider linear speed.
	@param DeltaTime number -- Clamped frame step in seconds.
	@return number -- Target volume for the slide cue.
]=]
function FlightAudioHelper.EvaluateSlideTarget(
	SlideCue: Cue,
	Sled: BasePart,
	Speed: number,
	DeltaTime: number
): number
	if SlideCue.sound.TimeLength <= 0 then
		return 0
	end

	const Lip = Sled:GetAttribute("SlideCameraLip")
	if typeof(Lip) == "Vector3" then
		const Remaining = (Lip - Sled.Position).Magnitude / math.max(Speed, 1)
		const RemainingClip = SlideCue.sound.TimeLength - SlideCue.sound.TimePosition
		const Playback = math.clamp(RemainingClip / math.max(Remaining, RELEASE_FADE), 0.01, 1)
		SlideCue.sound.PlaybackSpeed = if SlideCue.requested
			then SlideCue.sound.PlaybackSpeed + (Playback - SlideCue.sound.PlaybackSpeed) * (1 - math.exp(-DeltaTime * 6))
			else Playback
	end
	return SlideCue.gain
end

return FlightAudioHelper
