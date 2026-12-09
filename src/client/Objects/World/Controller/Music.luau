--!strict
--!native
--!optimize 2

-- Services --
const ContentProvider = game:GetService("ContentProvider") :: ContentProvider
const HttpService = game:GetService("HttpService") :: HttpService
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const SoundService = game:GetService("SoundService") :: SoundService

-- Libraries --
const Janitor = require(ReplicatedStorage.Packages.Janitor)

-- Configs --
const PLAYLIST_LENGTH = 5
const MAX_PLAYLIST_JSON_BYTES = 256
const DEFAULT_MUSIC_VOLUME = 0.2

export type Controller = {
	destroy: () -> (),
}

-- Functions --
-- ============================================================================
-- 1. BACKGROUND MUSIC PLAYLIST CONTROLLER
-- ============================================================================

--[=[
	Mounts the background music playlist listener on LocalPlayer and plays tracks sequentially.
	@return Controller -- Mounted music controller handle with a destroy method.
]=]
const function Mount(): Controller
	const Lifetime = Janitor.new()
	const LocalPlayer = Players.LocalPlayer :: Player
	const Sounds = {} :: { Sound }

	local CurrentIndex = 0
	local Alive = true
	local Started = false
	local CurrentSound: Sound? = nil
	local PreloadThread: thread? = nil

	const function AdvanceTrack()
		if not Alive or CurrentSound or #Sounds == 0 then
			return
		end
		for _ = 1, #Sounds do
			CurrentIndex = CurrentIndex % #Sounds + 1
			const Candidate = Sounds[CurrentIndex]
			if Candidate.IsLoaded then
				CurrentSound = Candidate
				Candidate:Play()
				return
			end
		end
	end

	const function ReceivePlaylist()
		if Started then
			return
		end
		const Encoded = LocalPlayer:GetAttribute("MusicPlaylist")
		if type(Encoded) ~= "string" or #Encoded > MAX_PLAYLIST_JSON_BYTES then
			return
		end
		const Ok: boolean, Decoded: any = pcall(HttpService.JSONDecode, HttpService, Encoded)
		if not Ok or type(Decoded) ~= "table" or #Decoded ~= PLAYLIST_LENGTH then
			return
		end

		const Seen = {} :: { [string]: boolean }
		for _, AssetId: any in Decoded do
			if type(AssetId) ~= "string" or not AssetId:match("^%d+$") or Seen[AssetId] then
				return
			end
			Seen[AssetId] = true
		end

		Started = true
		for Order: number, AssetId: string in Decoded do
			const TrackSound = Instance.new("Sound")
			TrackSound.Name = "GameMusic" .. tostring(Order)
			TrackSound.SoundId = "rbxassetid://" .. AssetId
			TrackSound.Volume = DEFAULT_MUSIC_VOLUME
			TrackSound:SetAttribute("AudioCategory", "Music")
			TrackSound.Parent = SoundService
			Lifetime:Add(TrackSound)
			Lifetime:Add(TrackSound.Ended:Connect(function()
				if CurrentSound == TrackSound then
					CurrentSound = nil
					AdvanceTrack()
				end
			end))
			Lifetime:Add(TrackSound.Loaded:Connect(AdvanceTrack))
			table.insert(Sounds, TrackSound)
		end

		AdvanceTrack()
		PreloadThread = task.spawn(function()
			const LoadedOk: boolean, ErrorMessage: any = pcall(function()
				ContentProvider:PreloadAsync(Sounds)
			end)
			if not Alive then
				return
			end
			if not LoadedOk then
				warn("Music preload failed", ErrorMessage)
			end
			for _, TrackSound: Sound in Sounds do
				if not TrackSound.IsLoaded then
					warn("Music track unavailable", TrackSound.SoundId)
				end
			end
			AdvanceTrack()
		end)
	end

	Lifetime:Add(LocalPlayer:GetAttributeChangedSignal("MusicPlaylist"):Connect(ReceivePlaylist))
	Lifetime:Add(function()
		Alive = false
		if PreloadThread and coroutine.status(PreloadThread) ~= "dead" then
			task.cancel(PreloadThread)
		end
	end)
	ReceivePlaylist()

	return {
		destroy = function()
			Lifetime:Destroy()
		end,
	}
end

return {
	mount = Mount,
}
