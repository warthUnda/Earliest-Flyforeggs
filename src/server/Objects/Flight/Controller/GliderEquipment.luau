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
const GliderCatalog = require(UtilitiesFolder.Flight.Core.GliderCatalog)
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
const GliderEquipment = {}

-- Functions --
-- ============================================================================
-- 1. GLIDER ENTITLEMENT, SELECTION & NETWORK EQUIP
-- ============================================================================

--[=[
	Checks whether a catalog glider template exists in `ReplicatedStorage.Gliders` with a valid `GliderMount`.
	@param GliderId string -- Catalog glider identifier.
	@return boolean -- True when ready to mount.
]=]
function GliderEquipment.prepared(GliderId: string): boolean
	const GlidersFolder = ReplicatedStorage:FindFirstChild("Gliders")
	const SourceModel = if GlidersFolder then GlidersFolder:FindFirstChild(GliderId) else nil
	const MountAttachment = if SourceModel then SourceModel:FindFirstChild("GliderMount", true) else nil
	return SourceModel ~= nil
		and SourceModel:IsA("Model")
		and MountAttachment ~= nil
		and MountAttachment:IsA("Attachment")
		and MountAttachment.Parent ~= nil
		and MountAttachment.Parent:IsA("BasePart")
end

--[=[
	Returns the currently selected glider catalog identifier for a player.
	@param TargetPlayer Player -- Player to query.
	@return string -- Selected glider catalog ID (defaults to `GliderCatalog.DefaultId`).
]=]
function GliderEquipment.selectedOf(TargetPlayer: Player): string
	const StudioOverride = TestSelectionByPlayer[TargetPlayer]
	if StudioOverride ~= nil then
		return StudioOverride
	end
	const PlayerData = BossProgress.dataOf(TargetPlayer)
	const SavedId = if PlayerData then PlayerData.Gear.gliders.selected else ""
	return if SavedId ~= "" then SavedId else GliderCatalog.DefaultId
end

--[=[
	Overrides a player's equipped glider selection inside Roblox Studio test runs.
	@param TargetPlayer Player -- Player under test.
	@param GliderId string? -- Desired catalog glider ID, or nil for default.
]=]
function GliderEquipment.testSetSelection(TargetPlayer: Player, GliderId: string?)
	assert(RunService:IsStudio(), "Studio equipment selection only")
	const SelectedId = if GliderId and GliderCatalog.Entries[GliderId] then GliderId else GliderCatalog.DefaultId
	TestSelectionByPlayer[TargetPlayer] = SelectedId
	TargetPlayer:SetAttribute("EquippedGliderId", SelectedId)
end

--[=[
	Validates ownership and template readiness, then equips the requested glider for a player.
	@param TargetPlayer Player -- Player equipping a glider.
	@param GliderId string -- Requested catalog glider ID.
	@return boolean -- True when the glider was equipped.
]=]
function GliderEquipment.equip(TargetPlayer: Player, GliderId: string): boolean
	if not GliderCatalog.Entries[GliderId] or not GliderEquipment.prepared(GliderId) then
		return false
	end
	if not BossProgress.equipGear(TargetPlayer, "gliders", GliderId) then
		return false
	end
	TestSelectionByPlayer[TargetPlayer] = nil
	return true
end

--[=[
	Binds the `EquipGlider` network callback and player cleanup listeners.
]=]
function GliderEquipment.start()
	if IsStarted then
		return
	end
	IsStarted = true

	Players.PlayerRemoving:Connect(function(LeavingPlayer: Player)
		LastRequestByPlayer[LeavingPlayer] = nil
		TestSelectionByPlayer[LeavingPlayer] = nil
	end)

	GliderNetwork.packets.EquipGlider.listen(function(GliderId: string, TargetPlayer: Player?)
		if not TargetPlayer or TargetPlayer.Parent ~= Players or not NetworkSchema.ValidString(GliderId, 1, 256) then
			return
		end
		const Now = os.clock()
		if Now - (LastRequestByPlayer[TargetPlayer] or -math.huge) < REQUEST_COOLDOWN then
			return
		end
		LastRequestByPlayer[TargetPlayer] = Now
		GliderEquipment.equip(TargetPlayer, GliderId)
	end)
end

return table.freeze(GliderEquipment)
