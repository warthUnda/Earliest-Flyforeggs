--!strict
--!native
--!optimize 2

-- Services --
const ContentProvider = game:GetService("ContentProvider") :: ContentProvider
const Debris = game:GetService("Debris") :: Debris
const SoundService = game:GetService("SoundService") :: SoundService
const Workspace = game:GetService("Workspace") :: Workspace

-- Configs --
const MAX_HEARING_DISTANCE = 90
const MIN_ROLLOFF_DISTANCE = 12
const LATE_BEAT_SLACK_SECONDS = 0.15
const FANFARE_TAIL_LIFETIME = 12

const SOUND_ASSETS: { [string]: string } = {
	Shake = "71152049711215",
	Crack = "9113959343",
	Victory = "136993031050456",
	RareVictory = "99608180022223",
}

export type Shake = {
	slot: number,
	emitter: Attachment?,
	sound: Sound?,
}

export type Controller = {
	clearShake: (state: Shake?) -> (),
	shake: (state: Shake?, patch: BasePart, position: Vector3, elapsed: number, duration: number) -> Shake,
	reveal: (model: Model, rarity: string) -> (),
	destroy: () -> (),
}

-- Tables --
const HatchAudio = {}

-- Local Functions --
const function IsNearbyCamera(WorldPosition: Vector3): boolean
	const ActiveCamera = Workspace.CurrentCamera
	return ActiveCamera ~= nil and (ActiveCamera.CFrame.Position - WorldPosition).Magnitude <= MAX_HEARING_DISTANCE
end

const function CreateSoundTemplate(CueName: string, AssetId: string): Sound
	const TemplateSound = Instance.new("Sound")
	TemplateSound.Name = "HatchAudio" .. CueName
	TemplateSound.SoundId = "rbxassetid://" .. AssetId
	TemplateSound.Volume = if CueName == "Shake" then 0.35 else 0.45
	TemplateSound.RollOffMode = Enum.RollOffMode.InverseTapered
	TemplateSound.RollOffMinDistance = MIN_ROLLOFF_DISTANCE
	TemplateSound.RollOffMaxDistance = MAX_HEARING_DISTANCE
	TemplateSound:SetAttribute("AudioCategory", "SFX")
	TemplateSound.Parent = SoundService
	return TemplateSound
end

-- Functions --
-- ============================================================================
-- 1. PUBLIC MOUNT API
-- ============================================================================

--[=[
	Mounts and preloads 3D hatch shake, shell crack, and rarity victory audio templates.

	@return A `Controller` managing per-egg shake beats, hatch reveal cues, and teardown.
]=]
function HatchAudio.mount(): Controller
	const Templates = {} :: { [string]: Sound }
	const PreloadList = {} :: { Instance }
	for CueName, AssetId in SOUND_ASSETS do
		const SoundInstance = CreateSoundTemplate(CueName, AssetId)
		Templates[CueName] = SoundInstance
		table.insert(PreloadList, SoundInstance)
	end

	local IsAlive = true
	const ActiveEmitters = {} :: { [Attachment]: boolean }
	const PreloadThread = task.spawn(function()
		const Succeeded, FailureReason = pcall(function()
			ContentProvider:PreloadAsync(PreloadList)
		end)
		if IsAlive and not Succeeded then
			warn("Hatch audio preload failed", FailureReason)
		end
	end)

	const AudioController = {} :: Controller

	function AudioController.clearShake(ShakeState: Shake?)
		if ShakeState and ShakeState.emitter then
			ShakeState.emitter:Destroy()
			ShakeState.emitter = nil
			ShakeState.sound = nil
		end
	end

	function AudioController.shake(
		ShakeState: Shake?,
		PatchPart: BasePart,
		WorldPosition: Vector3,
		ElapsedSeconds: number,
		DurationSeconds: number
	): Shake
		const CurrentState: Shake = ShakeState or { slot = 0 }
		if ElapsedSeconds < 0 then
			return CurrentState
		end

		const BeatSlot = math.clamp(math.floor(ElapsedSeconds / DurationSeconds * 3) + 1, 1, 4)
		if not IsAlive or BeatSlot <= CurrentState.slot then
			return CurrentState
		end

		CurrentState.slot = BeatSlot
		if BeatSlot == 4 then
			AudioController.clearShake(CurrentState)
			return CurrentState
		end

		const BeatOffset = ElapsedSeconds - (BeatSlot - 1) * DurationSeconds / 3
		if BeatOffset > LATE_BEAT_SLACK_SECONDS or not IsNearbyCamera(WorldPosition) or not Templates.Shake.IsLoaded then
			return CurrentState
		end

		if not CurrentState.sound then
			const ShakeEmitter = Instance.new("Attachment")
			ShakeEmitter.Name = "HatchAudioEmitter"
			ShakeEmitter.Position = PatchPart.CFrame:PointToObjectSpace(WorldPosition)
			ShakeEmitter.Parent = PatchPart
			ActiveEmitters[ShakeEmitter] = true
			ShakeEmitter.Destroying:Once(function()
				ActiveEmitters[ShakeEmitter] = nil
			end)
			const ShakeSound = Templates.Shake:Clone()
			ShakeSound.Parent = ShakeEmitter
			CurrentState.emitter = ShakeEmitter
			CurrentState.sound = ShakeSound
		end

		const ActiveSound = CurrentState.sound :: Sound
		ActiveSound:Stop()
		ActiveSound:Play()
		return CurrentState
	end

	function AudioController.reveal(PetModel: Model, RarityName: string)
		const ModelOrigin = PetModel:GetPivot().Position
		if not IsAlive or not IsNearbyCamera(ModelOrigin) then
			return
		end

		const PlateInstance = PetModel.Parent
		if not PlateInstance or not PlateInstance:IsA("BasePart") then
			return
		end

		const VictoryCue = if RarityName == "Legendary" or RarityName == "Mythic" then "RareVictory" else "Victory"
		local SharedEmitter: Attachment? = nil
		local RemainingSounds = 0

		for _, CueName: string in ipairs({ "Crack", VictoryCue }) do
			const CueTemplate = Templates[CueName]
			if not CueTemplate.IsLoaded then
				continue
			end

			if not SharedEmitter then
				const CreatedEmitter = Instance.new("Attachment")
				CreatedEmitter.Name = "HatchAudioReveal"
				CreatedEmitter.Position = PlateInstance.CFrame:PointToObjectSpace(ModelOrigin)
				CreatedEmitter.Parent = PlateInstance
				ActiveEmitters[CreatedEmitter] = true
				CreatedEmitter.Destroying:Once(function()
					ActiveEmitters[CreatedEmitter] = nil
				end)
				Debris:AddItem(CreatedEmitter, FANFARE_TAIL_LIFETIME)
				SharedEmitter = CreatedEmitter
			end

			const CueSound = CueTemplate:Clone()
			RemainingSounds += 1
			const OwnedEmitter = assert(SharedEmitter, "Loaded reveal cue requires an emitter")
			CueSound.Ended:Once(function()
				CueSound:Destroy()
				RemainingSounds -= 1
				if RemainingSounds == 0 then
					OwnedEmitter:Destroy()
				end
			end)
			CueSound.Parent = OwnedEmitter
			CueSound:Play()
		end
	end

	function AudioController.destroy()
		if not IsAlive then
			return
		end
		IsAlive = false
		for ActiveEmitter in ActiveEmitters do
			ActiveEmitter:Destroy()
		end
		if coroutine.status(PreloadThread) ~= "dead" then
			task.cancel(PreloadThread)
		end
		for _, TemplateSound in Templates do
			TemplateSound:Destroy()
		end
	end

	return AudioController
end

return HatchAudio
