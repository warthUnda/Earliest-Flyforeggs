--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const UtilitiesFolder = SharedFolder:WaitForChild("Utilities") :: Folder
const ObjectsFolder = script.Parent.Parent.Parent :: Folder
const FlightControllerFolder = ObjectsFolder:WaitForChild("Flight"):WaitForChild("Controller") :: Folder

-- Libraries --
const GliderNetwork = require(UtilitiesFolder.Network.Controller.GliderNetwork)
const Berths = require(script.Parent:WaitForChild("Berths"))
const StationsCollisionHelper = require(script.Parent:WaitForChild("StationsCollisionHelper"))
const StationsLifecycleHelper = require(script.Parent:WaitForChild("StationsLifecycleHelper"))
const RideState = require(FlightControllerFolder:WaitForChild("RideState"))

-- Configs --
const TELEPORTER_RANGE = 18
const VISIT_COOLDOWN = 0.4
const INTERACT_COOLDOWN = 0.35
const BROWSER_EXPIRY_SECONDS = 120

-- Variables --
local IsStarted = false

-- Tables --
const StateStore: StationsLifecycleHelper.Store = {
	visits = {},
	lastVisitedOwner = {},
	friends = {},
	browsers = {},
	requests = {},
	interactions = {},
	lockChecks = {},
	owners = {},
	lifetimes = {},
}
const Stations = {}

-- Functions --
-- ============================================================================
-- 1. STATION ACCESS, VISITING & LOCK MANAGEMENT
-- ============================================================================

--[=[
	Checks whether a player is allowed to occupy or visit a target station berth.
	@param TargetPlayer Player -- Player requesting access.
	@param BerthNumber number -- Target station berth index.
	@return boolean -- True when owned, unlocked, or permitted via friendship.
]=]
function Stations.allowed(TargetPlayer: Player, BerthNumber: number): boolean
	const WorldRecord = Berths.worldOf(BerthNumber)
	const BerthOwner = Berths.ownerOf(BerthNumber)
	if TargetPlayer.Parent ~= Players or not BerthOwner or BerthOwner:GetAttribute("OnboardingRestoring") == true or not WorldRecord then
		return false
	end
	if BerthOwner == TargetPlayer or WorldRecord.plate:GetAttribute("StationLocked") ~= true then
		return true
	end
	const FriendCache = StateStore.friends[TargetPlayer]
	return FriendCache ~= nil and FriendCache[BerthOwner.UserId] == true
end

--[=[
	Returns the berth a player currently occupies (visited station if permitted, otherwise own berth).
	@param TargetPlayer Player -- Player to query.
	@return number? -- Active berth index or nil.
]=]
function Stations.currentOf(TargetPlayer: Player): number?
	const VisitedBerth = StateStore.visits[TargetPlayer]
	if VisitedBerth and Stations.allowed(TargetPlayer, VisitedBerth) then
		return VisitedBerth
	end
	return Berths.berthOf(TargetPlayer)
end

--[=[
	Determines which berth a player should return to after a run, clearing visits when carrying an egg.
	@param TargetPlayer Player -- Returning player.
	@param HasEgg boolean -- Whether the player captured an egg during the run.
	@return number? -- Destination berth index.
]=]
function Stations.returnOf(TargetPlayer: Player, HasEgg: boolean): number?
	if HasEgg then
		StateStore.visits[TargetPlayer] = nil
		TargetPlayer:SetAttribute("VisitingBerth", nil)
	end
	return Stations.currentOf(TargetPlayer)
end

const function PlaceAtStation(TargetPlayer: Player, BerthNumber: number): boolean
	const WorldRecord = Berths.worldOf(BerthNumber)
	const Character = TargetPlayer.Character
	const RootPart = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
	const Humanoid = if Character then Character:FindFirstChildOfClass("Humanoid") else nil
	if not WorldRecord or not Character or not RootPart or not RootPart:IsA("BasePart") or not Humanoid or Humanoid.Health <= 0 then
		return false
	end

	const VisitedValue = if BerthNumber ~= Berths.berthOf(TargetPlayer) then BerthNumber else nil
	StateStore.visits[TargetPlayer] = VisitedValue
	TargetPlayer:SetAttribute("VisitingBerth", VisitedValue)
	Character:PivotTo(WorldRecord.spawn.CFrame * CFrame.new(0, 5, 0))
	RootPart.AssemblyLinearVelocity, RootPart.AssemblyAngularVelocity = Vector3.zero, Vector3.zero
	return true
end

const function EjectVisitor(VisitorPlayer: Player)
	StateStore.visits[VisitorPlayer], StateStore.browsers[VisitorPlayer] = nil, nil
	VisitorPlayer:SetAttribute("VisitingBerth", nil)
	RideState.get().cancel(VisitorPlayer)
	const OwnBerth = Berths.berthOf(VisitorPlayer)
	if OwnBerth then
		PlaceAtStation(VisitorPlayer, OwnBerth)
	end
	GliderNetwork.packets.StationNotice.sendTo("Returning to your base.", VisitorPlayer)
end

const function CheckFriendship(VisitorPlayer: Player, OwnerPlayer: Player?): boolean
	if not OwnerPlayer or OwnerPlayer == VisitorPlayer then
		return OwnerPlayer == VisitorPlayer
	end
	const CallOk: boolean, IsFriend: any = pcall(VisitorPlayer.IsFriendsWithAsync, VisitorPlayer, OwnerPlayer.UserId)
	if VisitorPlayer.Parent ~= Players or OwnerPlayer.Parent ~= Players then
		return false
	end
	const FriendCache = StateStore.friends[VisitorPlayer] or {}
	StateStore.friends[VisitorPlayer] = FriendCache
	const Allowed = CallOk and IsFriend == true
	FriendCache[OwnerPlayer.UserId] = Allowed
	return Allowed
end

const function ToggleStationLock(OwnerPlayer: Player, BerthNumber: number)
	const WorldRecord = if Berths.ownerOf(BerthNumber) == OwnerPlayer then Berths.worldOf(BerthNumber) else nil
	if not WorldRecord then
		return
	end
	const NowLocked = WorldRecord.plate:GetAttribute("StationLocked") ~= true
	WorldRecord.plate:SetAttribute("StationLocked", NowLocked)
	GliderNetwork.packets.StationNotice.sendTo(
		if NowLocked then "Base locked. Friends can still visit." else "Base unlocked.",
		OwnerPlayer
	)
	if not NowLocked then
		return
	end

	const ActiveChecks = StateStore.lockChecks[OwnerPlayer] or {}
	StateStore.lockChecks[OwnerPlayer] = ActiveChecks
	for VisitorPlayer: Player, VisitingBerth: number? in pairs(StateStore.visits) do
		if VisitingBerth == BerthNumber and not ActiveChecks[VisitorPlayer] then
			ActiveChecks[VisitorPlayer] = true
			task.spawn(function()
				CheckFriendship(VisitorPlayer, OwnerPlayer)
				ActiveChecks[VisitorPlayer] = nil
				if StateStore.visits[VisitorPlayer] == BerthNumber and not Stations.allowed(VisitorPlayer, BerthNumber) then
					EjectVisitor(VisitorPlayer)
				end
			end)
		end
	end
end

const function IsNearTeleporter(TargetPlayer: Player, BerthNumber: number): boolean
	const WorldRecord = Berths.worldOf(BerthNumber)
	const TeleporterModel = if WorldRecord then WorldRecord.plate:FindFirstChild("Teleporter") else nil
	const Character = TargetPlayer.Character
	const RootPart = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
	return TeleporterModel ~= nil
		and TeleporterModel:IsA("Model")
		and RootPart ~= nil
		and RootPart:IsA("BasePart")
		and (RootPart.Position - TeleporterModel:GetPivot().Position).Magnitude <= TELEPORTER_RANGE
end

--[=[
	Server callback handling a player's request to teleport into another player's station berth.
	@param TargetPlayer Player -- Player requesting teleportation.
	@param BerthNumber number -- Requested destination berth index.
	@return (boolean, string) -- Success flag and human-readable status message.
]=]
function Stations.visit(TargetPlayer: Player, BerthNumber: number): (boolean, string)
	const Now = os.clock()
	if Now - (StateStore.requests[TargetPlayer] or -math.huge) < VISIT_COOLDOWN then
		return false, "Please wait."
	end
	StateStore.requests[TargetPlayer] = Now

	const Browser = StateStore.browsers[TargetPlayer]
	if not Browser or Now - Browser.at > BROWSER_EXPIRY_SECONDS or not IsNearTeleporter(TargetPlayer, Browser.berth) or RideState.get().phaseOf(TargetPlayer) ~= nil then
		return false, "Use a teleporter to visit a base."
	end

	const BerthOwner = Berths.ownerOf(BerthNumber)
	const WorldRecord = Berths.worldOf(BerthNumber)
	if not WorldRecord then
		return false, "This base is unavailable."
	end
	if not BerthOwner then
		return false, "This base is empty."
	end

	if WorldRecord.plate:GetAttribute("StationLocked") == true then
		StateStore.requests[TargetPlayer] = math.huge
		CheckFriendship(TargetPlayer, BerthOwner)
		if TargetPlayer.Parent == Players then
			StateStore.requests[TargetPlayer] = os.clock()
		end
	end

	if Berths.ownerOf(BerthNumber) ~= BerthOwner or not Stations.allowed(TargetPlayer, BerthNumber) then
		return false, "This base is locked."
	end
	if StateStore.browsers[TargetPlayer] ~= Browser or not IsNearTeleporter(TargetPlayer, Browser.berth) or RideState.get().phaseOf(TargetPlayer) ~= nil then
		return false, "Use a teleporter to visit a base."
	end
	if not PlaceAtStation(TargetPlayer, BerthNumber) then
		return false, "Your character is not ready."
	end

	if BerthOwner ~= TargetPlayer then
		StateStore.lastVisitedOwner[TargetPlayer] = BerthOwner.UserId
	end
	StateStore.browsers[TargetPlayer] = nil
	return true, "Entered base."
end

--[=[
	Handles teleporter prompt interactions for opening the station browser or toggling base lock.
	@param TargetPlayer Player -- Interacting player.
	@param BerthNumber number -- Berth index of the teleporter used.
	@param IsLocking boolean -- True when the lock prompt was triggered.
]=]
function Stations.interact(TargetPlayer: Player, BerthNumber: number, IsLocking: boolean)
	const Now = os.clock()
	if Now - (StateStore.interactions[TargetPlayer] or -math.huge) < INTERACT_COOLDOWN then
		return
	end
	StateStore.interactions[TargetPlayer] = Now
	if not IsNearTeleporter(TargetPlayer, BerthNumber) or RideState.get().phaseOf(TargetPlayer) ~= nil then
		return
	end
	if IsLocking then
		ToggleStationLock(TargetPlayer, BerthNumber)
		return
	end

	StateStore.browsers[TargetPlayer] = { berth = BerthNumber, at = os.clock() }
	const LastOwnerUserId = StateStore.lastVisitedOwner[TargetPlayer]
	const LastOwner = if LastOwnerUserId then Players:GetPlayerByUserId(LastOwnerUserId) else nil
	const RememberedBerth = if LastOwner then Berths.berthOf(LastOwner) else nil
	GliderNetwork.packets.OpenStationBrowser.sendTo(RememberedBerth or (BerthNumber % Berths.stationCount + 1), TargetPlayer)
end

--[=[
	Initializes station collision groups, pet boundaries, teleporter prompts, and visit networking.
]=]
function Stations.start()
	if IsStarted then
		return
	end
	IsStarted = true

	StationsCollisionHelper.registerCollisionGroups(Berths.stationCount)
	for BerthNumber = 1, Berths.stationCount do
		const WorldRecord = Berths.worldOf(BerthNumber)
		if not WorldRecord then
			continue
		end
		Workspace:SetAttribute(`Station{BerthNumber}Position`, WorldRecord.plate.Position)
		StationsCollisionHelper.buildPetBoundaries(WorldRecord.plate)
		for _, Descendant: Instance in ipairs(WorldRecord.plate:GetDescendants()) do
			StationsCollisionHelper.bindPrivateFixture(Descendant, WorldRecord.plate, BerthNumber)
		end
		WorldRecord.plate.DescendantAdded:Connect(function(Descendant: Instance)
			StationsCollisionHelper.bindPrivateFixture(Descendant, WorldRecord.plate, BerthNumber)
		end)
		StationsCollisionHelper.mountTeleporterPrompts(WorldRecord.plate, BerthNumber, Stations.interact)
	end

	GliderNetwork.queries.VisitStation.listen(function(BerthNumber: number, TargetPlayer: Player): GliderNetwork.ActionResponse
		if TargetPlayer.Parent ~= Players then
			return { ok = false, message = "Disconnected" }
		end
		const Succeeded: boolean, Reason: string = Stations.visit(TargetPlayer, BerthNumber)
		return { ok = Succeeded, message = Reason }
	end)
	Players.PlayerAdded:Connect(function(JoiningPlayer: Player)
		StationsLifecycleHelper.watchPlayer(StateStore, JoiningPlayer)
	end)
	Players.PlayerRemoving:Connect(function(LeavingPlayer: Player)
		StationsLifecycleHelper.onPlayerRemoving(StateStore, LeavingPlayer, EjectVisitor)
	end)
	for _, PresentPlayer: Player in ipairs(Players:GetPlayers()) do
		StationsLifecycleHelper.watchPlayer(StateStore, PresentPlayer)
	end
end

return table.freeze(Stations)
