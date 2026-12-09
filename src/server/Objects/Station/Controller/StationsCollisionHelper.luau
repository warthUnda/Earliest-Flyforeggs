--!strict
--!native
--!optimize 2

-- Services --
const PhysicsService = game:GetService("PhysicsService") :: PhysicsService
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage

-- Configs --
const PET_BOUNDARY_GROUP = "PetStationBoundary"

-- Tables --
const PrivateFixtureNames = {
	RampButton = true,
	LipButton = true,
	DashButton = true,
	SledButton = true,
	UpgradeSign = true,
	FuseMachine = true,
} :: { [string]: boolean }

const StationsCollisionHelper = {
	PET_BOUNDARY_GROUP = PET_BOUNDARY_GROUP,
}

-- Functions --
-- ============================================================================
-- 1. COLLISION GROUPS & PRIVATE FIXTURE ISOLATION
-- ============================================================================

--[=[
	Returns the collision group name assigned to owner-only station fixtures for a berth.
	@param BerthNumber number -- Berth index (`1..6`).
	@return string -- Collision group identifier.
]=]
function StationsCollisionHelper.privateGroup(BerthNumber: number): string
	return `StationProps{BerthNumber}`
end

--[=[
	Returns the collision group name assigned to the station owner's character parts.
	@param BerthNumber number -- Berth index (`1..6`).
	@return string -- Collision group identifier.
]=]
function StationsCollisionHelper.characterGroup(BerthNumber: number): string
	return `StationCharacter{BerthNumber}`
end

--[=[
	Registers per-berth prop, character, and pet boundary collision groups and configures their matrix.
	@param StationCount number -- Total number of station berths.
]=]
function StationsCollisionHelper.registerCollisionGroups(StationCount: number)
	if not PhysicsService:IsCollisionGroupRegistered(PET_BOUNDARY_GROUP) then
		PhysicsService:RegisterCollisionGroup(PET_BOUNDARY_GROUP)
	end
	for BerthNumber = 1, StationCount do
		for _, GroupName: string in ipairs({
			StationsCollisionHelper.privateGroup(BerthNumber),
			StationsCollisionHelper.characterGroup(BerthNumber),
		}) do
			if not PhysicsService:IsCollisionGroupRegistered(GroupName) then
				PhysicsService:RegisterCollisionGroup(GroupName)
			end
		end
	end

	const RegisteredGroups = PhysicsService:GetRegisteredCollisionGroups()
	for BerthNumber = 1, StationCount do
		const CharGroup = StationsCollisionHelper.characterGroup(BerthNumber)
		const PropGroup = StationsCollisionHelper.privateGroup(BerthNumber)
		for _, GroupInfo in ipairs(RegisteredGroups) do
			const GroupName = GroupInfo.name
			const OwnerVisible = GroupName == "Default" or GroupName == CharGroup
			PhysicsService:CollisionGroupSetCollidable(PropGroup, GroupName, OwnerVisible or GroupName == "PetMovement")
		end
	end

	for _, GroupInfo in ipairs(RegisteredGroups) do
		const GroupName = GroupInfo.name
		PhysicsService:CollisionGroupSetCollidable(PET_BOUNDARY_GROUP, GroupName, GroupName == "PetMovement")
	end
end

--[=[
	Assigns a descendant part under a station plate to the berth's private or public collision group.
	@param TargetInstance Instance -- Descendant added or scanned under the plate.
	@param Plate BasePart -- Owning station plate.
	@param BerthNumber number -- Station berth index.
]=]
function StationsCollisionHelper.bindPrivateFixture(TargetInstance: Instance, Plate: BasePart, BerthNumber: number)
	if not TargetInstance:IsA("BasePart") then
		return
	end
	local TopFixture: Instance = TargetInstance
	while TopFixture.Parent and TopFixture.Parent ~= Plate do
		TopFixture = TopFixture.Parent
	end
	if PrivateFixtureNames[TopFixture.Name] or TopFixture:GetAttribute("OwnerOnlyStationFixture") == true then
		TargetInstance.CollisionGroup = StationsCollisionHelper.privateGroup(BerthNumber)
	elseif TopFixture.Name == "GoButton" then
		TargetInstance.CollisionGroup = "Default"
	end
end

-- ============================================================================
-- 2. PET ROAM EXCLUSION VOLUMES & TELEPORTER PROMPTS
-- ============================================================================

--[=[
	Constructs invisible vertical collision columns around station fixtures to prevent pet roaming overlap.
	@param Plate BasePart -- Station base plate to partition.
]=]
function StationsCollisionHelper.buildPetBoundaries(Plate: BasePart)
	local LowBound = Vector3.one * math.huge
	local HighBound = -Vector3.one * math.huge

	const function IncludeBox(BoxFrame: CFrame, BoxSize: Vector3)
		for SignX = -1, 1, 2 do
			for SignY = -1, 1, 2 do
				for SignZ = -1, 1, 2 do
					const WorldCorner = BoxFrame * (BoxSize * Vector3.new(SignX, SignY, SignZ) * 0.5)
					const LocalCorner = Plate.CFrame:PointToObjectSpace(WorldCorner)
					LowBound = LowBound:Min(LocalCorner)
					HighBound = HighBound:Max(LocalCorner)
				end
			end
		end
	end

	const function IncludeModel(ChildName: string)
		const FoundModel = Plate:FindFirstChild(ChildName)
		if FoundModel and FoundModel:IsA("Model") then
			const BoxFrame: CFrame, BoxSize: Vector3 = FoundModel:GetBoundingBox()
			IncludeBox(BoxFrame, BoxSize)
		end
	end

	const function EmitColumn(ColumnName: string)
		if LowBound.X == math.huge then
			return
		end
		const PaddedLow = Vector3.new(LowBound.X - 3, Plate.Size.Y * 0.5, LowBound.Z - 3)
		const PaddedHigh = Vector3.new(HighBound.X + 3, Plate.Size.Y * 0.5 + 256, HighBound.Z + 3)
		const ExistingPart = Plate:FindFirstChild(ColumnName)
		const BoundaryPart = if ExistingPart and ExistingPart:IsA("Part") then ExistingPart else Instance.new("Part")
		BoundaryPart.Name = ColumnName
		BoundaryPart.Size = PaddedHigh - PaddedLow
		BoundaryPart.CFrame = Plate.CFrame * CFrame.new((PaddedLow + PaddedHigh) * 0.5)
		BoundaryPart.Anchored = true
		BoundaryPart.Transparency = 1
		BoundaryPart.CanCollide = true
		BoundaryPart.CanQuery = true
		BoundaryPart.CanTouch = false
		BoundaryPart.CastShadow = false
		BoundaryPart.CollisionGroup = PET_BOUNDARY_GROUP
		BoundaryPart:SetAttribute("PetRoamExclusion", true)
		BoundaryPart.Parent = Plate
		LowBound = Vector3.one * math.huge
		HighBound = -Vector3.one * math.huge
	end

	const DressingBank = ReplicatedStorage:FindFirstChild("StationDressing")
	const OriginAttr = if DressingBank then DressingBank:GetAttribute("OriginCFrame") else nil
	if DressingBank and typeof(OriginAttr) == "CFrame" then
		for _, Template: Instance in ipairs(DressingBank:GetChildren()) do
			if Template:IsA("Model") and Template.Name:match("^kite_") then
				const BoxFrame: CFrame, BoxSize: Vector3 = Template:GetBoundingBox()
				IncludeBox(Plate.CFrame * OriginAttr:ToObjectSpace(BoxFrame), BoxSize)
				break
			end
		end
	end

	IncludeModel("ShopStand")
	const ShopEdgeX = LowBound.X
	EmitColumn("KitePetBoundary")

	IncludeModel("SledButton")
	IncludeModel("CommunityRewardChest")
	if LowBound.X < math.huge then
		LowBound = Vector3.new(math.min(LowBound.X, -Plate.Size.X * 0.5), LowBound.Y, LowBound.Z)
	end
	if LowBound.X < math.huge and ShopEdgeX < math.huge then
		HighBound = Vector3.new(math.max(HighBound.X, ShopEdgeX), HighBound.Y, HighBound.Z)
	end
	EmitColumn("SledPetBoundary")

	for _, ButtonName: string in ipairs({ "GoButton", "RampButton", "LipButton", "DashButton" }) do
		IncludeModel(ButtonName)
	end
	if LowBound.X < math.huge then
		LowBound = Vector3.new(
			math.min(LowBound.X, -Plate.Size.X * 0.5),
			LowBound.Y,
			math.min(LowBound.Z, -Plate.Size.Z * 0.5)
		)
	end
	EmitColumn("ButtonsPetBoundary")

	IncludeModel("FuseMachine")
	if LowBound.X < math.huge then
		LowBound = Vector3.new(math.min(LowBound.X, -Plate.Size.X * 0.5), LowBound.Y, LowBound.Z)
		HighBound = Vector3.new(HighBound.X, HighBound.Y, math.max(HighBound.Z, Plate.Size.Z * 0.5))
	end
	EmitColumn("FusePetBoundary")
end

--[=[
	Attaches Visit Bases and Lock Base ProximityPrompts onto a station teleporter fixture.
	@param Plate BasePart -- Station base plate owning the teleporter.
	@param BerthNumber number -- Station berth index.
	@param OnInteract (Player, number, boolean) -> () -- Prompt trigger handler.
]=]
function StationsCollisionHelper.mountTeleporterPrompts(
	Plate: BasePart,
	BerthNumber: number,
	OnInteract: (Player, number, boolean) -> ()
)
	const TeleporterModel = Plate:FindFirstChild("Teleporter")
	const BaseDetail = if TeleporterModel then TeleporterModel:FindFirstChild("Detail") else nil
	if not BaseDetail or not BaseDetail:IsA("BasePart") then
		return
	end

	const PromptAnchor = Instance.new("Attachment")
	PromptAnchor.Name = "StationPromptAnchor"
	PromptAnchor.Position = Vector3.new(0, 3, 0)
	PromptAnchor.Parent = BaseDetail

	for _, IsLockPrompt: boolean in ipairs({ false, true }) do
		const Prompt = Instance.new("ProximityPrompt")
		Prompt.Name = if IsLockPrompt then "LockBasePrompt" else "VisitStationsPrompt"
		Prompt.ActionText = if IsLockPrompt then "Lock Base" else "Visit bases"
		Prompt.ObjectText = "Teleporter"
		Prompt.KeyboardKeyCode = if IsLockPrompt then Enum.KeyCode.F else Enum.KeyCode.E
		Prompt.GamepadKeyCode = if IsLockPrompt then Enum.KeyCode.ButtonY else Enum.KeyCode.ButtonX
		Prompt.MaxActivationDistance = 14
		Prompt.RequiresLineOfSight = false
		Prompt.UIOffset = Vector2.new(0, if IsLockPrompt then 58 else 0)
		Prompt.Parent = PromptAnchor
		Prompt.Triggered:Connect(function(TargetPlayer: Player)
			OnInteract(TargetPlayer, BerthNumber, IsLockPrompt)
		end)
		if IsLockPrompt then
			Plate:GetAttributeChangedSignal("StationLocked"):Connect(function()
				Prompt.ActionText = if Plate:GetAttribute("StationLocked") then "Unlock Base" else "Lock Base"
			end)
		end
	end
end

return table.freeze(StationsCollisionHelper)
