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
const Berths = require(StationController:WaitForChild("Berths"))
const BossProgress = require(ProgressionController:WaitForChild("BossProgress"))
const LandingGround = require(FlightCore:WaitForChild("LandingGround"))
const RunTrace = require(FlightCore:WaitForChild("RunTrace"))
const EggPetPools = require(EggsPetsCore.info.EggPetPools)
const PlacementValidator = require(EggsPetsCore:WaitForChild("InputEntry"):WaitForChild("PlacementValidator"))
const EggPets = require(script.Parent.Parent:WaitForChild("EggPets"))
const MotionHelper = require(script.Parent:WaitForChild("NestCaptureMotionHelper"))
const AnimationApplier = require(script.Parent:WaitForChild("AnimationApplier"))

-- Configs --
const CARRY_SCALE = EggPetPools.carryScale :: number
type Capture = MotionHelper.Capture

-- Tables --
const NestCaptureCarryHelper = {}

-- Functions --

-- ============================================================================
-- 1. RIG & CHARACTER LIFECYCLE HELPERS
-- ============================================================================

--[=[
	Destroys all IK arm controls, attachments, and prompts stored on a capture rig.

	@param TargetCapture Capture -- Active capture record.
]=]
function NestCaptureCarryHelper.RemoveRig(TargetCapture: Capture)
	AnimationApplier.ClearRig(TargetCapture.rig)
end

--[=[
	Unanchors the character root, zeroes velocity, and restores automatic network ownership.

	@param TargetCapture Capture -- Active capture record.
]=]
function NestCaptureCarryHelper.ReleaseCharacter(TargetCapture: Capture)
	AnimationApplier.ReleaseCharacterMotion(TargetCapture.character)
end

--[=[
	Checks whether the carrying character is standing grounded on their station plate or grow patch.

	@param TargetCapture Capture -- Active capture record.
	@param Plate BasePart -- Station PlayerPlate part.
	@param Patch BasePart -- Station GrowPatch part.
	@return boolean -- True when grounded on the player's station.
]=]
function NestCaptureCarryHelper.StandingAtStation(TargetCapture: Capture, Plate: BasePart, Patch: BasePart): boolean
	const Root = TargetCapture.character:FindFirstChild("HumanoidRootPart")
	const Humanoid = TargetCapture.character:FindFirstChildOfClass("Humanoid")
	if not Root or not Root:IsA("BasePart") or not Humanoid or Humanoid.Health <= 0 then
		return false
	end
	const Standing, Half = Plate.CFrame:PointToObjectSpace(Root.Position), Plate.Size / 2
	const OnPatch, PatchHalf = Patch.CFrame:PointToObjectSpace(Root.Position), Patch.Size / 2
	const OutsidePlate = math.abs(Standing.X) > Half.X or math.abs(Standing.Z) > Half.Z
	const OutsidePatch = math.abs(OnPatch.X) > PatchHalf.X or math.abs(OnPatch.Z) > PatchHalf.Z
	if (OutsidePlate and OutsidePatch) or Humanoid.FloorMaterial == Enum.Material.Air then
		return false
	end

	const Parameters = RaycastParams.new()
	Parameters.FilterDescendantsInstances, Parameters.RespectCanCollide = { TargetCapture.character }, true
	const Ground = Workspace:Raycast(
		Root.Position,
		Vector3.new(0, -LandingGround.standHeight(TargetCapture.character, Root, Humanoid) - 1, 0),
		Parameters
	)
	if not Ground then
		return false
	end
	return Ground.Instance == Plate
		or Ground.Instance:IsDescendantOf(Plate)
		or math.abs(Plate.CFrame:PointToObjectSpace(Ground.Position).Y - Half.Y) <= 1.5
end

-- ============================================================================
-- 2. CARRIED EGG ATTACHMENT & PLACEMENT
-- ============================================================================

--[=[
	Welds a carried egg overhead, attaches dual-arm IK grips and gamepad placement prompt,
	and registers the capture in the carrying map.

	@param CarryingMap { [Player]: Capture } -- Active carried-egg map.
	@param OnPlacePrompt (Player) -> () -- Callback invoked when the placement prompt triggers.
	@param TargetPlayer Player -- Player carrying the egg.
	@param TargetCapture Capture -- Capture record to attach.
]=]
function NestCaptureCarryHelper.AttachEgg(
	CarryingMap: { [Player]: Capture },
	OnPlacePrompt: (Player) -> (),
	TargetPlayer: Player,
	TargetCapture: Capture
)
	const Character = TargetCapture.character
	const Root = Character:FindFirstChild("HumanoidRootPart") :: BasePart
	const Head = Character:FindFirstChild("Head") :: BasePart?
	const Humanoid = Character:FindFirstChildOfClass("Humanoid") :: Humanoid
	AnimationApplier.MountCarriedEgg(Character, Root, Head, Humanoid, TargetCapture.egg, CARRY_SCALE, TargetCapture.rig)

	const Berth = Berths.berthOf(TargetPlayer)
	const World = if Berth then Berths.worldOf(Berth) else nil
	const Patch = if World then World.plate:FindFirstChild("GrowPatch") else nil
	if Patch and Patch:IsA("BasePart") then
		const Anchor = Instance.new("Attachment")
		Anchor.Name, Anchor.Position, Anchor.Parent = "EggPlacement", Vector3.new(0, -0.5, -3), Root
		const Prompt = Instance.new("ProximityPrompt")
		Prompt.Name, Prompt.ActionText, Prompt.ObjectText = "PlaceCarriedEgg", "Place egg", "Your station"
		Prompt.KeyboardKeyCode, Prompt.GamepadKeyCode = Enum.KeyCode.E, Enum.KeyCode.ButtonX
		Prompt.ClickablePrompt, Prompt.Style = false, Enum.ProximityPromptStyle.Custom
		Prompt.MaxActivationDistance, Prompt.RequiresLineOfSight = 8, false
		Prompt:SetAttribute("PlacementAvailable", false)
		Prompt.Triggered:Connect(function(TriggeringPlayer: Player)
			if TriggeringPlayer == TargetPlayer then
				OnPlacePrompt(TargetPlayer)
			end
		end)
		Prompt.Parent = Anchor
		TargetCapture.placementPrompt = Prompt
		table.insert(TargetCapture.rig, Anchor)
	end

	CarryingMap[TargetPlayer] = TargetCapture
	if TargetCapture.savedEggKind == "Apex" and World and Berths.contains(World.plate, Root.Position) then
		const Data = BossProgress.dataOf(TargetPlayer)
		if Data and not Data.HasReturnedApexEgg then
			Data.HasReturnedApexEgg = true
			TargetPlayer:SetAttribute("HasReturnedApexEgg", true)
			BossProgress.save(TargetPlayer)
		end
	end
end

--[=[
	Validates and places a player's carried world, fusion, or Apex egg onto their station's GrowPatch.

	@param CarryingMap { [Player]: Capture } -- Active carried-egg map.
	@param ClearPhase (Player) -> () -- Callback clearing the player's capture phase.
	@param TargetPlayer Player -- Player placing the egg.
	@param RequestedPoint Vector3? -- Optional pointer world placement coordinate.
	@return boolean -- True when placement succeeded.
]=]
function NestCaptureCarryHelper.PlaceCarriedEgg(
	CarryingMap: { [Player]: Capture },
	ClearPhase: (Player) -> (),
	TargetPlayer: Player,
	RequestedPoint: Vector3?
): boolean
	const TargetCapture = CarryingMap[TargetPlayer]
	const Berth = Berths.berthOf(TargetPlayer)
	const World = if Berth then Berths.worldOf(Berth) else nil
	const Root = if TargetCapture then TargetCapture.character:FindFirstChild("HumanoidRootPart") else nil
	const Humanoid = if TargetCapture then TargetCapture.character:FindFirstChildOfClass("Humanoid") else nil
	const IsAlive = TargetCapture ~= nil
		and TargetPlayer.Parent ~= nil
		and TargetPlayer.Character == TargetCapture.character
		and Humanoid ~= nil
		and Humanoid.Health > 0
	if not TargetCapture or not World or not Root or not Root:IsA("BasePart") or not IsAlive then
		return false
	end
	const Patch = World.plate:FindFirstChild("GrowPatch")
	if not Patch or not Patch:IsA("BasePart") or not NestCaptureCarryHelper.StandingAtStation(TargetCapture, World.plate, Patch) then
		return false
	end
	const Half = Patch.Size / 2
	local Point = RequestedPoint
	if Point == nil then
		const Forward = Vector3.new(Root.CFrame.LookVector.X, 0, Root.CFrame.LookVector.Z)
		if Forward.Magnitude < 0.001 then
			return false
		end
		const Front = Patch.CFrame:PointToObjectSpace(Root.Position + Forward.Unit * 2)
		Point = Patch.CFrame:PointToWorldSpace(Vector3.new(Front.X, Half.Y, Front.Z))
	end
	if
		typeof(Point) ~= "Vector3"
		or Point.X ~= Point.X
		or Point.Y ~= Point.Y
		or Point.Z ~= Point.Z
		or math.abs(Point.X) >= math.huge
		or math.abs(Point.Y) >= math.huge
		or math.abs(Point.Z) >= math.huge
	then
		return false
	end
	const TargetLocal = Patch.CFrame:PointToObjectSpace(Point)
	if math.abs(TargetLocal.Y - Half.Y) > 0.15 or math.abs(TargetLocal.X) > Half.X or math.abs(TargetLocal.Z) > Half.Z then
		return false
	end

	const EggModel = TargetCapture.egg
	const Pivot = EggModel:GetPivot()
	const Bounds: CFrame, Size: Vector3 = EggModel:GetBoundingBox()
	const Placement = PlacementValidator.pose(Patch.CFrame, Patch.Size, Point, Pivot:ToObjectSpace(Bounds), Size, EggPetPools.plantedScale / CARRY_SCALE)
	const Accepted = if TargetCapture.savedEggId
		then (if TargetCapture.savedEggKind == "Apex"
			then EggPets.placeApex(TargetPlayer, EggModel, TargetCapture.savedEggId, Placement)
			else EggPets.placeFusion(TargetPlayer, EggModel, TargetCapture.savedEggId, Placement))
		else EggPets.place(TargetPlayer, EggModel, assert(TargetCapture.nest, "Captured world egg has no reserved nest"), Placement, EggModel:GetScale() / CARRY_SCALE)
	if not Accepted then
		return false
	end
	if RunTrace.enabled() then
		RunTrace.write(TargetPlayer, "egg.placed", {
			eggId = Accepted,
			patch = Patch,
			standing = Patch.CFrame:PointToObjectSpace(Root.Position),
			requestedPoint = Point,
			input = if RequestedPoint then "Pointer" else "Controller",
			carriedPivot = Pivot,
			carriedBounds = Bounds,
			placement = Placement,
		})
	end
	CarryingMap[TargetPlayer] = nil
	NestCaptureCarryHelper.RemoveRig(TargetCapture)
	EggModel:Destroy()
	ClearPhase(TargetPlayer)
	return true
end

return NestCaptureCarryHelper
