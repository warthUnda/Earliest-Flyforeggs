--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const RunService = game:GetService("RunService") :: RunService

-- Static References --
const PackagesFolder = ReplicatedStorage:WaitForChild("Packages") :: Folder

-- Libraries --
const ByteNet = require(PackagesFolder:WaitForChild("ByteNet"))
const GliderNetwork = require(script.Parent:WaitForChild("GliderNetwork"))

-- Configs --
const NAMESPACE_NAME = "StationNetwork"

export type Packet<T> = GliderNetwork.Packet<T>

export type PlayerSettingsPatch = {
	music: number?,
	sfx: number?,
	ownPets: boolean?,
	otherPets: boolean?,
}

export type StationNetworkContract = {
	packets: {
		OfflineEarningsRequest: Packet<nil>,
		OfflineEarningsGranted: Packet<number>,
		CommunityRewardPrompt: Packet<nil>,
		CommunityRewardVerify: Packet<boolean>,
		UpgradePen: Packet<nil>,
		SetPetsPenned: Packet<boolean>,
		UpdatePlayerSettings: Packet<PlayerSettingsPatch>,
	},
}

-- Local Functions --
-- ByteNet-Max accesses replicated namespaces via FindFirstChild; wait on the client until server writes the schema.
if RunService:IsClient() then
	const Storage = ReplicatedStorage:WaitForChild("BytenetStorage")
	const NamespaceValue = Storage:WaitForChild(NAMESPACE_NAME) :: StringValue
	while NamespaceValue.Value == "" do
		NamespaceValue.Changed:Wait()
	end
end

const RawNamespace = (ByteNet.defineNamespace :: any)(NAMESPACE_NAME, function()
	return {
		packets = {
			OfflineEarningsRequest = ByteNet.definePacket({
				value = ByteNet.nothing,
			}),
			OfflineEarningsGranted = ByteNet.definePacket({
				value = ByteNet.float64,
			}),
			CommunityRewardPrompt = ByteNet.definePacket({
				value = ByteNet.nothing,
			}),
			CommunityRewardVerify = ByteNet.definePacket({
				value = ByteNet.bool,
			}),
			UpgradePen = ByteNet.definePacket({
				value = ByteNet.nothing,
			}),
			SetPetsPenned = ByteNet.definePacket({
				value = ByteNet.bool,
			}),
			UpdatePlayerSettings = ByteNet.definePacket({
				value = ByteNet.struct({
					music = ByteNet.optional(ByteNet.float32),
					sfx = ByteNet.optional(ByteNet.float32),
					ownPets = ByteNet.optional(ByteNet.bool),
					otherPets = ByteNet.optional(ByteNet.bool),
				}),
			}),
		},
	}
end)

const StationNetwork = RawNamespace :: StationNetworkContract

return table.freeze(StationNetwork)
