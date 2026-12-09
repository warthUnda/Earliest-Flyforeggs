--!strict
--!native
--!optimize 2

-- Services --
const Players = game:GetService("Players") :: Players
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const PackagesFolder = ReplicatedStorage:WaitForChild("Packages") :: Folder
const CoreFolder = script.Parent.Parent:WaitForChild("Core") :: Folder

-- Libraries --
const Charm = require(PackagesFolder:WaitForChild("Charm"))
const SystemsConfigs = require(SharedFolder:WaitForChild("SystemsConfigs"))
const BerthRules = require(CoreFolder:WaitForChild("BerthRules"))
const PlateFence = require(CoreFolder:WaitForChild("PlateFence"))
const StationLayout = require(CoreFolder:WaitForChild("StationLayout"))
const Sleds = require(script.Parent:WaitForChild("Sleds"))

-- Configs --
const BERTH_COUNT = 6
const START_OFFSET_X = SystemsConfigs.CourseLayout.StartOffsetX

export type Berth = number
export type BerthWorld = { plate: BasePart, spawn: SpawnLocation, ramp: Instance }

-- Tables --
const RampPlacements = {
	[1] = Vector3.new(-174.0205, 5.8588, -718.3732),
	[2] = Vector3.new(-175.8643, 5.8588, -956.3661),
	[3] = Vector3.new(-176.7087, 5.8588, -1065.3629),
	[4] = Vector3.new(-178.5525, 5.8587, -1303.3557),
	[5] = Vector3.new(-179.3582, 5.8587, -1407.3525),
	[6] = Vector3.new(-181.2020, 5.8587, -1645.3453),
} :: { [Berth]: Vector3 }

const Worlds = {} :: { [Berth]: BerthWorld }
const BerthNumbers = {} :: { Berth }
const BerthsAtom = Charm.atom({} :: BerthRules.Occupants<Player>)
const SpawnConnections = {} :: { [Player]: RBXScriptConnection }
const Berths = { stationCount = BERTH_COUNT }

-- Functions --
-- ============================================================================
-- 1. FOOTPRINT & WORLD RESOLUTION
-- ============================================================================

const function WithinFootprint(TargetPart: BasePart, WorldPosition: Vector3): boolean
	const LocalPoint = TargetPart.CFrame:PointToObjectSpace(WorldPosition)
	const HeightAboveTop = LocalPoint.Y - TargetPart.Size.Y * 0.5
	const InXZ = math.abs(LocalPoint.X) <= TargetPart.Size.X * 0.5 and math.abs(LocalPoint.Z) <= TargetPart.Size.Z * 0.5
	return InXZ and HeightAboveTop >= -4 and HeightAboveTop <= 32
end

--[=[
	Tests whether a world position lies inside a station plate or its attached grow patch.
	@param Plate BasePart -- Station base plate.
	@param WorldPosition Vector3 -- World-space query point.
	@return boolean -- True when inside the station footprint.
]=]
function Berths.contains(Plate: BasePart, WorldPosition: Vector3): boolean
	if WithinFootprint(Plate, WorldPosition) then
		return true
	end
	const GrowPatch = Plate:FindFirstChild("GrowPatch")
	return GrowPatch ~= nil and GrowPatch:IsA("BasePart") and WithinFootprint(GrowPatch, WorldPosition)
end

--[=[
	Resolves the world instances (plate, spawn, ramp) belonging to a numbered berth.
	@param BerthNumber Berth -- Station berth index (`1..6`).
	@return BerthWorld? -- Resolved berth world record, or nil when incomplete.
]=]
function Berths.worldOf(BerthNumber: Berth): BerthWorld?
	const PlateInstance = Workspace:FindFirstChild("PlayerPlate" .. BerthNumber)
	const SpawnInstance = if PlateInstance then PlateInstance:FindFirstChild("SpawnLocation" .. BerthNumber) else nil
	local RampInstance = Workspace:FindFirstChild("MegaRamp" .. BerthNumber)

	if not RampInstance and RampPlacements[BerthNumber] then
		const StandInRamp = Instance.new("Model")
		StandInRamp.Name = "MegaRamp" .. BerthNumber
		const StoredOffset = if PlateInstance then PlateInstance:GetAttribute("StationRampOffset") else nil
		const PivotTransform = if PlateInstance and PlateInstance:IsA("BasePart") and typeof(StoredOffset) == "CFrame"
			then PlateInstance.CFrame * StoredOffset
			else CFrame.new(RampPlacements[BerthNumber] + Vector3.new(START_OFFSET_X, 0, 0))
		StandInRamp:PivotTo(PivotTransform)
		StandInRamp.Parent = Workspace
		RampInstance = StandInRamp
	end

	if not PlateInstance or not PlateInstance:IsA("BasePart") then
		return nil
	end
	if not SpawnInstance or not SpawnInstance:IsA("SpawnLocation") or not RampInstance then
		return nil
	end
	return { plate = PlateInstance, spawn = SpawnInstance, ramp = RampInstance }
end

const function InitializeWorlds()
	const AuthoredPlate = Workspace:FindFirstChild("PlayerPlate1")
	const AuthoredSpawn = if AuthoredPlate then AuthoredPlate:FindFirstChild("SpawnLocation1") else nil
	const AuthoredShop = if AuthoredPlate then AuthoredPlate:FindFirstChild("ShopStand") else nil
	local SpawnOffset: Vector3? = nil
	local ShopOffset: Vector3? = nil

	const HasAuthored = AuthoredPlate
		and AuthoredPlate:IsA("BasePart")
		and AuthoredSpawn
		and AuthoredSpawn:IsA("BasePart")
		and AuthoredShop
		and (AuthoredShop:IsA("Model") or AuthoredShop:IsA("BasePart"))
	if HasAuthored then
		const PlateRef = AuthoredPlate :: BasePart
		const SpawnRef = AuthoredSpawn :: BasePart
		const ShopRef = AuthoredShop :: PVInstance
		SpawnOffset = PlateRef.CFrame:PointToObjectSpace(SpawnRef.Position)
		ShopOffset = PlateRef.CFrame:PointToObjectSpace(ShopRef:GetPivot().Position)
	end

	for BerthNumber = 1, BERTH_COUNT do
		const WorldRecord = Berths.worldOf(BerthNumber)
		if not WorldRecord then
			warn(`[Berths] berth {BerthNumber} is incomplete and will not be assigned`)
			continue
		end
		if WorldRecord.ramp:IsA("Model") then
			WorldRecord.ramp.ModelStreamingMode = Enum.ModelStreamingMode.PersistentPerPlayer
		end
		if AuthoredPlate and AuthoredPlate:IsA("BasePart") then
			const RampPv = if WorldRecord.ramp:IsA("PVInstance") then WorldRecord.ramp else nil
			StationLayout.align(AuthoredPlate, WorldRecord.plate, RampPv)
			StationLayout.apply(AuthoredPlate, WorldRecord.plate)
		end
		if SpawnOffset and ShopOffset and AuthoredSpawn and AuthoredSpawn:IsA("BasePart") then
			const WorldSpawnPos = WorldRecord.plate.CFrame:PointToWorldSpace(SpawnOffset)
			const WorldShopPos = WorldRecord.plate.CFrame:PointToWorldSpace(ShopOffset)
			WorldRecord.spawn.CFrame = CFrame.lookAt(
				WorldSpawnPos,
				Vector3.new(WorldShopPos.X, WorldSpawnPos.Y, WorldShopPos.Z)
			)
			WorldRecord.spawn.Size = AuthoredSpawn.Size
		end

		WorldRecord.spawn.Transparency, WorldRecord.spawn.CastShadow = 1, false
		WorldRecord.spawn.CanCollide, WorldRecord.spawn.CanTouch, WorldRecord.spawn.CanQuery = false, false, false
		for _, Descendant: Instance in ipairs(WorldRecord.spawn:GetDescendants()) do
			if Descendant:IsA("Decal") then
				Descendant.Transparency = 1
			end
		end

		PlateFence.build(WorldRecord.plate)
		if not Sleds.prepare(WorldRecord.ramp) then
			warn(`[Berths] berth {BerthNumber} has no sled in the world, so none will spawn`)
		end
		Worlds[BerthNumber] = WorldRecord
		table.insert(BerthNumbers, BerthNumber)
	end
end

InitializeWorlds()

-- ============================================================================
-- 2. OCCUPANCY QUERIES & PLAYER LIFECYCLE
-- ============================================================================

--[=[
	Returns the player currently occupying a given berth number, if any.
	@param BerthNumber number -- Berth number (`1..6`).
	@return Player? -- Occupying player or nil.
]=]
function Berths.ownerOf(BerthNumber: number): Player?
	return BerthsAtom()[BerthNumber]
end

--[=[
	Returns the berth number currently assigned to a player, or nil.
	@param TargetPlayer Player -- Player to query.
	@return Berth? -- Assigned berth number or nil.
]=]
function Berths.berthOf(TargetPlayer: Player): Berth?
	return BerthRules.berthOf(BerthsAtom(), BerthNumbers, TargetPlayer)
end

--[=[
	Validates server-authoritative proximity and ownership of a physical station button.
	@param TargetPlayer Player -- Player pressing or stepping on the button.
	@param ButtonInstance Instance -- Candidate button model instance.
	@param ExpectedName string -- Expected child name on the station plate.
	@param MaxRange number -- Maximum permitted distance in studs.
	@param StationOverride number? -- Optional explicit berth override (e.g., public GoButton).
	@return BerthWorld? -- Verified berth world record, or nil on validation failure.
]=]
function Berths.buttonWorldFor(
	TargetPlayer: Player,
	ButtonInstance: Instance,
	ExpectedName: string,
	MaxRange: number,
	StationOverride: number?
): BerthWorld?
	if TargetPlayer.Parent ~= Players then
		return nil
	end
	const TargetBerth = StationOverride or Berths.berthOf(TargetPlayer)
	const WorldRecord = if TargetBerth then Worlds[TargetBerth] else nil
	if not WorldRecord or not WorldRecord.plate:IsDescendantOf(Workspace) or not ButtonInstance:IsA("Model") then
		return nil
	end
	if ButtonInstance ~= WorldRecord.plate:FindFirstChild(ExpectedName) then
		return nil
	end

	const ButtonPart = ButtonInstance:FindFirstChild("Button")
	const Character = TargetPlayer.Character
	const Humanoid = if Character then Character:FindFirstChildOfClass("Humanoid") else nil
	const RootPart = if Character then Character:FindFirstChild("HumanoidRootPart") else nil
	const ValidRider = ButtonPart
		and ButtonPart:IsA("BasePart")
		and Character
		and Character:IsDescendantOf(Workspace)
		and Humanoid
		and Humanoid.Health > 0
		and RootPart
		and RootPart:IsA("BasePart")
	if not ValidRider then
		return nil
	end

	const Distance = ((RootPart :: BasePart).Position - (ButtonPart :: BasePart).Position).Magnitude
	if Distance ~= Distance or Distance == math.huge or Distance > MaxRange then
		return nil
	end
	return WorldRecord
end

const function ClaimBerth(TargetPlayer: Player): Berth?
	local GrantedBerth: Berth? = nil
	BerthsAtom(function(CurrentOccupants: BerthRules.Occupants<Player>)
		const NextOccupants, Claimed = BerthRules.claim(CurrentOccupants, BerthNumbers, TargetPlayer)
		GrantedBerth = Claimed
		return NextOccupants
	end)
	return GrantedBerth
end

const function ReleaseBerth(TargetPlayer: Player)
	const ExistingConnection = SpawnConnections[TargetPlayer]
	if ExistingConnection then
		ExistingConnection:Disconnect()
		SpawnConnections[TargetPlayer] = nil
	end
	const HeldBerth = Berths.berthOf(TargetPlayer)
	if HeldBerth then
		Sleds.despawn(Worlds[HeldBerth].ramp)
		Worlds[HeldBerth].ramp:SetAttribute("EquippedSledId", nil)
	end
	BerthsAtom(function(CurrentOccupants: BerthRules.Occupants<Player>)
		return BerthRules.release(CurrentOccupants, BerthNumbers, TargetPlayer)
	end)
end

const function OnPlayerAdded(TargetPlayer: Player)
	const AssignedBerth = ClaimBerth(TargetPlayer)
	if not AssignedBerth then
		warn(`[Berths] no free berth for {TargetPlayer.Name}, all {BERTH_COUNT} are in use`)
		TargetPlayer:Kick("This server is full. Please join another server.")
		return
	end

	const WorldRecord = Worlds[AssignedBerth]
	TargetPlayer.RespawnLocation = WorldRecord.spawn
	if WorldRecord.ramp:IsA("Model") then
		WorldRecord.ramp:AddPersistentPlayer(TargetPlayer)
	end

	const function OnCharacterAdded(Character: Model)
		const RootPart = Character:WaitForChild("HumanoidRootPart", 10)
		if RootPart and TargetPlayer.Character == Character and Berths.berthOf(TargetPlayer) == AssignedBerth then
			Character:PivotTo(WorldRecord.spawn.CFrame * CFrame.new(0, 5, 0))
		end
	end

	SpawnConnections[TargetPlayer] = TargetPlayer.CharacterAdded:Connect(OnCharacterAdded)
	if TargetPlayer.Character then
		task.spawn(OnCharacterAdded, TargetPlayer.Character)
	end

	WorldRecord.ramp:SetAttribute("EquippedSledId", TargetPlayer:GetAttribute("EquippedSledId"))
	if not Sleds.spawn(WorldRecord.ramp) then
		warn(`[Berths] berth {AssignedBerth} has no sled to spawn for {TargetPlayer.Name}`)
	end
	print(`[Berths] {TargetPlayer.Name} assigned to berth {AssignedBerth}`)
end

--[=[
	Starts berth lifecycle management and assigns stations to joining and present players.
]=]
function Berths.start()
	if Players.MaxPlayers ~= BERTH_COUNT then
		warn(`[Berths] place limit is {Players.MaxPlayers}; set Maximum Visitor Count to {BERTH_COUNT} in Creator Dashboard`)
	end
	Players.PlayerAdded:Connect(OnPlayerAdded)
	Players.PlayerRemoving:Connect(ReleaseBerth)
	for _, PresentPlayer: Player in ipairs(Players:GetPlayers()) do
		OnPlayerAdded(PresentPlayer)
	end
	print(`[Berths] ready, {#BerthNumbers} of {BERTH_COUNT} berths in circulation`)
end

return table.freeze(Berths)
