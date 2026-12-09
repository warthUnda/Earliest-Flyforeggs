--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Static References --
const PackagesFolder = ReplicatedStorage:WaitForChild("Packages") :: Folder

-- Libraries --
const Janitor = require(PackagesFolder:WaitForChild("Janitor"))
const Berths = require(script.Parent:WaitForChild("Berths"))
const StationsCollisionHelper = require(script.Parent:WaitForChild("StationsCollisionHelper"))

-- Configs --
export type Store = {
	visits: { [Player]: number? },
	lastVisitedOwner: { [Player]: number },
	friends: { [Player]: { [number]: boolean } },
	browsers: { [Player]: { berth: number, at: number } },
	requests: { [Player]: number },
	interactions: { [Player]: number },
	lockChecks: { [Player]: { [Player]: boolean } },
	owners: { [number]: Player },
	lifetimes: { [Player]: any },
}

-- Tables --
const StationsLifecycleHelper = {}

-- Functions --
-- ============================================================================
-- 1. STATION PLAYER LIFETIME, PERSISTENT RAMP STREAMING & DEPARTURE CLEANUP
-- ============================================================================

--[=[
	Binds character collision groups, station owner attributes, and visited-ramp streaming persistence for a player.
	@param StateStore Store -- Shared `Stations` state tables.
	@param TargetPlayer Player -- Joining or present player.
]=]
function StationsLifecycleHelper.watchPlayer(StateStore: Store, TargetPlayer: Player)
	if StateStore.lifetimes[TargetPlayer] then
		return
	end
	const Cleanup = Janitor.new()
	StateStore.lifetimes[TargetPlayer] = Cleanup

	const AssignedBerth = Berths.berthOf(TargetPlayer)
	if not AssignedBerth then
		Cleanup:Add(TargetPlayer:GetPropertyChangedSignal("RespawnLocation"):Connect(function()
			if Berths.berthOf(TargetPlayer) then
				StateStore.lifetimes[TargetPlayer] = nil
				Cleanup:Destroy()
				StationsLifecycleHelper.watchPlayer(StateStore, TargetPlayer)
			end
		end))
		return
	end

	StateStore.owners[AssignedBerth] = TargetPlayer
	const WorldRecord = Berths.worldOf(AssignedBerth)
	if WorldRecord then
		WorldRecord.plate:SetAttribute("StationOwnerUserId", TargetPlayer.UserId)
		WorldRecord.plate:SetAttribute("StationLocked", false)
	end

	local RetainedVisitedRamp: Model? = nil
	const function SyncVisitedRampPersistence()
		const VisitingBerth = StateStore.visits[TargetPlayer]
		const DestWorld = if VisitingBerth and VisitingBerth ~= AssignedBerth then Berths.worldOf(VisitingBerth) else nil
		const NextRamp = if DestWorld and DestWorld.ramp:IsA("Model") then DestWorld.ramp else nil
		if NextRamp == RetainedVisitedRamp then
			return
		end
		if RetainedVisitedRamp then
			RetainedVisitedRamp:RemovePersistentPlayer(TargetPlayer)
		end
		RetainedVisitedRamp = NextRamp
		if RetainedVisitedRamp then
			RetainedVisitedRamp:AddPersistentPlayer(TargetPlayer)
		end
	end

	Cleanup:Add(TargetPlayer:GetAttributeChangedSignal("VisitingBerth"):Connect(SyncVisitedRampPersistence))
	Cleanup:Add(function()
		if RetainedVisitedRamp and TargetPlayer.Parent == Players then
			RetainedVisitedRamp:RemovePersistentPlayer(TargetPlayer)
		end
	end, true)
	SyncVisitedRampPersistence()

	const CharGroup = StationsCollisionHelper.characterGroup(AssignedBerth)
	const function OnCharacterAdded(Character: Model)
		Cleanup:Remove("Character")
		StateStore.visits[TargetPlayer] = nil
		StateStore.browsers[TargetPlayer] = nil
		TargetPlayer:SetAttribute("VisitingBerth", nil)

		const CharCleanup = Janitor.new()
		Cleanup:Add(CharCleanup, "Destroy", "Character")
		const function AssignPartGroup(Descendant: Instance)
			if Descendant:IsA("BasePart") and Descendant.CollisionGroup == "Default" then
				Descendant.CollisionGroup = CharGroup
			end
		end
		for _, Descendant: Instance in ipairs(Character:GetDescendants()) do
			AssignPartGroup(Descendant)
		end
		CharCleanup:Add(Character.DescendantAdded:Connect(AssignPartGroup))
	end

	Cleanup:Add(TargetPlayer.CharacterAdded:Connect(OnCharacterAdded))
	if TargetPlayer.Character then
		OnCharacterAdded(TargetPlayer.Character)
	end
end

--[=[
	Cleans up station ownership, friendship caches, and visitors when a player leaves the server.
	@param StateStore Store -- Shared `Stations` state tables.
	@param LeavingPlayer Player -- Departing player.
	@param EjectVisitor (Player) -> () -- Callback returning remaining visitors to their own stations.
]=]
function StationsLifecycleHelper.onPlayerRemoving(
	StateStore: Store,
	LeavingPlayer: Player,
	EjectVisitor: (Player) -> ()
)
	local VacatedBerth: number? = nil
	for BerthNumber: number, OwnerPlayer: Player in pairs(StateStore.owners) do
		if OwnerPlayer == LeavingPlayer then
			VacatedBerth = BerthNumber
			StateStore.owners[BerthNumber] = nil
		end
	end

	StateStore.visits[LeavingPlayer] = nil
	StateStore.friends[LeavingPlayer] = nil
	StateStore.browsers[LeavingPlayer] = nil
	StateStore.requests[LeavingPlayer] = nil
	StateStore.lastVisitedOwner[LeavingPlayer] = nil
	StateStore.interactions[LeavingPlayer] = nil
	StateStore.lockChecks[LeavingPlayer] = nil

	for _, ActiveChecks in pairs(StateStore.lockChecks) do
		ActiveChecks[LeavingPlayer] = nil
	end
	if StateStore.lifetimes[LeavingPlayer] then
		StateStore.lifetimes[LeavingPlayer]:Destroy()
		StateStore.lifetimes[LeavingPlayer] = nil
	end

	if VacatedBerth then
		const WorldRecord = Berths.worldOf(VacatedBerth)
		if WorldRecord then
			WorldRecord.plate:SetAttribute("StationOwnerUserId", nil)
			WorldRecord.plate:SetAttribute("StationLocked", false)
		end
		for VisitorPlayer: Player, VisitingBerth: number? in pairs(StateStore.visits) do
			if VisitingBerth == VacatedBerth then
				EjectVisitor(VisitorPlayer)
			end
		end
	end

	for _, FriendCache in pairs(StateStore.friends) do
		FriendCache[LeavingPlayer.UserId] = nil
	end
end

return table.freeze(StationsLifecycleHelper)
