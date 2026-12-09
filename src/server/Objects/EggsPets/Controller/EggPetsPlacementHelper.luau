--!strict
--!native
--!optimize 2

-- Services --
const ReplicatedStorage = game:GetService("ReplicatedStorage") :: ReplicatedStorage
const ServerScriptService = game:GetService("ServerScriptService") :: ServerScriptService
const Workspace = game:GetService("Workspace") :: Workspace

-- Static References --
const SharedFolder = ReplicatedStorage:WaitForChild("Shared") :: Folder
const SharedUtilities = SharedFolder:WaitForChild("Utilities") :: Folder
const FlightCore = SharedUtilities:WaitForChild("Flight"):WaitForChild("Core") :: Folder
const EggsPetsCore = SharedUtilities:WaitForChild("EggsPets") :: Folder

const ServerRoot = ServerScriptService:WaitForChild("Server") :: Folder
const ObjectsFolder = ServerRoot:WaitForChild("Objects") :: Folder
const StationController = ObjectsFolder:WaitForChild("Station"):WaitForChild("Controller") :: Folder
const ProgressionController = ObjectsFolder:WaitForChild("Progression"):WaitForChild("Controller") :: Folder

-- Libraries --
const EggPetPools = require(EggsPetsCore.info.EggPetPools)
const EggPetIncomeHelper = require(EggsPetsCore.Rewards.EggPetIncomeHelper)
const LandingGround = require(FlightCore:WaitForChild("LandingGround"))
const BossProgress = require(ProgressionController:WaitForChild("BossProgress"))
const Berths = require(StationController:WaitForChild("Berths"))
const AssetHelper = require(script.Parent:WaitForChild("SpawnerService"):WaitForChild("EggPetsAssetHelper"))

-- Configs --
type Projection = AssetHelper.Projection

-- Tables --
const EggPetsPlacementHelper = {}

-- Local Functions --
const function IsStationGround(
	Plate: BasePart,
	Patch: BasePart,
	Hit: RaycastResult,
	AllowTeleporter: boolean?
): boolean
	const Point = Plate.CFrame:PointToObjectSpace(Hit.Position)
	const OnPatch = Patch.CFrame:PointToObjectSpace(Hit.Position)
	const InsidePlate = math.abs(Point.X) <= Plate.Size.X / 2 and math.abs(Point.Z) <= Plate.Size.Z / 2
	const InsidePatch = math.abs(OnPatch.X) <= Patch.Size.X / 2 and math.abs(OnPatch.Z) <= Patch.Size.Z / 2
	const Teleporter = if AllowTeleporter then Plate:FindFirstChild("Teleporter") else nil
	const OwnedFloor = Hit.Instance == Plate
		or Hit.Instance == Patch
		or (Hit.Instance:IsA("SpawnLocation") and Hit.Instance.Parent == Plate)
		or (Teleporter ~= nil and Hit.Instance == Teleporter:FindFirstChild("Detail"))
	return (InsidePlate or InsidePatch)
		and OwnedFloor
		and Hit.Normal:Dot(Plate.CFrame.UpVector) > 0.85
		and (Hit.Instance == Patch or math.abs(Point.Y - Plate.Size.Y / 2) <= 1.5)
end

-- Functions --

-- ============================================================================
-- 1. STATION GROUND PET PLACEMENT VALIDATION
-- ============================================================================

--[=[
	Validates station bounds and part collisions and places a selected inactive pet
	onto the player's station floor.

	@param TargetPlayer Player -- Player placing the pet.
	@param Data BossProgress.PlayerData -- Player profile data.
	@param ActiveProjection Projection -- Station projection folders.
	@param Templates { [string]: Model } -- Validated pet templates.
	@param Character Model -- Player character model.
	@param Root BasePart -- Character HumanoidRootPart.
	@param Humanoid Humanoid -- Character Humanoid.
	@param TargetId string -- Selected pet ID.
	@param TargetPet EggPetPools.Pet -- Selected pet record.
	@param Value any -- Optional pointer world Vector3.
	@param SelectPet (Player, string?) -> () -- Selection clear callback.
	@param Reconcile (Player, string?) -> () -- Projection reconcile callback.
	@param SendWarning (string) -> boolean -- Warning emitter returning false.
	@return boolean -- True when placed cleanly.
]=]
function EggPetsPlacementHelper.PlaceSelectedPet(
	TargetPlayer: Player,
	Data: BossProgress.PlayerData,
	ActiveProjection: Projection,
	Templates: { [string]: Model },
	Character: Model,
	Root: BasePart,
	Humanoid: Humanoid,
	TargetId: string,
	TargetPet: EggPetPools.Pet,
	Value: any,
	SelectPet: (Player, string?) -> (),
	Reconcile: (Player, string?) -> (),
	SendWarning: (string) -> boolean
): boolean
	if EggPetIncomeHelper.activeCount(Data.EggPets) >= Data.EggPets.capacity then
		return SendWarning("Your station is full. Upgrade your pen to place more pets.")
	end
	const Berth = Berths.berthOf(TargetPlayer)
	const World = if Berth then Berths.worldOf(Berth) else nil
	if not World or ActiveProjection.patch.Parent ~= World.plate or Humanoid.FloorMaterial == Enum.Material.Air then
		return SendWarning("Stand on your own station to place a pet.")
	end

	const Query = RaycastParams.new()
	Query.FilterDescendantsInstances, Query.RespectCanCollide = { Character }, true
	const Standing = Workspace:Raycast(
		Root.Position,
		Vector3.new(0, -LandingGround.standHeight(Character, Root, Humanoid) - 1, 0),
		Query
	)
	if not Standing or not IsStationGround(World.plate, ActiveProjection.patch, Standing, true) then
		return SendWarning("Stand on your own station to place a pet.")
	end

	local TargetPoint = Value
	if TargetPoint == nil then
		const Forward = Vector3.new(Root.CFrame.LookVector.X, 0, Root.CFrame.LookVector.Z)
		if Forward.Magnitude < 0.001 then
			return SendWarning("Face the ground where you want to place your pet.")
		end
		const Front = Root.Position + Forward.Unit * 2
		TargetPoint = Vector3.new(Front.X, Standing.Position.Y, Front.Z)
	end
	if
		typeof(TargetPoint) ~= "Vector3"
		or TargetPoint.X ~= TargetPoint.X
		or TargetPoint.Y ~= TargetPoint.Y
		or TargetPoint.Z ~= TargetPoint.Z
		or math.abs(TargetPoint.X) >= math.huge
		or math.abs(TargetPoint.Y) >= math.huge
		or math.abs(TargetPoint.Z) >= math.huge
	then
		return SendWarning("Choose a free spot on your station's ground.")
	end

	const GroundHit = Workspace:Raycast(
		TargetPoint + World.plate.CFrame.UpVector * 1.5,
		-World.plate.CFrame.UpVector * 3,
		Query
	)
	if
		not GroundHit
		or (GroundHit.Position - TargetPoint).Magnitude > 0.2
		or not IsStationGround(World.plate, ActiveProjection.patch, GroundHit)
	then
		return SendWarning("Choose a free spot on your station's ground.")
	end

	const Template = Templates[TargetPet.name]
	if not Template then
		return SendWarning("This pet's model is not ready yet.")
	end

	local Minimum = Vector3.new(math.huge, math.huge, math.huge)
	local Maximum = Vector3.new(-math.huge, -math.huge, -math.huge)
	const PivotPos = Template:GetPivot().Position
	for _, Part: Instance in Template:GetDescendants() do
		if not Part:IsA("BasePart") or Part:FindFirstChild("Bone") then
			continue
		end
		for _, SignX: number in { -1, 1 } do
			for _, SignY: number in { -1, 1 } do
				for _, SignZ: number in { -1, 1 } do
					const Corner = (
						Part.CFrame:PointToWorldSpace(Part.Size * Vector3.new(SignX, SignY, SignZ) / 2) - PivotPos
					) * TargetPet.scaleMultiplier
					Minimum = Minimum:Min(Corner)
					Maximum = Maximum:Max(Corner)
				end
			end
		end
	end

	const Foot = World.plate.CFrame:PointToObjectSpace(GroundHit.Position) + Vector3.new(0, 0.1, 0)
	if
		Foot.X + Minimum.X < -World.plate.Size.X / 2
		or Foot.X + Maximum.X > World.plate.Size.X / 2
		or Foot.Z + Minimum.Z < -World.plate.Size.Z / 2
		or Foot.Z + Maximum.Z > World.plate.Size.Z / 2
	then
		return SendWarning("Give your pet a little more room from the station's edge.")
	end

	const BoxSize = Maximum - Minimum
	const MidX = (Minimum.X + Maximum.X) / 2
	const MidY = BoxSize.Y / 2 + (if EggPetPools.pets[TargetPet.name].walk then 0 else 3)
	const MidZ = (Minimum.Z + Maximum.Z) / 2
	const BoxCenter = Foot + Vector3.new(MidX, MidY, MidZ)

	const OccupiedParams = OverlapParams.new()
	OccupiedParams.FilterDescendantsInstances, OccupiedParams.RespectCanCollide = { Character }, true
	if #Workspace:GetPartBoundsInBox(World.plate.CFrame * CFrame.new(BoxCenter), BoxSize, OccupiedParams) > 0 then
		return SendWarning("That spot is blocked. Choose a free patch of ground.")
	end

	const OriginPos = ActiveProjection.patch.CFrame:PointToObjectSpace(World.plate.CFrame:PointToWorldSpace(Foot))
	const _: number, Yaw: number = ActiveProjection.patch.CFrame:ToObjectSpace(Root.CFrame):ToOrientation()
	TargetPet.origin = { x = OriginPos.X, y = OriginPos.Y, z = OriginPos.Z, yaw = Yaw }
	BossProgress.settlePetIncome(TargetPlayer)
	TargetPet.active = true
	SelectPet(TargetPlayer, nil)
	BossProgress.onboardingEvent(TargetPlayer, "PetPlaced", TargetId)
	BossProgress.save(TargetPlayer)
	Reconcile(TargetPlayer, TargetId)
	return true
end

return EggPetsPlacementHelper
