--!strict
--!native
--!optimize 2

-- Services --
const HttpService = game:GetService("HttpService") :: HttpService
const Players = game:GetService("Players") :: Players

-- Configs --
const TRACK_IDS = {
	"135877849638110",
	"72814056632228",
	"76213936103025",
	"98651432053321",
	"130746171293628",
} :: { string }

-- Variables --
const Rng = Random.new()

-- Local Functions --
const function AssignPlaylist(TargetPlayer: Player)
	if TargetPlayer:GetAttribute("MusicPlaylist") ~= nil then
		return
	end
	const Playlist = table.clone(TRACK_IDS)
	for Index = #Playlist, 2, -1 do
		const OtherIndex = Rng:NextInteger(1, Index)
		const Temp = Playlist[Index]
		Playlist[Index] = Playlist[OtherIndex]
		Playlist[OtherIndex] = Temp
	end
	TargetPlayer:SetAttribute("MusicPlaylist", HttpService:JSONEncode(Playlist))
end

-- Functions --

-- ============================================================================
-- 1. PLAYER PLAYLIST INITIALIZATION
-- ============================================================================

Players.PlayerAdded:Connect(AssignPlaylist)
for _, ExistingPlayer: Player in Players:GetPlayers() do
	AssignPlaylist(ExistingPlayer)
end
