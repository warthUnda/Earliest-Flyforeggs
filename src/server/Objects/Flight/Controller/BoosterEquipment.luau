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
const ObjectsFolder = script.Parent.Parent.Parent :: Folder
const ProgressionControllerFolder = ObjectsFolder:WaitForChild("Progression"):WaitForChild("Controller") :: Folder

-- Libraries --
const BoosterCatalog = require(UtilitiesFolder.Flight.Core.BoosterCatalog)
const GliderNetwork = require(UtilitiesFolder.Network.Controller.GliderNetwork)
const NetworkSchema = require(UtilitiesFolder.Network.Core.NetworkSchema)
const BossProgress = require(ProgressionControllerFolder:WaitForChild("BossProgress"))

-- Configs --
const REQUEST_COOLDOWN = 0.2

-- Variables --
local IsStarted = false

-- Tables --
const LastRequestByPlayer = {} :: { [Player]: number }
const TestSelectionByPlayer = {} :: { [Player]: string }
const BoosterEquipment = {}

-- Functions --
-- ============================================================================
-- 1. BOOSTER ENTITLEMENT, SELECTION & NETWORK EQUIP
-- ============================================================================

--[=[
	Checks whether a catalog booster template exists in `ReplicatedStorage.BoosterTemplates` with a valid `BoosterMount`.
	@param BoosterId string -- Catalog booster identifier.
	@return boolean -- True when ready to mount.
]=]
function BoosterEquipment.prepared(BoosterId: string): boolean
	const TemplatesFolder = ReplicatedStorage:FindFirstChild("BoosterTemplates")
	const SourceModel = if TemplatesFolder then TemplatesFolder:FindFirstChild(BoosterId) else nil
	const MountAttachment = if SourceModel then SourceModel:FindFirstChild("BoosterMount", true) else nil
	return SourceModel ~= nil
		and SourceModel:IsA("Model")
		and MountAttachment ~= nil
		and MountAttachment:IsA("Attachment")
		and MountAttachment.Parent ~= nil
		and MountAttachment.Parent:IsA("BasePart")
end

--[=[
	Returns the currently equipped booster catalog identifier for a player, or nil when none is equipped.
	@param TargetPlayer Player -- Player to query.
	@return string? -- Selected booster catalog ID or nil.
]=]
function BoosterEquipment.selectedOf(TargetPlayer: Player): string?
	const StudioOverride = TestSelectionByPlayer[TargetPlayer]
	if StudioOverride ~= nil then
		return if StudioOverride ~= "" then StudioOverride else nil
	end
	const PlayerData = BossProgress.dataOf(TargetPlayer)
	const SavedId = if PlayerData then PlayerData.Gear.boosters.selected else ""
	return if SavedId ~= "" then SavedId else nil
end

--[=[
	Overrides a player's equipped booster selection inside Roblox Studio test runs.
	@param TargetPlayer Player -- Player under test.
	@param BoosterId string? -- Desired catalog booster ID, or nil to clear.
]=]
function BoosterEquipment.testSetSelection(TargetPlayer: Player, BoosterId: string?)
	assert(RunService:IsStudio(), "Studio equipment selection only")
	const SelectedId = if BoosterId and BoosterCatalog.Entries[BoosterId] then BoosterId else ""
	TestSelectionByPlayer[TargetPlayer] = SelectedId
	TargetPlayer:SetAttribute("EquippedBoosterId", if SelectedId ~= "" then SelectedId else nil)
end

--[=[
	Validates ownership and template readiness, then equips the requested booster for a player.
	@param TargetPlayer Player -- Player equipping a booster.
	@param BoosterId string -- Requested catalog booster ID.
	@return boolean -- True when the booster was equipped.
]=]
function BoosterEquipment.equip(TargetPlayer: Player, BoosterId: string): boolean
	if not BoosterCatalog.Entries[BoosterId] or not BoosterEquipment.prepared(BoosterId) then
		return false
	end
	if not BossProgress.equipGear(TargetPlayer, "boosters", BoosterId) then
		return false
	end
	TestSelectionByPlayer[TargetPlayer] = nil
	return true
end

--[=[
	Binds the `EquipBooster` network callback and player cleanup listeners.
]=]
function BoosterEquipment.start()
	if IsStarted then
		return
	end
	IsStarted = true

	Players.PlayerRemoving:Connect(function(LeavingPlayer: Player)
		LastRequestByPlayer[LeavingPlayer] = nil
		TestSelectionByPlayer[LeavingPlayer] = nil
	end)

	GliderNetwork.packets.EquipBooster.listen(function(BoosterId: string, TargetPlayer: Player?)
		if not TargetPlayer or TargetPlayer.Parent ~= Players or not NetworkSchema.ValidString(BoosterId, 1, 256) then
			return
		end
		const Now = os.clock()
		if Now - (LastRequestByPlayer[TargetPlayer] or -math.huge) < REQUEST_COOLDOWN then
			return
		end
		LastRequestByPlayer[TargetPlayer] = Now
		BoosterEquipment.equip(TargetPlayer, BoosterId)
	end)
end

return table.freeze(BoosterEquipment)
