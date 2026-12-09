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
const PackagesFolder = ReplicatedStorage:WaitForChild("Packages") :: Folder
const ObjectsFolder = script.Parent.Parent.Parent :: Folder
const StationControllerFolder = ObjectsFolder:WaitForChild("Station"):WaitForChild("Controller") :: Folder
const ProgressionControllerFolder = ObjectsFolder:WaitForChild("Progression"):WaitForChild("Controller") :: Folder

-- Libraries --
const Charm = require(PackagesFolder:WaitForChild("Charm"))
const SledCatalog = require(UtilitiesFolder.Flight.Core.SledCatalog)
const GliderNetwork = require(UtilitiesFolder.Network.Controller.GliderNetwork)
const NetworkSchema = require(UtilitiesFolder.Network.Core.NetworkSchema)
const Berths = require(StationControllerFolder:WaitForChild("Berths"))
const Sleds = require(StationControllerFolder:WaitForChild("Sleds"))
const BossProgress = require(ProgressionControllerFolder:WaitForChild("BossProgress"))

-- Configs --
const REQUEST_COOLDOWN = 0.2

type EquipmentState = {
	highest: string,
	selected: string,
}

-- Variables --
local IsStarted = false

-- Tables --
const LastRequestByPlayer = {} :: { [Player]: number }
const EquipmentAtom = Charm.atom({} :: { [Player]: EquipmentState })
const SledEquipment = {}

-- Functions --
-- ============================================================================
-- 1. SLED PROGRESSION TIER, EQUIPPING & STUDIO OVERRIDES
-- ============================================================================

--[=[
	Returns the highest unlocked sled catalog identifier for a player.
	@param TargetPlayer Player -- Player to query.
	@return string -- Highest unlocked sled ID.
]=]
function SledEquipment.highestOf(TargetPlayer: Player): string
	const State = EquipmentAtom()[TargetPlayer]
	return if State then State.highest else SledCatalog.DefaultId
end

--[=[
	Returns the currently equipped sled catalog identifier for a player.
	@param TargetPlayer Player -- Player to query.
	@return string -- Selected sled ID.
]=]
function SledEquipment.selectedOf(TargetPlayer: Player): string
	const State = EquipmentAtom()[TargetPlayer]
	return if State then State.selected else SledCatalog.DefaultId
end

const function CommitState(TargetPlayer: Player, HighestId: string, SelectedId: string)
	EquipmentAtom(function(CurrentMap: { [Player]: EquipmentState })
		const Existing = CurrentMap[TargetPlayer]
		if Existing and Existing.highest == HighestId and Existing.selected == SelectedId then
			return CurrentMap
		end
		const NextMap = table.clone(CurrentMap)
		NextMap[TargetPlayer] = { highest = HighestId, selected = SelectedId }
		return NextMap
	end)
	TargetPlayer:SetAttribute("SledUpgradeId", HighestId)
	TargetPlayer:SetAttribute("EquippedSledId", SelectedId)

	const BerthNumber = Berths.berthOf(TargetPlayer)
	const WorldRecord = if BerthNumber then Berths.worldOf(BerthNumber) else nil
	if WorldRecord then
		WorldRecord.ramp:SetAttribute("EquippedSledId", SelectedId)
	end
end

--[=[
	Equips an unlocked sled tier for a player if its speed does not exceed their highest unlocked tier.
	@param TargetPlayer Player -- Player requesting the equip.
	@param SledId string -- Catalog sled identifier.
	@return boolean -- True when equipped.
]=]
function SledEquipment.equip(TargetPlayer: Player, SledId: string): boolean
	const PlayerData = BossProgress.dataOf(TargetPlayer)
	const HighestId = SledEquipment.highestOf(TargetPlayer)
	if not PlayerData or (PlayerData.Onboarding.step ~= "Complete" and SledId ~= HighestId) then
		return false
	end
	const TargetEntry = SledCatalog.Entries[SledId]
	if
		not TargetEntry
		or TargetEntry.Speed > SledCatalog.Entries[HighestId].Speed
		or not Sleds.preparedOf(SledId)
	then
		return false
	end
	CommitState(TargetPlayer, HighestId, SledId)
	return true
end

--[=[
	Unlocks and immediately equips the next sequential sled upgrade tier.
	@param TargetPlayer Player -- Player advancing their sled tier.
	@param NextSledId string -- Expected next catalog sled ID.
	@return boolean -- True when unlocked and equipped.
]=]
function SledEquipment.unlockAndEquip(TargetPlayer: Player, NextSledId: string): boolean
	const ExpectedNext = SledCatalog.nextOf(SledEquipment.highestOf(TargetPlayer))
	if not ExpectedNext or ExpectedNext.Id ~= NextSledId or not Sleds.preparedOf(NextSledId) then
		return false
	end
	CommitState(TargetPlayer, NextSledId, NextSledId)
	return true
end

--[=[
	Restores a player's persisted sled upgrade tier and equips it.
	@param TargetPlayer Player -- Player being restored.
	@param SavedSledId string -- Saved catalog sled ID.
	@return boolean -- True when valid and restored.
]=]
function SledEquipment.restoreUnlocked(TargetPlayer: Player, SavedSledId: string): boolean
	if not SledCatalog.Entries[SavedSledId] or not Sleds.preparedOf(SavedSledId) then
		return false
	end
	CommitState(TargetPlayer, SavedSledId, SavedSledId)
	return true
end

--[=[
	Overrides a player's highest unlocked sled tier inside Roblox Studio tests.
	@param TargetPlayer Player -- Player under test.
	@param SledId string? -- Desired highest sled ID, or nil for default.
]=]
function SledEquipment.testSetHighest(TargetPlayer: Player, SledId: string?)
	assert(RunService:IsStudio(), "Studio sled entitlement only")
	const HighestId = if SledId and SledCatalog.Entries[SledId] then SledId else SledCatalog.DefaultId
	local SelectedId = SledEquipment.selectedOf(TargetPlayer)
	if SledCatalog.Entries[SelectedId].Speed > SledCatalog.Entries[HighestId].Speed then
		SelectedId = SledCatalog.DefaultId
	end
	CommitState(TargetPlayer, HighestId, SelectedId)
end

--[=[
	Overrides a player's active sled selection inside Roblox Studio tests.
	@param TargetPlayer Player -- Player under test.
	@param SledId string? -- Desired selected sled ID, or nil for default.
]=]
function SledEquipment.testSetSelection(TargetPlayer: Player, SledId: string?)
	assert(RunService:IsStudio(), "Studio sled selection only")
	const HighestId = SledEquipment.highestOf(TargetPlayer)
	local SelectedId = if SledId and SledCatalog.Entries[SledId] then SledId else SledCatalog.DefaultId
	if SledCatalog.Entries[SelectedId].Speed > SledCatalog.Entries[HighestId].Speed then
		SelectedId = SledCatalog.DefaultId
	end
	CommitState(TargetPlayer, HighestId, SelectedId)
end

const function InitializePlayer(TargetPlayer: Player)
	const HighestAttr = TargetPlayer:GetAttribute("SledUpgradeId")
	const HighestId = if type(HighestAttr) == "string" and SledCatalog.Entries[HighestAttr]
		then HighestAttr
		else SledCatalog.DefaultId
	const SelectedAttr = TargetPlayer:GetAttribute("EquippedSledId")
	const SelectedId = if type(SelectedAttr) == "string"
			and SledCatalog.Entries[SelectedAttr]
			and SledCatalog.Entries[SelectedAttr].Speed <= SledCatalog.Entries[HighestId].Speed
		then SelectedAttr
		else SledCatalog.DefaultId
	CommitState(TargetPlayer, HighestId, SelectedId)
end

--[=[
	Initializes player sled equipment state and binds the `EquipSled` network handler.
]=]
function SledEquipment.start()
	if IsStarted then
		return
	end
	IsStarted = true

	Players.PlayerAdded:Connect(InitializePlayer)
	Players.PlayerRemoving:Connect(function(LeavingPlayer: Player)
		LastRequestByPlayer[LeavingPlayer] = nil
		EquipmentAtom(function(CurrentMap: { [Player]: EquipmentState })
			const NextMap = table.clone(CurrentMap)
			NextMap[LeavingPlayer] = nil
			return NextMap
		end)
	end)

	for _, PresentPlayer: Player in ipairs(Players:GetPlayers()) do
		InitializePlayer(PresentPlayer)
	end

	GliderNetwork.packets.EquipSled.listen(function(SledId: string, TargetPlayer: Player?)
		if not TargetPlayer or TargetPlayer.Parent ~= Players or not NetworkSchema.ValidString(SledId, 1, 256) then
			return
		end
		const Now = os.clock()
		if Now - (LastRequestByPlayer[TargetPlayer] or -math.huge) < REQUEST_COOLDOWN then
			return
		end
		LastRequestByPlayer[TargetPlayer] = Now
		SledEquipment.equip(TargetPlayer, SledId)
	end)
end

return table.freeze(SledEquipment)
